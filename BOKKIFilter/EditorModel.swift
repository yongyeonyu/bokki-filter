import AVFoundation
import CameraLUTRender
import CoreImage
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// One thing the person brought in: a pick from the Photos library, or a file from Files already copied into the app's
/// temporary folder.
enum ImportedItem: Identifiable {
    case picker(PhotosPickerItem)
    case file(URL)

    var id: String {
        switch self {
        case .picker(let item): item.itemIdentifier ?? "picker-\(item.hashValue)"
        case .file(let url): url.path
        }
    }

    var isMovie: Bool {
        switch self {
        case .picker(let item): item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        case .file(let url): UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
        }
    }
}

/// The untouched picture; there is one before the cube files have been read.
let plainLook = FilterLook(id: "original", name: "Original", group: nil, cube: nil)

/// Everything the editor screens show and do: the looks, the open picture or movie, what is selected, and saving.
/// The views only read it and call it. Movies are in `EditorModel+Video`, saving in `EditorModel+Export`.
@MainActor @Observable
final class EditorModel {
    @ObservationIgnored let engine = FilterEngine()
    let store: Store
    /// The paywall is up, and a save the person asked for is waiting for it.
    var showsPaywall = false
    @ObservationIgnored var exportWaitsForPaywall = false
    var looks: [FilterLook] = []
    var pickerItems: [PhotosPickerItem] = []
    /// The Files importer is up.
    var importingFiles = false
    var showsPhotoPicker = false
    /// The export options sheet is up.
    var showsOptions = false
    /// More than one picked: the first is shown, and saving goes through them all.
    var batch: [ImportedItem] = []
    var photo: FilterEngine.Photo?
    var original: UIImage?
    var graded: UIImage?
    var thumbnails: [String: UIImage] = [:]
    var selected = "original"
    var group: String?
    var comparing = false
    @ObservationIgnored var holding: Task<Void, Never>?
    @ObservationIgnored var importTask: Task<Void, Never>?
    var importProgress: Double?
    var opened = 0
    var shared: SharedFiles?
    @ObservationIgnored var lastShared: SharedFiles?
    /// A short confirmation shown over the picture ("Saved to Photos").
    var status: String?
    @ObservationIgnored var statusTask: Task<Void, Never>?
    /// Photos access is off: the alert offers Settings.
    var photosAccessMessage: String?
    @ObservationIgnored var pendingDestination = SaveDestination.photos
    /// Replaces the store's answer to "may this be saved?"; for tests.
    @ObservationIgnored var exportGate: (() async -> Bool)?
    @ObservationIgnored var photoSaver: any PhotoSaving = PhotoLibrarySaver()
    @ObservationIgnored var folderExporter: any FolderExporting = FilesExporter()
    @ObservationIgnored let defaults: UserDefaults

    // Colour reference
    /// The reference in effect for the open item: the one in its own file, else the batch's reference shot.
    var activeReference: ActiveColorReference?
    /// The correction is on; true again whenever something new is opened that has a reference.
    var usesColorReference = true
    /// The reference shot the person chose for the whole batch (a photo of the BOKKI Chart screen in it).
    var batchReference: ActiveColorReference?
    /// A chart the scan found in the open item or the batch, offered as "Use as reference".
    var chartCandidate: ChartReference.Fit?
    @ObservationIgnored var ownReference: CameraColorReference?
    @ObservationIgnored var scanTask: Task<Void, Never>?

    // Export options
    var exportSettings = ExportSettings() {
        didSet { Self.store(exportSettings, in: defaults) }
    }
    /// The open movie's size as played, for the options that depend on it.
    var videoSize: CGSize?
    var tuning: FilterLook?
    var recipeRevision = 0
    var importingCube = false
    var exporting = false
    var message: String?
    var facts = ""
    var video: URL?
    var player: AVPlayer?
    var firstFrame = CMTime.zero
    @ObservationIgnored var compositions: [String: AVVideoComposition] = [:]
    @ObservationIgnored var shownComposition: String?
    var exportProgress: Double?
    @ObservationIgnored var exportTask: Task<Void, Never>?
    var strength = 10.0
    var usesFaces = true
    var convertsLog = false
    var scopes: LookScopes?

    init(store: Store? = nil, defaults: UserDefaults = .standard) {
        self.store = store ?? Store()
        self.defaults = defaults
        exportSettings = Self.loadSettings(from: defaults)
    }

    static let settingsKey = "bokki.filter.exportSettings"

    static func loadSettings(from defaults: UserDefaults) -> ExportSettings {
        defaults.data(forKey: settingsKey).flatMap { try? JSONDecoder().decode(ExportSettings.self, from: $0) } ?? ExportSettings()
    }

    static func store(_ settings: ExportSettings, in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: settingsKey) }
    }

    // MARK: Colour reference

    /// The correction to run before a look, or nil when there is no reference, it is off, or the pixels already carry it.
    var correction: (@Sendable (CIImage) -> CIImage)? { activeReference?.correction(enabled: usesColorReference) }

    /// A reference whose correction can still be turned on and off (one that is already in the pixels has nothing to toggle).
    var canCorrect: Bool { activeReference.map { !$0.reference.appliedToPixels } ?? false }

    /// Part of every key that stands for rendered pictures: changes with the reference and with the switch.
    var referenceKey: String {
        guard correction != nil, let reference = activeReference?.reference else { return "ref-off" }
        return "ref-\(reference.matrix.map { String(format: "%.5f", $0) }.joined(separator: ","))"
    }

    /// Sets what the open item's own file carries; without one the batch's reference shot stands in.
    func setReference(own: CameraColorReference?) {
        ownReference = own
        activeReference = own.map { ActiveColorReference($0) } ?? batchReference
    }

    func toggleColorReference() {
        usesColorReference.toggle()
        referenceChanged()
    }

    /// Everything drawn with the old correction is drawn again.
    func referenceChanged() {
        compositions = [:]
        shownComposition = nil
        thumbnails = [:]
        if let photo { Task { await makeThumbnails(photo) } }
    }

    /// "Use as reference": the chart found in the batch corrects every item that has no reference of its own.
    func useChartAsReference() {
        guard let fit = chartCandidate else { return }
        batchReference = ActiveColorReference(fit.reference, source: .referenceShot)
        chartCandidate = nil
        scanTask?.cancel()
        setReference(own: ownReference)
        usesColorReference = true
        referenceChanged()
    }

    var selectedLook: FilterLook? { looks.first { $0.id == selected } ?? (selected == plainLook.id ? plainLook : nil) }

    /// The looks of the chosen group. A movie is not offered the looks that are for photos only.
    var visibleLooks: [FilterLook] {
        let usable = video == nil ? looks : looks.filter { !CameraLUTPresets.isPhotoOnly($0.id) }
        guard let group else { return usable }
        return usable.filter { $0.group == group }
    }

    /// Strength 1...10 on the slider is 0.1...1 of the look.
    nonisolated static func intensity(forStrength strength: Double) -> Double { strength / 10 }

    var intensity: Double { Self.intensity(forStrength: strength) }

    /// Changes whenever the picture or its graphs have to be drawn again.
    var renderKey: String {
        "\(opened)|\(looks.count)|\(selected)|\(strength)|\(usesFaces)|\(convertsLog)|\(recipeRevision)|\(referenceKey)"
    }

    var showsEditor: Bool { photo != nil || player != nil }

    // MARK: Launch

    func start() async {
        Task { await store.load() }
        Self.removeLeftoverVideos()
        ExportFiles.removeAll()
        UserLooks.installSavedRecipes()
        #if DEBUG
        let early = ProcessInfo.processInfo.arguments.contains("-BokkiDemoEarly")
        if early {
            Task { await openDebugPhoto() }
            try? await Task.sleep(for: .seconds(6))
        }
        #endif
        // About 30 cube files: off the main thread, or the first screen waits for them.
        looks = await Task.detached(priority: .userInitiated) { FilterEngine.loadLooks() + [UserLooks.customLook] }.value
        // After the cities, so a large imported cube does not hold up the list.
        looks += await Task.detached(priority: .userInitiated) { UserLooks.loadImported() }.value
        #if DEBUG
        await FilterBench.runIfAsked(looks: looks, engine: engine)
        #endif
        await engine.warmUp()
        // A picture opened before the looks were ready has no thumbnails yet.
        if let photo { await makeThumbnails(photo) }
        #if DEBUG
        if !early { await openDebugPhoto() }
        #endif
    }

    func step(_ by: Int) {
        let list = visibleLooks
        guard let index = list.firstIndex(where: { $0.id == selected }) ?? (list.isEmpty ? nil : 0) else { return }
        selected = list[min(max(index + by, 0), list.count - 1)].id
    }

    func load(_ item: ImportedItem) async {
        defer { if !Task.isCancelled { importProgress = nil } }
        switch item {
        case .file(let url):
            if item.isMovie {
                // A batch keeps its copy for saving; the open movie is deleted when it closes, so it gets one of its own.
                var shown = url
                if !batch.isEmpty {
                    shown = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                        .appendingPathExtension(url.pathExtension)
                    guard (try? FileManager.default.copyItem(at: url, to: shown)) != nil else {
                        message = "This video could not be read."
                        return
                    }
                }
                guard !Task.isCancelled else { return }
                await open(video: shown)
            } else if let data = await Task.detached(priority: .userInitiated, operation: { try? Data(contentsOf: url) }).value, !Task.isCancelled {
                if batch.isEmpty { try? FileManager.default.removeItem(at: url) }
                await open(data)
            } else if !Task.isCancelled {
                message = "This photo could not be read."
            }
        case .picker(let item):
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let file = await loadVideoFile(item) else {
                    if !Task.isCancelled { message = "This video could not be read." }
                    return
                }
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: file.url)
                    return
                }
                await open(video: file.url)
            } else if let data = try? await item.loadTransferable(type: Data.self), !Task.isCancelled {
                await open(data)
            }
        }
    }

    func open(_ data: Data) async {
        guard let loaded = await engine.load(data) else {
            message = "This photo could not be read."
            return
        }
        closeVideo()
        selected = plainLook.id
        facts = "\(loaded.formatLabel) \(Int(loaded.source.extent.width))×\(Int(loaded.source.extent.height))"
        setReference(own: loaded.colorReference)
        usesColorReference = true
        await show(loaded)
    }

    func loadVideoFile(_ item: PhotosPickerItem) async -> VideoFile? {
        let loading = VideoLoading()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let progress = item.loadTransferable(type: VideoFile.self) { result in
                    continuation.resume(returning: try? result.get())
                }
                loading.watch(progress) { [weak self] value in
                    Task { @MainActor in if self?.importProgress != nil { self?.importProgress = value } }
                }
            }
        } onCancel: {
            loading.cancel()
        }
    }

    static var pickedFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("picked", isDirectory: true) }

    /// Picked movies from an earlier run; `closeVideo` removes them during one.
    static func removeLeftoverVideos() {
        try? FileManager.default.removeItem(at: pickedFolder)
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("source-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    // MARK: Pictures

    func show(_ loaded: FilterEngine.Photo) async {
        photo = loaded
        opened += 1
        thumbnails = [:]
        usesFaces = true
        graded = nil
        // What it came as: never corrected, so holding the picture shows the untouched original.
        original = await engine.preview(loaded, look: plainLook)
        startChartScan()
        await makeThumbnails(loaded)
    }

    func makeThumbnails(_ loaded: FilterEngine.Photo) async {
        let key = referenceKey, correction = correction
        for look in looks where thumbnails[look.id] == nil {
            let image = await engine.thumbnail(loaded, look: look, preCorrection: correction)
            guard photo?.source === loaded.source, key == referenceKey else { return }
            thumbnails[look.id] = image
        }
    }

    func renderSelected() async {
        guard let look = selectedLook else { return }
        if video != nil {
            // Swapping restarts the movie's pipeline, so a dragged slider swaps only where it comes to rest.
            try? await Task.sleep(for: .milliseconds(80))
            await apply(lookID: look.id)
            return
        }
        guard let photo else { return }
        // "Original" has nothing to draw, unless the colour correction changes the picture.
        guard look.cube != nil || correction != nil else { graded = nil; return }
        let image = await engine.preview(photo, look: look, intensity: intensity, usesFaces: usesFaces, preCorrection: correction)
        if !Task.isCancelled { graded = image }
    }

    func measureSelected() async {
        guard let photo, let look = selectedLook, !Task.isCancelled else { return }
        let measured = await engine.scopes(photo, look: look, intensity: intensity, usesFaces: usesFaces, preCorrection: correction)
        if !Task.isCancelled { scopes = measured }
        #if DEBUG
        measured.dumpIfAsked(look: look.id, strength: strength, usesFaces: usesFaces, cancelled: Task.isCancelled)
        #endif
    }

    /// Hold to see the photo as it came: the press is reported at once, the comparison waits for a real hold.
    func pressChanged(_ pressing: Bool) {
        holding?.cancel()
        guard pressing else { comparing = false; return }
        holding = Task {
            try? await Task.sleep(for: .milliseconds(120))
            if !Task.isCancelled { comparing = true }
        }
    }

    // MARK: Looks

    func importCube(_ url: URL) async {
        do {
            let look = try await Task.detached(priority: .userInitiated) { try UserLooks.importCube(from: url) }.value
            looks.append(look)
            selected = look.id
            if let photo { await makeThumbnails(photo) }
        } catch {
            message = error.localizedDescription
        }
    }

    func remove(_ look: FilterLook) {
        UserLooks.remove(look.id)
        looks.removeAll { $0.id == look.id }
        thumbnails[look.id] = nil
        if selected == look.id { selected = plainLook.id }
    }

    func refreshTunedThumbnail() {
        guard let photo, let look = selectedLook else { return }
        let correction = correction
        Task { thumbnails[look.id] = await engine.thumbnail(photo, look: look, preCorrection: correction) }
    }
}

/// A library load under way, so that picking something else can stop it.
final class VideoLoading: @unchecked Sendable {
    private let lock = NSLock()
    private var progress: Progress?
    private var observation: NSKeyValueObservation?
    private var cancelled = false

    func watch(_ progress: Progress, onChange: @escaping @Sendable (Double) -> Void) {
        lock.withLock {
            self.progress = progress
            observation = progress.observe(\.fractionCompleted) { progress, _ in onChange(progress.fractionCompleted) }
            if cancelled { progress.cancel() }
        }
    }

    func cancel() {
        lock.withLock {
            cancelled = true
            progress?.cancel()
        }
    }
}
