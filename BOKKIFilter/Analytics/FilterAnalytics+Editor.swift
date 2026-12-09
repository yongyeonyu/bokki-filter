import SwiftUI

/// PHG1208A01: where the editor tells `FilterAnalytics` what is on screen and which panel opened. Reads the model's state only;
/// adds nothing to the screen.
struct FilterAnalyticsScreens: ViewModifier {
    let model: EditorModel

    func body(content: Content) -> some View {
        content
            // Only a change of screen counts, not every change of the state behind it.
            .onChange(of: model.analyticsScreen.screen, initial: true) { _, screen in
                FilterAnalytics.screen(screen)
                switch screen {
                case .paywall:
                    // The purchase screen (at launch or from the menu) or the unlock sheet a save or a PRO tool brought up.
                    FilterAnalytics.feature("paywall", "shown", ["value_bucket": model.showsPurchases ? "purchases" : "unlock"])
                case .points:
                    let points = model.market.me?.points.available ?? 0
                    FilterAnalytics.feature("points", "view", ["value_bucket": FilterAnalytics.pointsBucket(points)])
                default:
                    break
                }
            }
            .onChange(of: model.analyticsPanels) { old, new in
                for action in FilterAnalytics.EditPanels.opened(from: old, to: new) {
                    FilterAnalytics.feature("edit", action, ["media": model.analyticsMedia])
                }
            }
    }
}

extension EditorModel {
    var analyticsScreen: FilterAnalytics.ScreenState {
        FilterAnalytics.ScreenState(paywall: showsPaywall || showsPurchases, points: showsPoints, market: market.shows,
                                    export: showsOptions, album: showsAlbumPicker, collage: showsCollage, cutout: showsCutout,
                                    decor: showsDecor, movie: showsLight && video != nil, editor: showsEditor)
    }

    var analyticsPanels: FilterAnalytics.EditPanels {
        FilterAnalytics.EditPanels(crop: showsPicture && pictureTab == .crop, adjust: showsPicture && pictureTab != .crop,
                                   light: showsLight && video == nil, movie: showsLight && video != nil, color: tuning != nil,
                                   cutout: showsCutout, collage: showsCollage, decor: showsDecor)
    }

    /// The media of what is open, for an event.
    var analyticsMedia: String { video != nil ? "video" : "photo" }
}

/// PHG1208A01: the events of one save — `export start`, then `finish`, `cancel` or an `error`, with its `perf`. Sizes and
/// lengths go as ranges; nothing about the files themselves.
struct ExportReport {
    let media: String
    let destination: SaveDestination
    let count: Int
    let isBatch: Bool
    var bytes: Int64 = 0
    private var began = ProcessInfo.processInfo.systemUptime

    init(media: String, destination: SaveDestination, count: Int, isBatch: Bool) {
        self.media = media
        self.destination = destination
        self.count = count
        self.isBatch = isBatch
    }

    private var destinationName: String {
        switch destination {
        case .photos: "photos"
        case .files: "files"
        case .share: "share"
        }
    }

    private var properties: [String: Any] {
        var properties: [String: Any] = ["media": media, "destination": destinationName,
                                         "value_bucket": FilterAnalytics.countBucket(count)]
        if bytes > 0 { properties["size_bucket"] = FilterAnalytics.sizeBucket(bytes: bytes) }
        return properties
    }

    private var seconds: TimeInterval { ProcessInfo.processInfo.systemUptime - began }

    mutating func started() {
        began = ProcessInfo.processInfo.systemUptime
        FilterAnalytics.feature("export", "start", properties)
    }

    func finished(_ result: FilterAnalytics.Result) {
        var properties = properties
        properties["duration_bucket"] = FilterAnalytics.durationBucket(seconds: seconds)
        FilterAnalytics.feature("export", "finish", result: result, properties)
        if isBatch { FilterAnalytics.feature("export", "batch", result: result, properties) }
        let operation = isBatch ? "batch_export" : media == "video" ? "export_video" : "export_photo"
        FilterAnalytics.perf(operation, seconds: seconds, result: result, properties)
    }

    func cancelled() {
        var properties = properties
        properties["duration_bucket"] = FilterAnalytics.durationBucket(seconds: seconds)
        FilterAnalytics.feature("export", "cancel", result: .cancel, properties)
    }

    func failed(_ error: Error) {
        FilterAnalytics.error(error, feature: "export")
        finished(.fail)
    }

    /// The system took back the background time of a long save.
    func backgroundEnded(_ error: Error) {
        FilterAnalytics.error(error, feature: "export")
        FilterAnalytics.feature("export", "background", result: .fail, properties)
    }

    /// The bytes of the made files that are still there.
    static func totalBytes(_ urls: [URL]) -> Int64 {
        urls.reduce(0) { total, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return total + Int64(size)
        }
    }
}
