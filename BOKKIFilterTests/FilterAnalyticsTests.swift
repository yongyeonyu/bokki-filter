import Foundation
import Testing
@testable import BOKKIFilter

/// PHG1208A01: the closed event list, the property allow-list and redaction, and that nothing is sent without a key.
/// Every test makes its own client with a recorder; the app's global client is never started under XCTest.
@Suite struct FilterAnalyticsTests {
    final class Recorder: FilterAnalyticsSink, @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [(String, [String: Any])] = []
        var events: [(name: String, properties: [String: Any])] { lock.withLock { stored.map { (name: $0.0, properties: $0.1) } } }
        func capture(_ name: String, properties: [String: Any]) { lock.withLock { stored.append((name, properties)) } }
    }

    private func client(_ suite: String = UUID().uuidString) -> (FilterAnalyticsClient, Recorder, UserDefaults) {
        let defaults = UserDefaults(suiteName: "FilterAnalyticsTests-\(suite)")!
        let recorder = Recorder()
        let common = FilterAnalytics.commonProperties()
        return (FilterAnalyticsClient(sink: recorder, common: common, defaults: defaults), recorder, defaults)
    }

    // MARK: Closed lists

    @Test func eventsAreAClosedList() {
        for name in ["app_open", "screen_view", "feature_used", "error", "perf"] {
            #expect(FilterAnalytics.allowsEvent(name), "\(name)")
        }
        for name in ["$screen", "$pageview", "$autocapture", "$exception", "Application Opened", "$set", "custom"] {
            #expect(!FilterAnalytics.allowsEvent(name), "\(name)")
        }
    }

    @Test func screensMatchTheRequest() {
        #expect(Set(FilterAnalytics.Screen.allCases.map(\.rawValue)) == [
            "home", "editor", "export", "market", "points", "paywall", "album", "collage", "cutout", "decor", "movie"
        ])
    }

    @Test func unknownFeaturesActionsAndOperationsAreDropped() {
        let (client, recorder, _) = client()
        client.feature("export", "explode")
        client.feature("unknown", "select")
        client.perf("upload", seconds: 1)
        client.perf("export_photo", seconds: .nan)
        client.error(CocoaError(.fileNoSuchFile), feature: "nowhere")
        #expect(recorder.events.isEmpty)
    }

    // MARK: Allow-list and redaction

    @Test func onlyAllowedKeysAndTokensLeave() {
        let properties = FilterAnalytics.sanitizedProperties([
            "feature": "export", "result": "ok", "value_bucket": "2-5", "is_first_open": true, "launch_ms": 812,
            "duration_ms": 1, "error_domain": "NSCocoaErrorDomain",
            // Keys that are not on the list.
            "file_name": "IMG_0001.HEIC", "look_name": "Seoul", "city": "Busan", "nickname": "U_MO_C", "account_id": "abc",
            "reason": "spam", "price": "1.99", "path": "/private/var/mobile/a.mov",
            // Allowed keys whose value is not a short token.
            "action": "saved /private/var/mobile/a/b.mov", "media": "IMG_0001.HEIC", "look_kind": "Seoul Summer Platform",
            "error_code": "0A1B2C3D-0000-4000-8000-123456789ABC", "operation": String(repeating: "x", count: 80),
            // SDK properties.
            "$os_version": "26.0", "$device_name": "Kim's iPhone", "$session_id": "s", "$timezone": "Asia/Seoul",
            "$set": ["name": "x"], "$process_person_profile": true
        ])
        #expect(properties["feature"] as? String == "export")
        #expect(properties["value_bucket"] as? String == "2-5")
        #expect(properties["is_first_open"] as? Bool == true)
        #expect(properties["launch_ms"] as? Int == 812)
        // A count of 1 stays a number, not a Bool.
        #expect(properties["duration_ms"] as? Int == 1)
        #expect(properties["error_domain"] as? String == "NSCocoaErrorDomain")
        #expect(properties["$os_version"] as? String == "26.0")
        for key in ["file_name", "look_name", "city", "nickname", "account_id", "reason", "price", "path", "action", "media",
                    "look_kind", "error_code", "operation", "$device_name", "$session_id", "$timezone", "$set"] {
            #expect(properties[key] == nil, "\(key)")
        }
        #expect(properties["$process_person_profile"] as? Bool == false)
        #expect(properties["$geoip_disable"] as? Bool == true)
    }

    @Test func tokensRefuseTextPathsFileNamesAndIDs() {
        for good in ["ok", "5-50MB", "<5s", "30m+", "1.0.3", "en-KR", "NSCocoaErrorDomain", "city_lut", "market"] {
            #expect(FilterAnalytics.isToken(good), "\(good)")
        }
        for bad in ["", "two words", "a/b", "IMG_0001.HEIC", "look.cube", "clip.MOV", "Kim’s", "서울",
                    "0A1B2C3D-0000-4000-8000-123456789ABC", String(repeating: "a", count: 65)] {
            #expect(!FilterAnalytics.isToken(bad), "\(bad)")
        }
    }

    @Test func errorsCarryDomainCodeAndTypeNeverTheirWording() {
        let (client, recorder, _) = client()
        let error = NSError(domain: NSCocoaErrorDomain, code: 4,
                            userInfo: [NSLocalizedDescriptionKey: "“IMG_0001.HEIC” couldn’t be opened.", NSFilePathErrorKey: "/var/a.heic"])
        client.error(error, feature: "export")
        client.error(MarketClient.Failure(code: "sensitive", message: "This photo can't be shared."), feature: "market")
        let events = recorder.events
        #expect(events.map(\.name) == ["error", "error"])
        let first = events[0].properties
        #expect(first["error_domain"] as? String == NSCocoaErrorDomain)
        #expect(first["error_code"] as? Int == 4)
        #expect(first["error_type"] as? String == "NSError")
        #expect(first["feature"] as? String == "export")
        let wording = first.values.compactMap { $0 as? String }.filter { $0.contains("IMG") || $0.contains("/") }
        #expect(wording.isEmpty)
        #expect(events[1].properties["error_domain"] as? String == "market")
        #expect(events[1].properties["error_code"] as? String == "sensitive")
    }

    // MARK: Events

    @Test func featureEventsCarryTheCommonProperties() {
        let (client, recorder, _) = client()
        client.feature("look", "strength_change", ["look_kind": FilterAnalytics.lookKind("shotguide-summer_platform").rawValue,
                                                   "value_bucket": FilterAnalytics.strengthBucket(7)])
        client.perf("export_photo", seconds: 0.25, ["size_bucket": FilterAnalytics.sizeBucket(bytes: 3_000_000)])
        let events = recorder.events
        #expect(events.map(\.name) == ["feature_used", "perf"])
        let look = events[0].properties
        #expect(look["feature"] as? String == "look")
        #expect(look["action"] as? String == "strength_change")
        #expect(look["result"] as? String == "ok")
        #expect(look["look_kind"] as? String == "city_lut")
        #expect(look["value_bucket"] as? String == "7-9")
        #expect(look["app"] as? String == "bokki-filter")
        #expect(look["schema"] as? Int == 1)
        #expect(look["build_channel"] as? String == "debug")
        #expect(look["locale"] != nil)
        #expect(look["$process_person_profile"] as? Bool == false)
        #expect(events[1].properties["duration_ms"] as? Int == 250)
        #expect(events[1].properties["size_bucket"] as? String == "<5MB")
    }

    @Test func screenViewsCarryWhereTheyCameFrom() {
        let (client, recorder, _) = client()
        client.screen(.home, now: 10)
        client.screen(.home, now: 11)   // the same screen again: nothing
        client.screen(.editor, now: 12.5)
        client.screen(.export, now: 14)
        let screens = recorder.events.map(\.properties)
        #expect(screens.compactMap { $0["screen"] as? String } == ["home", "editor", "export"])
        #expect(screens[0]["from_screen"] == nil)
        #expect(screens[1]["from_screen"] as? String == "home")
        #expect(screens[1]["stay_ms"] as? Int == 2_500)
        #expect(screens[2]["from_screen"] as? String == "editor")
        #expect(screens[2]["stay_ms"] as? Int == 1_500)
    }

    @Test func appOpenIsSentOncePerRun() {
        let (client, recorder, defaults) = client()
        client.appOpened(entry: .direct, launchMilliseconds: 900)
        client.appOpened(entry: .direct, launchMilliseconds: 900)
        let events = recorder.events
        #expect(events.map(\.name) == ["app_open", "perf"])
        #expect(events[0].properties["is_first_open"] as? Bool == true)
        #expect(events[0].properties["entry"] as? String == "direct")
        #expect(events[0].properties["launch_ms"] as? Int == 900)
        #expect(events[1].properties["operation"] as? String == "app_start")
        // The next run is not the first open.
        let again = FilterAnalyticsClient(sink: recorder, common: [:], defaults: defaults)
        again.appOpened(entry: .direct, launchMilliseconds: nil)
        #expect(recorder.events.last?.properties["is_first_open"] as? Bool == false)
    }

    // MARK: Off without a key

    @Test func sendingIsOffWithoutAKey() {
        let none: [String: String] = [:]
        func configuration(_ info: [String: Any], environment: [String: String] = [:], arguments: [String] = [],
                           debug: Bool = false) -> FilterAnalytics.Configuration? {
            FilterAnalytics.configuration(info: { info[$0] }, environment: environment, arguments: arguments, isDebug: debug)
        }
        #expect(configuration([:]) == nil)
        #expect(configuration(["PostHogAPIKey": ""]) == nil)
        #expect(configuration(["PostHogAPIKey": "   "]) == nil)
        #expect(configuration(["PostHogAPIKey": "$(POSTHOG_API_KEY)"]) == nil)
        #expect(configuration(["PostHogAPIKey": 42]) == nil)
        // With a key: on, at the US host unless one is given.
        let key = "test-key-not-real"
        #expect(configuration(["PostHogAPIKey": key], environment: none) == .init(key: key, host: "https://us.i.posthog.com"))
        #expect(configuration(["PostHogAPIKey": key, "PostHogHost": "$(POSTHOG_HOST)"])?.host == "https://us.i.posthog.com")
        #expect(configuration(["PostHogAPIKey": key, "PostHogHost": "eu.i.posthog.com"])?.host == "https://eu.i.posthog.com")
        #expect(configuration(["PostHogAPIKey": key, "PostHogHost": "https://evil.example/x"])?.host == "https://us.i.posthog.com")
        // Never under XCTest, nor in a debug run started with a -Bokki argument (UI tests, benches).
        #expect(configuration(["PostHogAPIKey": key], environment: ["XCTestConfigurationFilePath": "/x"]) == nil)
        #expect(configuration(["PostHogAPIKey": key], arguments: ["-BokkiAccess", "trial"], debug: true) == nil)
        #expect(configuration(["PostHogAPIKey": key], arguments: ["-BokkiAccess", "trial"], debug: false) != nil)
    }

    @Test func theAppNeverStartsUnderTests() {
        FilterAnalytics.start(defaults: UserDefaults(suiteName: "FilterAnalyticsTests-start")!)
        #expect(FilterAnalytics.client == nil)
        // Every call is quiet while off.
        FilterAnalytics.feature("export", "finish")
        FilterAnalytics.screen(.editor)
        FilterAnalytics.appOpened()
        #expect(FilterAnalytics.client == nil)
    }

    @Test func theInstallIDIsRandomAndKept() {
        let defaults = UserDefaults(suiteName: "FilterAnalyticsTests-\(UUID().uuidString)")!
        let id = FilterAnalytics.installID(in: defaults)
        #expect(UUID(uuidString: id) != nil)
        #expect(FilterAnalytics.installID(in: defaults) == id)
        defaults.set("not-a-uuid", forKey: FilterAnalytics.installIDKey)
        #expect(FilterAnalytics.installID(in: defaults) != "not-a-uuid")
    }

    // MARK: Buckets and kinds

    @Test func bucketsHideExactValues() {
        #expect(FilterAnalytics.countBucket(1) == "1")
        #expect(FilterAnalytics.countBucket(3) == "2-5")
        #expect(FilterAnalytics.countBucket(50) == "21-50")
        #expect(FilterAnalytics.countBucket(51) == "51+")
        #expect(FilterAnalytics.strengthBucket(1) == "1-3")
        #expect(FilterAnalytics.strengthBucket(10) == "10")
        #expect(FilterAnalytics.pointsBucket(0) == "0")
        #expect(FilterAnalytics.pointsBucket(200) == "100-499")
        #expect(FilterAnalytics.lengthBucket("  ") == "0")
        #expect(FilterAnalytics.lengthBucket("It copies my look") == "1-20")
        #expect(FilterAnalytics.durationBucket(seconds: 42) == "30s-2m")
        #expect(FilterAnalytics.sizeBucket(bytes: 600_000_000) == "0.5-2GB")
    }

    @Test func looksLeaveOnlyAsAKind() {
        #expect(FilterAnalytics.lookKind(nil) == .none)
        #expect(FilterAnalytics.lookKind("original") == .none)
        #expect(FilterAnalytics.lookKind("shotguide-summer_platform") == .city_lut)
        #expect(FilterAnalytics.lookKind("user-0A1B2C3D") == .custom)
        #expect(FilterAnalytics.lookKind("user-community-abc") == .community)
    }

    // MARK: Screens and panels

    @Test func theSheetOnTopIsTheScreen() {
        typealias State = FilterAnalytics.ScreenState
        #expect(State().screen == .home)
        #expect(State(editor: true).screen == .editor)
        #expect(State(export: true, editor: true).screen == .export)
        #expect(State(paywall: true, export: true, editor: true).screen == .paywall)
        #expect(State(market: true).screen == .market)
        #expect(State(points: true, market: true).screen == .points)
        #expect(State(movie: true, editor: true).screen == .movie)
        #expect(State(album: true).screen == .album)
    }

    @Test func eachPanelThatOpensIsOneEditEvent() {
        typealias Panels = FilterAnalytics.EditPanels
        #expect(Panels.opened(from: Panels(), to: Panels(crop: true)) == ["crop"])
        #expect(Panels.opened(from: Panels(crop: true), to: Panels(crop: true)).isEmpty)
        #expect(Panels.opened(from: Panels(crop: true), to: Panels(adjust: true)) == ["picture"])
        #expect(Panels.opened(from: Panels(), to: Panels(cutout: true, decor: true)) == ["cutout", "decor"])
        // Every panel action is on the closed list.
        let all = Panels(crop: true, adjust: true, light: true, movie: true, color: true, cutout: true, collage: true, decor: true)
        #expect(all.open.allSatisfy { FilterAnalytics.allows(feature: "edit", action: $0) })
    }
}
