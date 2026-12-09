import CameraLUTRender
import Darwin
import Foundation
#if canImport(PostHog)
import PostHog
#endif

/// PHG1208A01 (대표 2026-12-08): anonymous usage events sent to PostHog (US), with the same names and properties as the
/// other BOKKI apps: `app_open`, `screen_view`, `feature_used`, `error` and `perf`.
///
/// - The SDK is started once, from the app's `init`, and only when `PostHogAPIKey` (from `Config/PostHog.xcconfig`) holds a
///   key. Without one, under XCTest, and in debug runs started with a `-Bokki…` argument, nothing is started and every call
///   here returns at once.
/// - Every event name, screen, feature, action and perf operation comes from a closed list; anything else is dropped here and
///   again in the SDK's `beforeSend`.
/// - Properties pass an allow-list of keys, and a text value must be a short token (no spaces, slashes or file extensions).
///   Never a photo, video, file name, path, URL, look or city name, recipe value, market nickname, account id, App Attest key,
///   typed text, receipt or price. An error is sent as its domain, code and type, never its localized description.
/// - No session replay, no automatic screen, lifecycle, element or exception capture, no feature flags, no person profile,
///   no GeoIP. The distinct id is a random id made for this install (never the IDFV, IDFA, App Attest key or market account).
/// - No setting or switch turns it off in the app: approved controls only (docs/approvals.md); it is disclosed in the privacy
///   policy and the App Store privacy label.
enum FilterAnalytics {
    // MARK: The closed lists

    enum Event: String, CaseIterable, Sendable {
        case appOpen = "app_open"
        case screenView = "screen_view"
        case featureUsed = "feature_used"
        case error
        case perf
    }

    enum Screen: String, CaseIterable, Sendable {
        case home, editor, export, market, points, paywall, album, collage, cutout, decor, movie
    }

    enum Entry: String, Sendable {
        case direct, filter_link, share_extension, album
    }

    enum Result: String, Sendable {
        case ok, fail, cancel
    }

    /// What kind of look is in use; the look's own (city) name never leaves the device. The same words as BOKKI CAM, with
    /// `community` for the approved User filters.
    enum LookKind: String, Sendable {
        case city_lut, recipe, custom, community, none
    }

    /// `feature_used`: feature → the actions it may report.
    static let features: [String: Set<String>] = [
        "import": ["photo", "video", "album", "batch"],
        "look": ["select", "strength_change", "favorite", "reset"],
        "edit": ["crop", "light", "color", "cutout", "collage", "decor", "picture", "movie"],
        "dlog": ["convert"],
        "export": ["start", "cancel", "finish", "batch", "background"],
        "market": ["open", "share_look", "like", "download", "report", "block", "register"],
        "points": ["view", "earn"],
        "paywall": ["shown", "purchase_start", "purchase_finish", "restore"],
        "chart": ["open", "target_send"]
    ]

    /// `perf` operations: launch to the first screen, one export (photo or movie), one batch, and import to the first picture.
    static let perfOperations: Set<String> = ["app_start", "export_photo", "export_video", "batch_export", "editor_first_frame"]

    static let app = "bokki-filter"
    static let schema = 1

    /// The keys a property may have; anything else is dropped.
    static let allowedKeys: Set<String> = [
        // On every event.
        "app", "schema", "app_version", "build", "build_channel", "locale",
        // app_open
        "launch_ms", "is_first_open", "entry",
        // screen_view
        "screen", "from_screen", "stay_ms",
        // feature_used
        "feature", "action", "result", "value_bucket", "look_kind", "media", "destination", "size_bucket", "duration_bucket",
        "length_bucket",
        // error
        "error_domain", "error_code", "error_type",
        // perf
        "operation", "duration_ms"
    ]

    /// The SDK's own properties kept on an event; every other `$` property (session, device name, time zone, …) is dropped.
    static let allowedSDKProperties: Set<String> = [
        "$lib", "$lib_version", "$os_name", "$os_version", "$device_model", "$device_type", "$app_version",
        "$app_build", "$locale", "$screen_width", "$screen_height", "$is_testflight", "$is_emulator",
        "$process_person_profile", "$geoip_disable"
    ]

    static let infoKey = "PostHogAPIKey"
    static let hostInfoKey = "PostHogHost"
    static let defaultHost = "us.i.posthog.com"
    static let installIDKey = "filter_analytics_install_id"
    static let firstOpenKey = "filter_analytics_first_open_sent"

    static func allowsEvent(_ name: String) -> Bool { Event(rawValue: name) != nil }

    static func allows(feature: String, action: String) -> Bool { features[feature]?.contains(action) == true }

    // MARK: Sanitizing

    private static let tokenPattern = try! NSRegularExpression(pattern: #"^[A-Za-z0-9_.:+<>\-]{1,64}$"#)
    private static let fileLikePattern = try! NSRegularExpression(
        pattern: #"\.(heic|heif|jpe?g|png|gif|tiff?|dng|raw|arw|cr2|cr3|nef|raf|mov|mp4|m4v|cube|json|xmp|txt)$"#,
        options: [.caseInsensitive])
    private static let uuidPattern = try! NSRegularExpression(
        pattern: #"[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}"#, options: [.caseInsensitive])

    /// A short word or code (`ok`, `5-50MB`, `NSCocoaErrorDomain`, `1.0.3`): no spaces, slashes, file names or ids.
    static func isToken(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return tokenPattern.firstMatch(in: text, range: range) != nil
            && fileLikePattern.firstMatch(in: text, range: range) == nil
            && uuidPattern.firstMatch(in: text, range: range) == nil
    }

    /// Keeps the allowed keys with a token or a finite number, plus the listed SDK keys, and pins the event to no person
    /// profile and no GeoIP.
    static func sanitizedProperties(_ properties: [String: Any]) -> [String: Any] {
        var result: [String: Any] = [:]
        for (key, value) in properties {
            if key.hasPrefix("$") {
                if allowedSDKProperties.contains(key) { result[key] = value }
                continue
            }
            guard allowedKeys.contains(key) else { continue }
            switch value {
            case let text as String:
                if isToken(text) { result[key] = text }
            case let number as NSNumber:
                // Swift's Bool, Int and Double all arrive here; a Bool stays a Bool (a 0 or 1 count is not one).
                if CFGetTypeID(number) == CFBooleanGetTypeID() {
                    result[key] = number.boolValue
                } else if number.doubleValue.isFinite {
                    result[key] = number
                }
            default:
                continue
            }
        }
        result["$process_person_profile"] = false
        result["$geoip_disable"] = true
        return result
    }

    // MARK: Configuration

    struct Configuration: Equatable, Sendable {
        let key: String
        let host: String
    }

    /// The key and host from the app's Info.plist, or nil when sending is off: no key, a build setting left unfilled, under
    /// XCTest, or (debug) a run started with a `-Bokki…` argument (UI tests, benches, demos).
    static func configuration(info: (String) -> Any?, environment: [String: String], arguments: [String],
                              isDebug: Bool) -> Configuration? {
        guard environment["XCTestConfigurationFilePath"] == nil else { return nil }
        if isDebug, arguments.contains(where: { $0.hasPrefix("-Bokki") }) { return nil }
        guard let key = setting(info(infoKey)) else { return nil }
        let host = setting(info(hostInfoKey)).flatMap(hostName) ?? defaultHost
        return Configuration(key: key, host: "https://" + host)
    }

    /// A build setting's value, or nil when it is empty or was never filled in (`$(…)` left as is).
    static func setting(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty,
              !text.contains("$(") else { return nil }
        return text
    }

    /// A bare host name ("us.i.posthog.com"); anything with a scheme, path or odd character is refused.
    static func hostName(_ text: String) -> String? {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        let lowered = text.lowercased()
        guard lowered.contains("."), lowered.unicodeScalars.allSatisfy(allowed.contains) else { return nil }
        return lowered
    }

    /// The random id of this install, made once. Never the IDFV, IDFA, App Attest key or the market account.
    static func installID(in defaults: UserDefaults) -> String {
        if let id = defaults.string(forKey: installIDKey), UUID(uuidString: id) != nil { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: installIDKey)
        return id
    }

    static var isDebug: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static var buildChannel: String {
        if isDebug { return "debug" }
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "app_store"
    }

    /// What every event carries besides its own properties.
    static func commonProperties(bundle: Bundle = .main) -> [String: Any] {
        var properties: [String: Any] = ["app": app, "schema": schema, "build_channel": buildChannel,
                                         "locale": Locale.current.identifier(.bcp47)]
        properties["app_version"] = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        properties["build"] = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return properties
    }

    // MARK: The running client

    private static let lock = NSLock()
    nonisolated(unsafe) private static var _client: FilterAnalyticsClient?

    /// The client events go to; nil while sending is off.
    static var client: FilterAnalyticsClient? { lock.withLock { _client } }

    /// Starts the SDK once, from the app's `init`. Does nothing without a key (see `configuration`).
    static func start(bundle: Bundle = .main, processInfo: ProcessInfo = .processInfo, defaults: UserDefaults = .standard) {
        guard client == nil,
              let configuration = configuration(info: { bundle.object(forInfoDictionaryKey: $0) },
                                                environment: processInfo.environment, arguments: processInfo.arguments,
                                                isDebug: isDebug) else { return }
        let id = installID(in: defaults)
        let sink = PostHogAnalyticsSink(configuration: configuration, distinctID: id)
        let client = FilterAnalyticsClient(sink: sink, common: commonProperties(bundle: bundle), defaults: defaults)
        lock.withLock { _client = client }
    }

    // MARK: Sending (all quiet while off)

    static func appOpened(entry: Entry = .direct) { client?.appOpened(entry: entry, launchMilliseconds: processLaunchMilliseconds()) }

    static func screen(_ screen: Screen) { client?.screen(screen) }

    static func feature(_ feature: String, _ action: String, result: Result = .ok, _ extra: [String: Any] = [:]) {
        client?.feature(feature, action, result: result, extra)
    }

    static func error(_ error: Error, feature: String) { client?.error(error, feature: feature) }

    /// `error` for a failure the app found itself, with no `Error` behind it: `kind` is a fixed word (`unreadable`).
    static func failure(_ kind: String, feature: String) { client?.failure(kind, feature: feature) }

    static func perf(_ operation: String, seconds: TimeInterval, result: Result = .ok, _ extra: [String: Any] = [:]) {
        client?.perf(operation, seconds: seconds, result: result, extra)
    }

    // MARK: Buckets (no exact counts, sizes, lengths or point balances leave the device)

    static func milliseconds(_ seconds: TimeInterval) -> Int {
        guard seconds.isFinite else { return 0 }
        return Int((max(0, seconds) * 1_000).rounded())
    }

    static func durationBucket(seconds: TimeInterval) -> String {
        switch seconds {
        case ..<5: "<5s"
        case ..<30: "5-30s"
        case ..<120: "30s-2m"
        case ..<600: "2-10m"
        case ..<1_800: "10-30m"
        default: "30m+"
        }
    }

    static func sizeBucket(bytes: Int64) -> String {
        switch Double(bytes) / 1_000_000 {
        case ..<5: "<5MB"
        case ..<50: "5-50MB"
        case ..<500: "50-500MB"
        case ..<2_000: "0.5-2GB"
        default: "2GB+"
        }
    }

    /// How many items (an import, a batch).
    static func countBucket(_ count: Int) -> String {
        switch count {
        case ...1: "1"
        case 2...5: "2-5"
        case 6...20: "6-20"
        case 21...50: "21-50"
        default: "51+"
        }
    }

    /// The look's strength (1 to 10).
    static func strengthBucket(_ strength: Double) -> String {
        switch strength {
        case ..<4: "1-3"
        case ..<7: "4-6"
        case ..<10: "7-9"
        default: "10"
        }
    }

    /// A points balance as a range, never the number itself.
    static func pointsBucket(_ points: Int) -> String {
        switch points {
        case ...0: "0"
        case 1...9: "1-9"
        case 10...99: "10-99"
        case 100...499: "100-499"
        default: "500+"
        }
    }

    /// How long a typed text was (a report reason, a registration name); the text itself never leaves the device.
    static func lengthBucket(_ text: String) -> String {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).count {
        case 0: "0"
        case 1...20: "1-20"
        case 21...100: "21-100"
        default: "101+"
        }
    }

    /// A look id as its kind.
    static func lookKind(_ id: String?) -> LookKind {
        guard let id, !id.isEmpty, id != "original", id != "identity" else { return .none }
        let base = CameraLUTRecipe.baseIdentifier(id)
        if base.hasPrefix("user-community-") { return .community }
        if base.hasPrefix("user-") { return .custom }
        if base != id || id.hasPrefix("recipe-") { return .recipe }
        return .city_lut
    }

    /// Milliseconds from process start (kernel start time) to now; nil when it can't be read or is implausible.
    static func processLaunchMilliseconds() -> Int? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return nil }
        let start = info.kp_proc.p_starttime
        let started = Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000
        let elapsed = Date().timeIntervalSince1970 - started
        guard elapsed.isFinite, elapsed >= 0, elapsed < 600 else { return nil }
        return milliseconds(elapsed)
    }

    // MARK: Errors

    /// The parts of an error that may leave the device: domain, code and type, never its wording (it can quote a file name).
    static func errorProperties(_ error: Error) -> [String: Any] {
        var properties: [String: Any] = ["error_type": String(describing: type(of: error))]
        if let failure = error as? MarketClient.Failure {
            properties["error_domain"] = "market"
            properties["error_code"] = failure.code
        } else {
            let ns = error as NSError
            properties["error_domain"] = ns.domain
            properties["error_code"] = ns.code
        }
        return properties
    }

    // MARK: Screens

    /// What is on screen, from the editor's state: the sheet on top wins.
    struct ScreenState: Equatable, Sendable {
        var paywall = false
        var points = false
        var market = false
        var export = false
        var album = false
        var collage = false
        var cutout = false
        var decor = false
        var movie = false
        var editor = false

        var screen: Screen {
            if paywall { return .paywall }
            if points { return .points }
            if market { return .market }
            if export { return .export }
            if album { return .album }
            if collage { return .collage }
            if cutout { return .cutout }
            if decor { return .decor }
            if movie { return .movie }
            return editor ? .editor : .home
        }
    }

    /// The edit panels, as `edit` actions: what is open now.
    struct EditPanels: Equatable, Sendable {
        var crop = false
        var adjust = false
        var light = false
        var movie = false
        var color = false
        var cutout = false
        var collage = false
        var decor = false

        var open: Set<String> {
            var actions: Set<String> = []
            if crop { actions.insert("crop") }
            if adjust { actions.insert("picture") }
            if light { actions.insert("light") }
            if movie { actions.insert("movie") }
            if color { actions.insert("color") }
            if cutout { actions.insert("cutout") }
            if collage { actions.insert("collage") }
            if decor { actions.insert("decor") }
            return actions
        }

        /// The panels that are open now and were not before: each is one `edit` event.
        static func opened(from old: EditPanels, to new: EditPanels) -> [String] {
            new.open.subtracting(old.open).sorted()
        }
    }
}

/// Where events go: PostHog in the app, a recorder in the tests.
protocol FilterAnalyticsSink: AnyObject, Sendable {
    func capture(_ name: String, properties: [String: Any])
}

/// Builds the events of the closed list and hands them to the sink. One per app run (`FilterAnalytics.start`); the tests make
/// their own with a recorder, so nothing is global there.
final class FilterAnalyticsClient: @unchecked Sendable {
    typealias Screen = FilterAnalytics.Screen
    typealias Result = FilterAnalytics.Result

    let sink: FilterAnalyticsSink
    private let common: [String: Any]
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var sentAppOpen = false
    private var current: (screen: Screen, since: TimeInterval)?

    init(sink: FilterAnalyticsSink, common: [String: Any], defaults: UserDefaults) {
        self.sink = sink
        self.common = common
        self.defaults = defaults
    }

    /// `app_open` (and `perf app_start`), once per run.
    func appOpened(entry: FilterAnalytics.Entry, launchMilliseconds: Int?) {
        let shouldSend = lock.withLock { () -> Bool in
            guard !sentAppOpen else { return false }
            sentAppOpen = true
            return true
        }
        guard shouldSend else { return }
        let isFirstOpen = !defaults.bool(forKey: FilterAnalytics.firstOpenKey)
        defaults.set(true, forKey: FilterAnalytics.firstOpenKey)
        var properties: [String: Any] = ["is_first_open": isFirstOpen, "entry": entry.rawValue]
        if let launchMilliseconds { properties["launch_ms"] = launchMilliseconds }
        send(.appOpen, properties)
        if let launchMilliseconds { perf("app_start", seconds: Double(launchMilliseconds) / 1_000) }
    }

    /// `screen_view` when `screen` shows; `stay_ms` is how long the one before it was shown. The same screen again sends nothing.
    func screen(_ screen: Screen, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let (isNew, previous) = lock.withLock { () -> (Bool, (screen: Screen, since: TimeInterval)?) in
            let previous = current
            guard previous?.screen != screen else { return (false, previous) }
            current = (screen, now)
            return (true, previous)
        }
        guard isNew else { return }
        var properties: [String: Any] = ["screen": screen.rawValue]
        if let previous {
            properties["from_screen"] = previous.screen.rawValue
            properties["stay_ms"] = FilterAnalytics.milliseconds(now - previous.since)
        }
        send(.screenView, properties)
    }

    func feature(_ feature: String, _ action: String, result: Result = .ok, _ extra: [String: Any] = [:]) {
        guard FilterAnalytics.allows(feature: feature, action: action) else { return }
        var properties = extra
        properties["feature"] = feature
        properties["action"] = action
        properties["result"] = result.rawValue
        send(.featureUsed, properties)
    }

    /// `error`: a failure the person sees.
    func error(_ error: Error, feature: String) {
        guard FilterAnalytics.features[feature] != nil else { return }
        var properties = FilterAnalytics.errorProperties(error)
        properties["feature"] = feature
        send(.error, properties)
    }

    func failure(_ kind: String, feature: String) {
        guard FilterAnalytics.features[feature] != nil else { return }
        send(.error, ["error_domain": FilterAnalytics.app, "error_code": kind, "error_type": kind, "feature": feature])
    }

    func perf(_ operation: String, seconds: TimeInterval, result: Result = .ok, _ extra: [String: Any] = [:]) {
        guard FilterAnalytics.perfOperations.contains(operation), seconds.isFinite, seconds >= 0 else { return }
        var properties = extra
        properties["operation"] = operation
        properties["duration_ms"] = FilterAnalytics.milliseconds(seconds)
        properties["result"] = result.rawValue
        send(.perf, properties)
    }

    private func send(_ event: FilterAnalytics.Event, _ properties: [String: Any]) {
        let merged = properties.merging(common) { own, _ in own }
        sink.capture(event.rawValue, properties: FilterAnalytics.sanitizedProperties(merged))
    }
}

/// The PostHog SDK, set up once with everything automatic switched off.
final class PostHogAnalyticsSink: FilterAnalyticsSink, @unchecked Sendable {
    private let distinctID: String
    /// The SDK writes its queue to disk: never on the caller (often the main thread).
    private let queue = DispatchQueue(label: "bokki.filter.analytics", qos: .utility)

    init(configuration: FilterAnalytics.Configuration, distinctID: String) {
        self.distinctID = distinctID
        #if canImport(PostHog)
        let config = PostHogConfig(projectToken: configuration.key, host: configuration.host)
        config.captureScreenViews = false
        config.captureApplicationLifecycleEvents = false
        config.enableSwizzling = false
        #if os(iOS)
        config.captureElementInteractions = false
        config.capturePushNotificationSubscriptions = false
        config.capturePushNotificationOpened = false
        #endif
        // The editor shows the person's photos and movies: never recorded.
        config.sessionReplay = false
        config.surveys = false
        config.preloadFeatureFlags = false
        config.sendFeatureFlagEvent = false
        config.errorTrackingConfig.autoCapture = false
        config.personProfiles = .never
        config.setDefaultPersonProperties = false
        config.disableGeoIp = true
        // The install's own random id, also as the SDK's anonymous id.
        let installUUID = UUID(uuidString: distinctID) ?? UUID()
        config.getAnonymousId = { _ in installUUID }
        // Only the closed list leaves the device, with its properties checked again.
        config.setBeforeSend { event in
            guard FilterAnalytics.allowsEvent(event.event) else { return nil }
            event.properties = FilterAnalytics.sanitizedProperties(event.properties)
            return event
        }
        PostHogSDK.shared.setup(config)
        #endif
    }

    func capture(_ name: String, properties: [String: Any]) {
        #if canImport(PostHog)
        let id = distinctID
        nonisolated(unsafe) let properties = properties
        queue.async {
            PostHogSDK.shared.capture(name, distinctId: id, properties: properties)
        }
        #endif
    }
}
