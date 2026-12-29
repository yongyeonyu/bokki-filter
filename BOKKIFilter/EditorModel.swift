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
    /// An item of an album or a day in the Photos library, known by identifier until its turn comes.
    case asset(LibraryItem)

    var id: String {
        switch self {
        case .picker(let item): item.itemIdentifier ?? "picker-\(item.hashValue)"
        case .file(let url): url.path
        case .asset(let item): item.id
        }
    }

    var isMovie: Bool {
        switch self {
        case .picker(let item): item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        case .file(let url): UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
        case .asset(let item): item.isMovie
        }
    }
}

/// The two modes of the simplified editor deck under the picture.
enum EditorDeckTab: String, CaseIterable {
    case looks = "Looks"
    case tools = "Tools"
}

/// The untouched picture; there is one before the cube files have been read.
let plainLook = FilterLook(id: "original", name: "Original", group: nil, cube: nil)

/// Everything the editor screens show and do: the looks, the open picture or movie, what is selected, and saving.
/// The views only read it and call it. Movies are in `EditorModel+Video`, saving in `EditorModel+Export`.
@MainActor @Observable
final class EditorModel {
    @ObservationIgnored let engine = FilterEngine()
    @ObservationIgnored let previewAgent = FilterPreviewAgent()
    private(set) var renderedAgentKey: String?

    var readyAgentKey: String? {
        guard let key = renderedAgentKey, photo != nil, video == nil, !comparing, !dragging,
              !isOpeningItem, !exporting, graded != nil, key == renderKey else { return nil }
        return key
    }
    let store: Store
    /// The paywall is up, and a save the person asked for is waiting for it.
    var showsPaywall = false
    /// The bag left of the app's name: the plan, buying PRO and the purchase history (`PurchasesView`).
    var showsPurchases = false
    /// At launch the editor stays covered until it is known whether the purchase screen comes first, so the free version
    /// sees that screen before the home screen (대표 2026-11-21).
    var launchCover = true
    @ObservationIgnored var chartPickerPending = false
    @ObservationIgnored var byoaSettingsPending = false
    @ObservationIgnored var creatorPending: CreatorRequest?
    @ObservationIgnored var creatorRetry: (id: UUID, until: ContinuousClock.Instant)?
    @ObservationIgnored var creatorSource: LibraryItem?
    @ObservationIgnored var launchOfferDecided = false
    /// The profile button (top right): nickname, points and their history.
    var showsPoints = false
    /// The bundled sample, for the purchase screen's picture while nothing is open.
    var purchasesHero: UIImage? {
        Self.sampleURLs().first { $0.lastPathComponent.hasPrefix("sample-photo") }.flatMap { UIImage(contentsOfFile: $0.path) }
    }
    @ObservationIgnored var exportWaitsForPaywall = false
    /// The open movie's first frame with its stored values read as Rec.709, for a Log conversion's thumbnails and graphs.
    @ObservationIgnored var videoStoredStill: CIImage?
    /// The PRO parts of the waiting save that "Save Without PRO Effects" would leave out; empty when that button is not offered.
    var paywallLeavesOut: ProParts = []
    /// The purchase screen closed through "Save Without PRO Effects".
    @ObservationIgnored var savesWithoutPro = false
    var looks: [FilterLook] = []
    private(set) var sceneEdition: FilterLook.SceneEdition = .fiveCities

    func configureScenes(_ edition: FilterLook.SceneEdition) {
        sceneEdition = edition
        for index in looks.indices where FilterLook.SceneEdition.fiveCities.includes(looks[index].id) {
            if looks[index].sceneEdition != edition { looks[index].sceneEdition = edition }
        }
    }
    var pickerItems: [PhotosPickerItem] = []
    /// The Files importer is up.
    var importingFiles = false
    // A cancelled Chart picker must never turn a later ordinary import into a QR request.
    @ObservationIgnored var chartPickerActive = false
    var showsPhotoPicker = false {
        didSet { if showsPhotoPicker && !oldValue { chartPickerActive = false } }
    }
    /// The album-or-day sheet is up.
    var showsAlbumPicker = false
    /// Reads the Photos library for the album-or-day sheet and for the items of such a batch; tests and debug runs swap it.
    @ObservationIgnored var libraryReader: any PhotoLibraryReading = PhotoLibraryReader()
    /// The album or day the batch came from, for the facts line ("Holiday · 128 items"); nil for any other batch.
    var batchGroupTitle: String?
    /// The first item of an album batch is fetched to open it; its file stays here for the batch to use, so it is not downloaded twice.
    @ObservationIgnored var keptAsset: (id: String, url: URL)?
    /// More items than this ask "Filter N items?" before they start.
    @ObservationIgnored var batchConfirmThreshold = 50
    /// The question over a large batch; the alert shows it while a save waits for the answer.
    var batchPrompt: BatchPrompt?
    @ObservationIgnored var batchAnswer: CheckedContinuation<Bool, Never>?
    /// The save into Photos goes without the album because read-write access is off.
    @ObservationIgnored var albumSkipped = false
    /// Match colors "To the average" as it would be applied to the open item, once the batch's stats are known; nil until then.
    var matchAdjustment: ToneMatch.Adjustment?
    /// The export options sheet is up.
    var showsOptions = false {
        didSet { if !showsOptions { optionsPath = [] } }
    }
    var optionsPath: [ExportOptionsRoute] = []
    /// More than one picked: the first is shown, and saving goes through them all.
    var batch: [ImportedItem] = []
    /// Which item of `batch` is open: swiping the picture moves it. Saving still goes through the whole batch.
    var batchPosition = 0
    /// The items `trySample` opened (the bundled samples), by `ImportedItem.id`: they are not shared to the Filter Market.
    @ObservationIgnored var sampleItemIDs: Set<String> = []
    /// The swiped item that is still opening. Observed: `isOpeningItem` reads it, so the save button is redrawn when it ends
    /// (`importProgress` is already nil by then and writing nil again says nothing).
    var previewTask: Task<Void, Never>?
    @ObservationIgnored var projectTask: Task<Void, Never>?
    var photo: FilterEngine.Photo?
    var original: UIImage?
    var graded: UIImage?
    var thumbnails: [String: UIImage] = [:]
    var selected = "original" {
        didSet { if oldValue != selected { recordEditStep() } }
    }
    var group: String?
    var comparing = false
    // MARK: - Split compare
    /// Where the line is, 0...1 across the picture; the views read this. It is always there; it starts in the middle (SplitCompare.start).
    var splitFraction = SplitCompare.start
    /// The same position for the video frame handler, which runs off the main actor.
    @ObservationIgnored let split = SplitPosition(fraction: SplitCompare.start)
    /// The blur the open movie is drawn with: set from `light.blur`, read by the frame handler (see `VideoBlur`).
    @ObservationIgnored let videoBlur = VideoBlur()

    func setSplit(_ fraction: Double) {
        let clamped = SplitCompare.clamped(fraction)
        guard clamped != splitFraction else { return }
        splitFraction = clamped
        split.fraction = clamped
        refreshVideoFrame()
    }

    /// A paused movie shows the last frame it drew: a zero-tolerance seek to where it is draws it again through the handler.
    /// While it plays, the next frame uses the new position by itself.
    /// One seek at a time: dragging the line asks for many, and each zero-tolerance seek decodes a frame, so while one is
    /// under way the later asks fold into one more that draws the newest position (`RedrawGate`).
    func refreshVideoFrame() {
        guard let player, player.timeControlStatus != .playing, player.currentItem != nil else { return }
        guard redrawGate.request() else { return }
        redrawFrame(of: player)
    }

    private func redrawFrame(of player: AVPlayer) {
        player.seek(to: player.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let again = self.redrawGate.finished()
                guard again else { return }
                if player === self.player, player.timeControlStatus != .playing { self.redrawFrame(of: player) } else { self.redrawGate = RedrawGate() }
            }
        }
    }
    @ObservationIgnored var redrawGate = RedrawGate()
    @ObservationIgnored var holding: Task<Void, Never>?
    @ObservationIgnored var importTask: Task<Void, Never>?
    /// Counts the imports that reached `open(items:)`; an older one that wakes up after a newer began only cleans up after itself.
    @ObservationIgnored var importGeneration = 0
    /// How many `open(items:)` calls are running.
    var importsInFlight = 0
    /// The batch state of the picture that is open, kept while an import is running (its state is swapped in before the
    /// picture is); nil when no import runs. A failed or superseded import puts this back.
    @ObservationIgnored var committedBatch: BatchState?
    var restoringProjectState = false
    var importProgress: Double?
    var opened = 0
    var shared: SharedFiles?
    /// What the share sheet is showing. Its batch folder is held until the sheet closes, so nothing clears it meanwhile.
    @ObservationIgnored var lastShared: SharedFiles? {
        didSet {
            BatchExport.release(oldValue?.urls ?? [])
            BatchExport.hold(lastShared?.urls ?? [])
        }
    }
    /// A short confirmation shown over the picture ("Saved to Photos").
    var status: String?
    var showsSaveCheck = false
    @ObservationIgnored var statusTask: Task<Void, Never>?
    /// Photos access is off: the alert offers Settings.
    var photosAccessMessage: String?
    @ObservationIgnored var pendingDestination = SaveDestination.photos
    #if DEBUG
    /// Replaces the store's answer to "may this be saved?"; for tests. Not in a release build: there the store always decides.
    @ObservationIgnored var exportGate: (() async -> Bool)?
    #endif
    @ObservationIgnored var photoSaver: any PhotoSaving = PhotoLibrarySaver()
    @ObservationIgnored var folderExporter: any FolderExporting = FilesExporter()
    @ObservationIgnored let defaults: UserDefaults

    // Colour reference: the state lives in `ReferenceSession`, forwarded here.
    @ObservationIgnored let referenceSession = ReferenceSession()
    /// The correction is on; true again whenever something new is opened that has a reference.
    var usesColorReference = true {
        didSet { if oldValue != usesColorReference { recordEditStep() } }
    }
    /// The reference in effect for the open item: the one in its own file, else the batch's reference shot.
    var activeReference: ActiveColorReference? {
        get { referenceSession.active }
        set { referenceSession.active = newValue }
    }
    /// The reference shot the person chose for the whole batch (a photo of the BOKKI Chart screen in it).
    var batchReference: ActiveColorReference? {
        get { referenceSession.batch }
        set { referenceSession.batch = newValue }
    }
    /// A chart the scan found in the open item or the batch, offered as "Use as reference".
    var chartCandidate: ChartReference.Fit? {
        get { referenceSession.chartCandidate }
        set { referenceSession.chartCandidate = newValue }
    }
    var ownReference: CameraColorReference? {
        get { referenceSession.own }
        set { referenceSession.own = newValue }
    }
    var scanTask: Task<Void, Never>? {
        get { referenceSession.scanTask }
        set { referenceSession.scanTask = newValue }
    }

    // Export options
    var exportSettings = ExportSettings() {
        didSet {
            Self.store(exportSettings, in: defaults)
            if oldValue.toneMatch != exportSettings.toneMatch { refreshMatch() }
        }
    }
    /// The open movie's size as played, for the options that depend on it.
    var videoSize: CGSize? {
        get { videoSession.size }
        set { videoSession.size = newValue }
    }
    var tuning: FilterLook? {
        didSet {
            if tuning != nil {
                scheduleScopes()
            } else if oldValue != nil {
                recipeSettle?.cancel()
                recipeDraft = false
                dragging = false
                recordEditStep()
            }
        }
    }
    /// The save button by the look's name: the city picker is up for this look.
    var savingAs: FilterLook?
    var recipeRevision = 0 {
        didSet { syncFavorite() }
    }
    /// The looks kept with their settings (the Favorites tab).
    var favorites: [Favorite] = []
    var importingCube = false
    /// The light-effects sheet is up.
    var showsLight = false
    /// The crop and adjust panel is up (2026-12-01, `EditorModel+Picture`), on `pictureTab`.
    var showsPicture = false
    var pictureTab = PicturePanelTab.crop
    /// The adjustment the Adjust tab's slider moves.
    var adjustSlider = PictureAdjust.Slider.exposure
    /// The crop box is being dragged: the thirds grid shows.
    var croppingNow = false {
        didSet { if oldValue, !croppingNow { recordEditStep() } }
    }
    /// A movie trim handle is being dragged: history commits once when released.
    var trimmingNow = false {
        didSet { if oldValue, !trimmingNow { recordEditStep() } }
    }
    /// The before picture framed like the picture (nil when the picture on screen is not framed), so the split line and the
    /// hold compare the same part.
    var framedOriginal: UIImage?
    @ObservationIgnored var framedOriginalKey = ""
    /// The open movie's adjustments, read by its preview on every frame.
    @ObservationIgnored let videoPicture = VideoPicture()
    /// The open movie's look strength and face protection switch, read by its preview on every frame.
    @ObservationIgnored let videoLookControls = VideoLookControls()
    /// The effect whose light the photo places now: its controls are open on the Light tab (`lightPoint`).
    var placingLight: PlacedLight?
    /// Active bottom deck tab (`Looks` carousel vs `Tools` grid).
    var deckTab: EditorDeckTab = .looks
    /// The person folded the graphs away to see the picture larger (`hidesGraphs` says whether they are).
    var foldsGraphs = true
    /// The project-name question is up.
    var namingProject = false
    var projectName = ""
    /// The saved projects, shown on the first screen.
    var projects: [Projects.Summary] = []
    var exporting = false
    var message: String?
    /// The Filter Market sheet and what it shows (EditorModel+Market.swift).
    var market = MarketState()
    @ObservationIgnored let marketClient: MarketClient
    var facts = ""
    var captureLook: CaptureLook?
    var camDevelopedRaw = false
    @ObservationIgnored var strengthBeforeCapture: Double?
    // The open movie: the state lives in `VideoSession`, forwarded here.
    @ObservationIgnored let videoSession = VideoSession()
    var video: URL? {
        get { videoSession.url }
        set { videoSession.url = newValue }
    }
    var player: AVPlayer? {
        get { videoSession.player }
        set { videoSession.player = newValue }
    }
    var firstFrame: CMTime {
        get { videoSession.firstFrame }
        set { videoSession.firstFrame = newValue }
    }
    var compositions: [String: AVVideoComposition] {
        get { videoSession.compositions }
        set { videoSession.compositions = newValue }
    }
    var shownComposition: String? {
        get { videoSession.shownComposition }
        set { videoSession.shownComposition = newValue }
    }
    var exportProgress: Double?
    /// "3 of 12 · about 2 min left" while a batch runs; nil otherwise.
    var progressText: String?
    @ObservationIgnored var batchStarted: Date?
    @ObservationIgnored var batchDone = 0
    @ObservationIgnored var batchTotal = 0
    @ObservationIgnored var exportTask: Task<Void, Never>?
    /// One export at a time for the whole app, Shortcuts included; tests give a model a gate of its own.
    @ObservationIgnored var processGate = ExportGate.shared
    /// The user album a batch saved to Photos goes into; nil for none.
    @ObservationIgnored var batchAlbumTitle: String?
    /// What was measured of the batch's items for Match colors, kept so nothing is measured twice.
    @ObservationIgnored let matchStats = MatchStatsCache()
    /// Trim, join and music of the movie panel (2026-12-01).
    var movieDesk = MovieDesk()
    /// Light trails and stars (PRO), photos only.
    var light = LightEffects.off {
        didSet {
            defer { if light != oldValue { recordEditStep() } }
            guard video != nil else { return }
            // The movie's adjustments are read on every frame, like its blur: a paused movie is drawn again.
            if light.picture?.adjust != oldValue.picture?.adjust { syncVideoPicture() }
            let blurChanged = light.blur != oldValue.blur || light.movie != oldValue.movie
            guard blurChanged || light.picture?.adjust != oldValue.picture?.adjust else { return }
            if blurChanged { syncVideoBlur() }
            refreshVideoFrame()
        }
    }
    /// The part of the open photo that takes the look (PRO); nil: the whole picture.
    var cutout: Cutout? {
        didSet { recordEditStep() }
    }
    @ObservationIgnored var cutoutCanvas: MaskCanvas?
    /// What MobileSAM made of the open photo, so each tap after the first is quick.
    @ObservationIgnored var samCache: (key: ObjectIdentifier, embedding: MobileSAM.Embedding)?
    var cutoutOverlay: UIImage?
    /// The red wash softened by Blend width (made when asked for, once per change).
    @ObservationIgnored var blendOverlayCache: (revision: Int, feather: Double, image: UIImage?)?
    @ObservationIgnored var blendBandCache: (revision: Int, feather: Double, image: UIImage?)?
    @ObservationIgnored var layerCoverageCache: (mask: CGImage, key: String, image: CGImage)?
    @ObservationIgnored var handover: Handover?
    @ObservationIgnored var layerEdgeCache: (coverage: CGImage, path: Path)?
    /// Undo and redo in the cut-out.
    var cutoutHistory = MaskHistory()
    var showsCutout = false {
        didSet { if oldValue, !showsCutout { recordEditStep() } }
    }
    /// The tool in hand and the finger's marks in the cut-out sheet.
    let cutoutDesk = CutoutDesk()
    /// Words, stickers, a drawing and a frame on the open photo, and the Decorate panel's state (`EditorModel+Decor`).
    let decorDesk = DecorDesk()
    var showsDecor = false
    /// The collage maker is open (`CollageView`), and what it is making.
    var showsCollage = false
    let collageDesk = CollageDesk()
    /// The Retouch screen (2026-12-01): beauty, spots, the eraser and old photo repair (`EditorModel+Retouch`).
    var showsRetouch = false
    let retouchDesk = RetouchDesk()
    /// The layer picked with the previews on the picture: the whole picture, or one of the two the Lasso separated. The look
    /// list, the strength slider and the light panel all change this one.
    var lightLayer = LightLayer.whole
    /// Something is chosen in the cut-out. An empty one takes nothing: the whole picture takes the look again.
    var cutoutHasPixels = false {
        didSet {
            // A batch photo that gets layers takes its own choice from here on; the others keep what was chosen until now.
            if cutoutHasPixels, !oldValue, !restoringEdit, batch.count > 1, sharedChoice == nil { sharedChoice = currentChoice }
            if oldValue != cutoutHasPixels { recordEditStep() }
        }
    }
    /// Per-item main editor Undo / Redo / Reset history (`EditorHistory.swift`).
    var editHistory = EditorHistory()
    @ObservationIgnored var restoringHistory = false
    @ObservationIgnored var combiningHistoryDepth = 0
    @ObservationIgnored var initialItemPhoto: FilterEngine.Photo?
    @ObservationIgnored var initialItemOriginal: UIImage?
    /// The own edits of the batch's separated photos, by `ImportedItem.id` (the open one's is on screen).
    @ObservationIgnored var photoEdits: [String: PhotoEdit] = [:]
    /// While the open photo of a batch has its own choice: what the rest of the batch shares.
    var sharedChoice: LookChoice?
    /// A kept edit is being put back: nothing of it is the person's new choice.
    @ObservationIgnored var restoringEdit = false
    /// A project's state is being put back: an item move inside it writes no automatic project (it would be a new one, as the
    /// opened project's own is joined only after).
    @ObservationIgnored var applyingProject = false
    /// The automatic project (`EditorModel+Autosave`).
    @ObservationIgnored var autosave: AutosaveSession?
    @ObservationIgnored var autosaveTask: Task<Void, Never>?
    @ObservationIgnored var autosaveFailed = false
    /// A brush or eraser stroke is under way (`beginCutoutStroke` … `endCutoutStroke`).
    @ObservationIgnored var cutoutStroking = false
    /// A slider is being dragged: the picture is drawn smaller until the finger lifts, so it keeps up (`draftSide`).
    var dragging = false {
        didSet {
            if oldValue, !dragging {
                syncFavorite()
                recordEditStep()
            }
        }
    }
    nonisolated static let draftSide: CGFloat = 1024
    /// The colour editor changed the recipe: the picture is drawn at `draftSide` while edits keep coming, and once at full
    /// size when they pause for `recipeSettleDelay`. The editor's sliders and curves have no "finger lifted" to report.
    @ObservationIgnored private var recipeSettle: Task<Void, Never>?
    @ObservationIgnored private var recipeDraft = false
    nonisolated static let recipeSettleDelay: Duration = .milliseconds(350)

    func recipeEdited() {
        if !dragging { dragging = true; recipeDraft = true }
        recipeRevision += 1
        guard recipeDraft else { return }
        recipeSettle?.cancel()
        recipeSettle = Task { [weak self] in
            try? await Task.sleep(for: Self.recipeSettleDelay)
            guard !Task.isCancelled, let self, self.recipeDraft else { return }
            self.recipeDraft = false
            self.dragging = false
        }
    }
    /// How much a tap with Pick takes: 1 the whole thing, 0.5 the thing, 0 a part (see `MobileSAM.choose`).
    var pickSensitivity = 1.0
    /// The lasso follows the photo's edges (`MagneticLasso`); `lassoSensitivity` is how far and how faint an edge may pull the line.
    var magneticLasso = true
    var lassoSensitivity = 0.5
    /// The colour picked from the photo (Colour tool, or for the brush), and how far from it still counts (Range).
    var cutoutColour: ColourRange.Colour?
    var colourRange = 0.3
    /// Brush and Erase work only on the picked colour.
    var brushColourOnly = false
    /// The photo in Lab at the mask's size, made once per picture.
    @ObservationIgnored var cutoutLab: (key: ObjectIdentifier, lab: ColourRange.Lab)?
    /// The mask for the picked colour and range, kept while they stay the same (the brush uses it on every stroke).
    @ObservationIgnored var colourMaskCache: (colour: ColourRange.Colour, range: Double, image: CGImage)?
    /// The last colour choice and the mask as it was before it: moving Range redoes that choice in place.
    @ObservationIgnored var lastColourPick: CGImage?
    var activeCutout: Cutout? { cutoutHasPixels ? cutout : nil }
    /// The RAW slider's value while it moves; the photo is developed again when it is let go (`commitRawBoost`).
    var rawBoostDraft = RawDevelopParams.defaultBoost
    /// Counts RAW developments, so the picture is drawn again after one.
    var rawRevision = 0
    @ObservationIgnored var rawTask: Task<Void, Never>?
    /// How many RAW photos of the batch the open one can be stacked with (itself included); nil hides "Stack".
    var rawStackOffer: Int?
    /// A stack is being made from the batch.
    var isStacking = false
    /// The batch items the offer would stack with the open photo, nearest in time first (`RawStacking.selection`).
    @ObservationIgnored var rawStackPlan: [String] = []
    /// What the batch's RAW items said about themselves, by item id, so a swipe back does not read them again.
    @ObservationIgnored var rawFrameFacts: [String: RawStacking.Frame] = [:]
    @ObservationIgnored var stackScanTask: Task<Void, Never>?
    /// What the RAW handover of the running import has to say (side files refused), shown once it has opened.
    @ObservationIgnored var pendingRawNote: String?
    var strength = 10.0 {
        didSet {
            if oldValue != strength {
                syncVideoLookControls()
                if video != nil { refreshVideoFrame() }
                syncFavorite()
                recordEditStep()
            }
        }
    }
    var usesFaces = true {
        didSet {
            if oldValue != usesFaces {
                syncVideoLookControls()
                if video != nil { refreshVideoFrame() }
                syncFavorite()
                recordEditStep()
            }
        }
    }

    func syncVideoLookControls() {
        videoLookControls.set(intensity: intensity, usesFaces: usesFaces)
    }
    /// The LOG button: D-Log footage converted by hand. Apple Log is found by itself (`detectedLog`).
    var lookSlate: OsmoSlate?
    var slateCamera: OsmoSlate.Camera? { lookSlate?.isLog == true ? lookSlate?.camera : nil }
    var slateRevision = 0
    var installingInput = false
    var slateInput: DLogConversion?
    var convertsLog = false {
        didSet {
            if oldValue != convertsLog {
                logChanged()
                recordEditStep()
            }
        }
    }
    /// The Log flavour the open movie's file declares, if any. Such a movie is always converted, and the button shows it.
    var detectedLog: LogKind?
    var scopes: LookScopes?
    /// How many graph views are on screen; the graphs are measured only while there is one (or the tuning sheet is up).
    @ObservationIgnored var scopeViews = 0
    @ObservationIgnored var scopeTask: Task<Void, Never>?
    @ObservationIgnored var thumbnailTask: Task<Void, Never>?
    @ObservationIgnored var tunedThumbnailTask: Task<Void, Never>?
    /// The bundled sample the looks are drawn from while nothing is open.
    @ObservationIgnored var placeholderPhoto: FilterEngine.Photo?
    /// Counts what has been opened, so a slower, older load can tell that something newer came in and drop its result.
    @ObservationIgnored var openingSerial = 0

    /// `marketClient`: tests give one with its own keychain, so an account left on the phone is not seen.
    init(store: Store? = nil, defaults: UserDefaults = .standard, marketClient: MarketClient = MarketClient()) {
        self.store = store ?? Store()
        self.defaults = defaults
        self.marketClient = marketClient
        exportSettings = Self.loadSettings(from: defaults)
        favorites = Favorites.load(from: defaults)
        decorDesk.onHistoryChange = { [weak self] coalesce in
            self?.recordEditStep(coalesce: coalesce)
        }
        installDebugLibrary()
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

    /// What is done to a movie's picture before the look, as part of a key: the detected Log flavour, the manual conversion, or none.
    var logKey: String {
        if let detectedLog { return detectedLog.rawValue }
        guard convertsLog else { return "off" }
        return slateCamera.map { "\($0.rawValue)-\(slateRevision)" } ?? "manual"
    }

    /// What the thumbnails and graphs of the open item are given before the look: the colour correction and, for a movie, its
    /// Log conversion, the same as the preview and the saved file get.
    var previewCorrection: (@Sendable (CIImage) -> CIImage)? {
        let reference = correction
        let conversion = video != nil ? logConversion : nil
        let match = matchAdjustment
        // A conversion starts from the movie's first frame as stored (`VideoFilter.storedStill`), not from the poster, which was
        // made for showing and is already SDR: the same values the playing preview and the saved file start from.
        let stored = conversion != nil ? videoStoredStill : nil
        guard reference != nil || conversion != nil || match != nil else { return nil }
        return { image in
            let start = stored.map { Self.fitted($0, to: image.extent) } ?? image
            let corrected = reference?(start) ?? start
            let converted = conversion?.apply(to: corrected) ?? corrected
            return match?.apply(to: converted) ?? converted
        }
    }

    /// `image` stretched onto `extent`: the stored still in place of the poster at whatever size the engine drew it.
    nonisolated static func fitted(_ image: CIImage, to extent: CGRect) -> CIImage {
        let from = image.extent
        guard from.width > 0, from.height > 0, extent.width > 0, extent.height > 0, from.width.isFinite, from.height.isFinite else { return image }
        let move = CGAffineTransform(translationX: -from.minX, y: -from.minY)
            .concatenating(CGAffineTransform(scaleX: extent.width / from.width, y: extent.height / from.height))
            .concatenating(CGAffineTransform(translationX: extent.minX, y: extent.minY))
        return image.transformed(by: move).cropped(to: extent)
    }

    /// The Log conversion changed: what was drawn with the old one is drawn again.
    func logChanged() {
        refreshMatch()
        guard video != nil else { return }
        videoSession.resetCompositions()
        thumbnails = [:]
        if let photo { _ = startThumbnails(photo, followsCancellation: false) }
    }

    /// Part of every key that stands for rendered pictures: changes with the reference and with the switch.
    var referenceKey: String {
        guard correction != nil, let reference = activeReference?.reference else { return "ref-off" }
        return "ref-\(reference.matrix.map { String(format: "%.5f", $0) }.joined(separator: ","))"
    }

    /// Sets what the open item's own file carries; without one the batch's reference shot stands in.
    func setReference(own: CameraColorReference?) {
        referenceSession.setOwn(own)
    }

    /// Turning the correction off is always allowed; turning it on is PRO (대표 2026-11-28).
    func toggleColorReference() {
        guard usesColorReference || proTool(.chart) else { return }
        usesColorReference.toggle()
        referenceChanged()
    }

    /// Everything drawn with the old correction is drawn again.
    func referenceChanged() {
        refreshMatch()
        videoSession.resetCompositions()
        thumbnails = [:]
        if let photo { _ = startThumbnails(photo, followsCancellation: false) }
    }

    /// "Use as reference": the chart found in the batch corrects every item that has no reference of its own.
    func useChartAsReference() {
        guard let fit = chartCandidate else { return }
        batchReference = ActiveColorReference(fit.reference, source: .referenceShot)
        chartCandidate = nil
        referenceSession.cancelScan()
        setReference(own: ownReference)
        usesColorReference = allows(.chart)
        referenceChanged()
        FilterAnalytics.feature("chart", "open")
    }

    var selectedLook: FilterLook? { looks.first { $0.id == selected } ?? (selected == plainLook.id ? plainLook : nil) }

    static let formulaGroupName = "ƒ(x)"

    /// FX1228 is a display priority only. CAM owns availability, names, groups and colour.
    private static let featuredFormulas: Set<String> = [
        "shotguide-kanazawa_silk", "shotguide-bergen_glass", "shotguide-lecce_honey",
        "shotguide-oaxaca_clay", "shotguide-busan_ferry", "shotguide-detroit_steel",
        "shotguide-tangier_dusk", "shotguide-turku_mist", "shotguide-cairns_reef",
        "shotguide-arles_silver", "shotguide-jaipur_rose", "shotguide-valparaiso_ink"
    ]

    static func formulaLooks(from usable: [FilterLook]) -> [FilterLook] {
        var featured: [FilterLook] = []
        var other: [FilterLook] = []
        for look in usable where look.usesColorFormula {
            if featuredFormulas.contains(look.id) { featured.append(look) }
            else { other.append(look) }
        }
        return featured + other
    }

    /// Virtual group chip collecting every bundled Korean city look (대표 2026-12-14).
    static let koreaGroupName = "Korea"

    /// Bundled Korean city looks in the order they appear in `looks` (original groups keep them too).
    nonisolated static func koreaLooks(from looks: [FilterLook]) -> [FilterLook] {
        looks.filter { $0.id.hasPrefix("shotguide-") && CameraLUTPresets.flag(forIdentifier: $0.id) == "🇰🇷" }
    }

    /// The groups after All, Favorites and formulas: Korea, the city groups, User filters once the app ships some, the person's own.
    var groupNames: [String] {
        let community = looks.contains { $0.group == CommunityLooks.groupName } ? [CommunityLooks.groupName] : []
        return [Self.koreaGroupName] + CameraLUTPresets.groupNames + community + [UserLooks.groupName]
    }

    /// The looks of the chosen group. A movie is not offered the looks that are for photos only.
    var visibleLooks: [FilterLook] {
        let usable = video == nil ? looks : looks.filter { !$0.isPhotoOnly }
        guard let group else { return usable }
        if group == Favorites.groupName { return Favorites.looks(usable, favorites: favorites) }
        if group == Self.formulaGroupName { return Self.formulaLooks(from: usable) }
        if group == Self.koreaGroupName { return Self.koreaLooks(from: usable) }
        return usable.filter { $0.group == group }
    }

    /// Strength 1...10 on the slider is 0.1...1 of the look.
    nonisolated static func intensity(forStrength strength: Double) -> Double { strength / 10 }

    var intensity: Double { Self.intensity(forStrength: strength) }

    /// Changes whenever the picture or its graphs have to be drawn again.
    var renderKey: String {
        "\(opened)|\(looks.count)|\(sceneEdition.rawValue)|\(selected)|\(strength)|\(usesFaces)|\(logKey)|\(recipeRevision)|\(referenceKey)|\(matchKey)|\(light.key)|\(activeCutout?.key ?? "-")|\(dragging)|\(rawRevision)|\(pictureViewKey)|\(shownPoster?.key ?? "-")"
    }

    var showsEditor: Bool { photo != nil || player != nil }

    /// Whether the graphs are folded away now.
    var hidesGraphs: Bool { Self.hidesGraphs(folded: foldsGraphs, light: showsLight || showsPicture || showsDecor) }

    /// Whether any editing tool or scopes panel is currently active (shown as a subtle rose dot on the `Tools` tab).
    var hasActiveTools: Bool {
        !foldsGraphs || !lightIsEmpty || activeCutout != nil || !decorDesk.decoration.isEmpty || framingIsSet || adjustIsSet
    }

    /// Never under the light panel: it takes the room of the controls, so they keep their full height while it is open.
    nonisolated static func hidesGraphs(folded: Bool, light: Bool) -> Bool { folded && !light }
    /// The editor's screen: with something open, or after closing it.

    // MARK: Launch

    /// The free version (trial never started, or over) sees the purchase screen at every launch (대표 2026-11-20).
    nonisolated static func offersAtLaunch(_ access: Access) -> Bool {
        access == .notStarted || access == .expired
    }

    func offerAtLaunch() {
        #if DEBUG
        CreatorProbe.ready.record()
        #endif
        defer {
            launchOfferDecided = true
            presentChartPickerIfReady()
            presentBYOASettingsIfReady()
        }
        var offer = Self.offersAtLaunch(store.access) && !showsPaywall
        #if DEBUG
        // UI tests choose the access themselves; the screen comes up only when one asks for it.
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-BokkiAccess"), !arguments.contains("-BokkiLaunchOffer") { offer = false }
        #endif
        guard offer else {
            launchCover = false
            return
        }
        // No slide-up: the purchase screen is simply there, over the cover.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { showsPurchases = true }
    }

    /// The purchase screen that came up at launch has closed (or never will): the editor shows.
    func launchOfferClosed() {
        launchCover = false
        presentChartPickerIfReady()
        presentBYOASettingsIfReady()
    }

    func start() async {
        projects = Projects.list()
        Task {
            await store.load(accessKnown: { offerAtLaunch() })
        }
        // A slow entitlement read (it may ask Apple for the time) never keeps the editor hidden for long.
        Task {
            try? await Task.sleep(for: .seconds(2))
            if launchCover, !showsPurchases { launchCover = false }
        }
        // Folders of earlier runs go on a background thread (the first screen does not wait for the disk); nothing is opened
        // before this is done, since `start()` waits for it.
        await Task.detached(priority: .utility) {
            Self.removeLeftoverVideos()
            ExportFiles.removeAll()
            BatchExport.removeLeftoversAtLaunch()
            Projects.removeUnfinished()
        }.value
        UserLooks.installSavedRecipes()
        #if DEBUG
        let early = ProcessInfo.processInfo.arguments.contains("-BokkiDemoEarly")
        if early {
            Task { await openDebugPhoto() }
            try? await Task.sleep(for: .seconds(6))
        }
        #endif
        // About 30 cube files: off the main thread, or the first screen waits for them.
        // The high-performance looks are listed only on the phones that compute them (대표 2026-12-01).
        HighPerformance.install()
        // The approved looks people registered (User filters) stand on the city looks: read with them, before any is drawn.
        let read = await Task.detached(priority: .userInitiated) { () -> ([FilterLook], Int) in
            let cities = FilterEngine.loadLooks()
            let community = CommunityLooks.load(bases: cities)
            return (cities + community.looks + [UserLooks.customLook], community.skipped)
        }.value
        looks = read.0
        configureScenes(sceneEdition)
        presentChartPickerIfReady()
        presentBYOASettingsIfReady()
        // A shipped file the app can't read whole is a mistake of the release, not the person's: logged, not shown.
        if read.1 > 0 { print("UserFilters.json: \(read.1) entries left out") }
        // After the cities, so a large imported cube does not hold up the list.
        let bundled = looks
        let loaded = await Task.detached(priority: .userInitiated) { UserLooks.loadImportedCounting(bases: bundled) }.value
        // A look imported while these were loading is already in the list.
        let known = Set(looks.map(\.id))
        looks += loaded.looks.filter { !known.contains($0.id) }
        // A look of one's own that no longer reads is said once, not dropped without a word.
        if message == nil, let text = UserLooks.unreadableText(loaded.unreadable) { message = text }
        #if DEBUG
        await FilterBench.runIfAsked(looks: looks, engine: engine)
        #endif
        // In the background: the row of thumbnails does not wait for it.
        Task { [engine] in await engine.warmUp() }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-BokkiDemoOpenAlbum") {
            await openDebugAlbum()
            return
        }
        // A requested demo builds its own thumbnail row. Do not render a placeholder row first.
        if !early, ProcessInfo.processInfo.arguments.contains("-BokkiDemoPhoto") {
            await openDebugPhoto()
            return
        }
        #endif
        // A picture opened before the looks were ready has no thumbnails yet; with none open, the sample's.
        if let photo { await makeThumbnails(photo) } else { await showPlaceholderThumbnails() }
        #if DEBUG
        if !early { await openDebugPhoto() }
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25):
        // openDebugMarket()
        #endif
    }

    func step(_ by: Int) {
        let list = visibleLooks
        // With a layer picked the next look is the one after that layer's own.
        let current = shownLook?.id ?? selected
        guard let index = list.firstIndex(where: { $0.id == current }) ?? (list.isEmpty ? nil : 0) else { return }
        choose(list[min(max(index + by, 0), list.count - 1)])
    }

    /// How opening one item went: it is open, it could not be read, or something newer was opened meanwhile (or it was cancelled).
    enum OpenOutcome { case opened, failed, superseded }

    /// `keepsCopy`: the file is part of a batch that saves later, so it must stay. `reportsFailure` shows the alert on failure.
    @discardableResult
    func load(_ item: ImportedItem, keepsCopy: Bool = false, reportsFailure: Bool = true, waitsForRow: Bool = true) async -> OpenOutcome {
        defer { if !Task.isCancelled { importProgress = nil } }
        func failed(_ text: String) -> OpenOutcome {
            if reportsFailure, !Task.isCancelled { message = text }
            return Task.isCancelled ? .superseded : .failed
        }
        switch item {
        case .file(let url):
            if item.isMovie {
                // A batch keeps its copy for saving; the open movie is deleted when it closes, so it gets one of its own.
                var shown = url
                if keepsCopy {
                    shown = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)")
                        .appendingPathExtension(url.pathExtension)
                    guard (try? FileManager.default.copyItem(at: url, to: shown)) != nil else {
                        return failed("This video could not be read.")
                    }
                }
                guard !Task.isCancelled else {
                    if shown != url { try? FileManager.default.removeItem(at: shown) }
                    return .superseded
                }
                return await open(video: shown, reportsFailure: reportsFailure, waitsForRow: waitsForRow)
            }
            let data = await Task.detached(priority: .userInitiated, operation: { try? Data(contentsOf: url) }).value
            // The file's date is the date stamp's fallback when the camera wrote none.
            let fileDate = Self.fileDate(of: url)
            // The copy goes when it is not kept, also when the import was cancelled meanwhile.
            if !keepsCopy { try? FileManager.default.removeItem(at: url) }
            guard let data else { return failed("This photo could not be read.") }
            guard !Task.isCancelled else { return .superseded }
            return await open(data, fileDate: fileDate, reportsFailure: reportsFailure, waitsForRow: waitsForRow)
        case .asset(let libraryItem):
            // `open(items:)` fetches the item it opens itself; this is for a caller that loads one directly.
            switch await fetchOpened(libraryItem) {
            case .success(let url): return await load(.file(url), keepsCopy: keepsCopy, reportsFailure: reportsFailure, waitsForRow: waitsForRow)
            case .failure(let error): return failed(Self.libraryText(error))
            }
        case .picker(let item):
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                guard let file = await loadVideoFile(item) else { return failed("This video could not be read.") }
                guard !Task.isCancelled else {
                    try? FileManager.default.removeItem(at: file.url)
                    return .superseded
                }
                return await open(video: file.url, reportsFailure: reportsFailure, waitsForRow: waitsForRow)
            }
            // An iCloud photo that cannot be fetched (offline) fails here.
            guard let data = try? await item.loadTransferable(type: Data.self) else { return failed("This photo could not be read.") }
            guard !Task.isCancelled else { return .superseded }
            return await open(data, reportsFailure: reportsFailure, waitsForRow: waitsForRow)
        }
    }

    /// When the file was last changed (kept by a copy, unlike its creation date), if the file system knows.
    nonisolated static func fileDate(of url: URL) -> Date? {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return values?.contentModificationDate ?? values?.creationDate
    }

    @discardableResult
    func open(_ data: Data, fileDate: Date? = nil, reportsFailure: Bool = true, waitsForRow: Bool = true) async -> OpenOutcome {
        openingSerial += 1
        let token = openingSerial
        thumbnailTask?.cancel()
        // A developed result carries its recipe: kept, so its RAW opens the same way when it comes.
        let developedLook = learnRawRecipe(from: data)
        let loaded = await engine.load(data, fileDate: fileDate)
        guard token == openingSerial, !Task.isCancelled else { return .superseded }
        guard let loaded else {
            if reportsFailure { message = "This photo could not be read." }
            return .failed
        }
        let newSingle = handover?.readsLookSlate == true
        leaveForHandover()
        closeVideo()
        selected = plainLook.id
        facts = "\(loaded.formatLabel) \(Int(loaded.source.extent.width))×\(Int(loaded.source.extent.height))"
        if let stack = loaded.rawStack {
            facts += " · \(stack.merged) stacked"
            if let note = RawStacking.mergedText(merged: stack.merged, of: stack.frames), reportsFailure { message = note }
        }
        setReference(own: loaded.colorReference)
        // The chart correction is PRO: without it the picture opens as it came.
        usesColorReference = allows(.chart)
        if newSingle, loaded.rawStack == nil {
            if loaded.rawDevelop != nil {
                let key = RawRecipes.facts(type: loaded.info.uti, filename: "", properties: loaded.info.properties).captureKey
                if let recipe = engine.recipes.recipe(forKey: key), recipe.author == .cam {
                    camDevelopedRaw = true
                    acceptCapture(CaptureLook.raw(recipe))
                }
            } else {
                acceptCapture(developedLook ?? CaptureLook.photo(loaded.info.properties))
            }
        }
        await show(loaded, token: token, waitsForRow: waitsForRow)
        return token == openingSerial ? .opened : .superseded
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

    nonisolated static var pickedFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("picked", isDirectory: true) }

    /// Picked movies from an earlier run; `closeVideo` removes them during one.
    nonisolated static func removeLeftoverVideos() {
        try? FileManager.default.removeItem(at: pickedFolder)
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("source-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    // MARK: Pictures

    /// `token` is the `openingSerial` of the open that produced `loaded`; when something newer was opened meanwhile, nothing is written.
    /// `waitsForRow` false: returns as soon as the picture is on screen and draws the row of looks on its own (a swiped
    /// item or a movie's first frame, so Save, playback and the next swipe do not wait for the row).
    func show(_ loaded: FilterEngine.Photo, token: Int? = nil, waitsForRow: Bool = true, posterImage: UIImage? = nil) async {
        let token = token ?? openingSerial
        guard token == openingSerial else { return }
        photo = loaded
        rawBoostDraft = loaded.rawDevelop?.boostAmount ?? RawDevelopParams.defaultBoost
        rawTask?.cancel()
        scanRawStack()
        opened += 1
        resetCutout()
        thumbnails = [:]
        thumbnailTask?.cancel()
        usesFaces = !(loaded.isPoster && lookSlate?.adaptive == true)
        graded = nil
        framedOriginal = nil
        arriveFromHandover()
        // What it came as: never corrected, so holding the picture shows the untouched original.
        // From here on `loaded` is the open photo (the one before is gone), so a cancelled import (a newer pick still being
        // fetched, which may yet fail) does not leave it half drawn: the picture and the row are finished; only a newer open
        // (`token`) stops them.
        let engine = engine
        let first: UIImage? = if let posterImage {
            posterImage
        } else {
            await Task { await engine.preview(loaded, look: plainLook) }.value
        }
        guard token == openingSerial else { return }
        original = first
        initialItemPhoto = loaded
        initialItemOriginal = first
        resetEditHistory()
        // The picture is on screen: "Opening" is over, and saving is possible, while the row of thumbnails is still being drawn
        // (it used to stay up until the last one was done). A cancelled import's bar belongs to the newer pick.
        if !Task.isCancelled { importProgress = nil }
        startChartScan()
        let task = startThumbnails(loaded, followsCancellation: false)
        if waitsForRow { await task.value }
    }

    /// Launches thumbnail generation immediately on `@MainActor`, cancelling any earlier task and assigning `thumbnailTask`
    /// synchronously so callers can either fire-and-forget or await `task.value`.
    @discardableResult
    func startThumbnails(_ loaded: FilterEngine.Photo, followsCancellation: Bool = true) -> Task<Void, Never> {
        let isCurrent: @MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.photo.map { $0.source === loaded.source } ?? (self.placeholderPhoto?.source === loaded.source)
        }
        thumbnailTask?.cancel()
        let key = thumbnailKey, correction = previewCorrection
        let pool = loaded.isPoster ? looks.filter { !$0.isPhotoOnly } : looks
        let list = Self.thumbnailOrder(pool, selected: selected, visible: visibleLooks)
        let task = Task { @MainActor [weak self] in
            var pending: [String: UIImage] = [:]
            var flushedFirstBatch = false
            @MainActor func flush() {
                guard let self, !pending.isEmpty, isCurrent(), key == self.thumbnailKey else { pending = [:]; return }
                self.thumbnails.merge(pending) { _, new in new }
                pending = [:]
                flushedFirstBatch = true
            }
            for look in list {
                guard let self, !Task.isCancelled, self.thumbnails[look.id] == nil else { continue }
                let image = await self.engine.thumbnail(loaded, look: look, preCorrection: correction)
                guard isCurrent(), key == self.thumbnailKey else { return }
                pending[look.id] = image
                // Show the first visible strip promptly, then batch subsequent redraws.
                let batchSize = flushedFirstBatch ? Self.thumbnailBatch : min(Self.thumbnailBatch, 2)
                if pending.count >= batchSize { flush() }
            }
            flush()
        }
        thumbnailTask = task
        return task
    }

    /// Thumbnails of the looks that have none yet. One task at a time: a new call stops the one before it. They are
    /// written a few at a time, because every write redraws the stations. `followsCancellation`: false when the caller's
    /// cancellation must not stop the row (`show`); the next call still does.
    func makeThumbnails(_ loaded: FilterEngine.Photo, followsCancellation: Bool = true) async {
        let task = startThumbnails(loaded, followsCancellation: followsCancellation)
        if followsCancellation {
            await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        } else {
            await task.value
        }
    }

    nonisolated static let thumbnailBatch = 4

    /// The order the row is drawn in: the chosen look, then the looks of the group on screen, then the rest, so what the person
    /// sees fills in first.
    nonisolated static func thumbnailOrder(_ looks: [FilterLook], selected: String, visible: [FilterLook]) -> [FilterLook] {
        let first = looks.filter { $0.id == selected }
        var seen = Set(first.map(\.id))
        let shown = visible.filter { seen.insert($0.id).inserted }
        return first + shown + looks.filter { seen.insert($0.id).inserted }
    }

    /// With nothing open the row of looks is drawn from the bundled sample photo, so each look can be seen before a photo is chosen.
    /// The sample is never "opened": it has no picture, no save and no share.
    func showPlaceholderThumbnails() async {
        guard photo == nil, video == nil else { return }
        if placeholderPhoto == nil, let url = Self.sampleURLs().first(where: { $0.lastPathComponent.hasPrefix("sample-photo") }) {
            let engine = engine
            placeholderPhoto = await Task.detached(priority: .utility) { () -> FilterEngine.Photo? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return await engine.load(data)
            }.value
        }
        guard photo == nil, video == nil, let placeholder = placeholderPhoto, !looks.isEmpty else { return }
        await makeThumbnails(placeholder)
    }

    func renderSelected() async {
        let revision = renderKey
        guard let look = selectedLook else { return }
        if video != nil {
            syncVideoLookControls()
            let targetID = comparing ? plainLook.id : look.id
            let targetKey = compositionKey(targetID, corrected: !comparing)
            if shownComposition == targetKey, compositions[targetKey] != nil {
                refreshVideoFrame()
                return
            }
            if dragging {
                // Only framing (such as Crop Straighten) alters `compositionKey` mid-drag; debounce pipeline swaps while dragging.
                do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            }
            await apply(lookID: targetID, corrected: !comparing)
            return
        }
        guard let photo else { return }
        // "Original" has nothing to draw, unless the colour correction changes the picture.
        // A cut-out can give its parts looks of their own, so it has something to draw even when the whole picture is the original.
        // So can the frosted poster.
        let poster = shownPoster
        guard look.cube != nil || correction != nil || matchAdjustment != nil || !light.isEmpty || activeCutout != nil || poster != nil else { graded = nil; framedOriginal = nil; return }
        let shown = previewLight
        let image = await engine.preview(photo, look: look, intensity: intensity, usesFaces: usesFaces, preCorrection: previewCorrection, light: shown,
                                         cutout: activeCutout, side: dragging ? Self.draftSide : nil, poster: poster)
        guard !Task.isCancelled else { return }
        await frameOriginal(photo, geometry: shown.picture?.geometry)
        if !Task.isCancelled {
            graded = image
            renderedAgentKey = image != nil && revision == renderKey && !dragging && look.id.hasPrefix("shotguide-") ? revision : nil
        }
    }

    /// The graphs are drawn somewhere: a graph view is on screen, or the tuning sheet is up.
    var showsGraphs: Bool { scopeViews > 0 || tuning != nil }

    /// Measures the graphs after a short pause, so a dragged slider measures where it rests; nothing when no graph is shown.
    func measureSelected() async {
        guard showsGraphs else { return }
        let key = renderKey
        try? await Task.sleep(for: .milliseconds(120))
        guard !Task.isCancelled, showsGraphs, key == renderKey, let photo, let look = selectedLook else { return }
        let measured = await engine.scopes(photo, look: look, intensity: intensity, usesFaces: usesFaces, preCorrection: previewCorrection)
        if !Task.isCancelled, key == renderKey { scopes = measured }
        #if DEBUG
        measured.dumpIfAsked(look: look.id, strength: strength, usesFaces: usesFaces, cancelled: Task.isCancelled)
        #endif
    }

    /// Measures now, outside the render driver: a graph view appeared that the last measurement skipped.
    func scheduleScopes() {
        scopeTask?.cancel()
        scopeTask = Task { await measureSelected() }
    }

    func scopeViewAppeared() {
        scopeViews += 1
        if scopeViews == 1 { scheduleScopes() }
    }

    func scopeViewDisappeared() {
        scopeViews = max(0, scopeViews - 1)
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
        guard !exporting, !installingInput else { return }
        do {
            if let camera = OsmoSlate.Camera.allCases.first(where: { $0.accepts(url.lastPathComponent) }) {
                guard !isOpeningItem else { message = "Finish opening the video, then import the LUT."; return }
                installingInput = true
                defer { installingInput = false }
                let token = openingSerial
                let source = video
                let conversion = try await Task.detached(priority: .userInitiated) {
                    try UserLooks.installInput(url, for: camera)
                }.value
                guard !Task.isCancelled, token == openingSerial, source == video, !exporting else { return }
                if video != nil, slateCamera == camera {
                    slateInput = conversion
                    slateRevision += 1
                    if convertsLog { logChanged() } else { convertsLog = true }
                    message = "\(camera.name) D-Log M to Rec.709 applied. Check the preview before saving."
                } else {
                    message = "\(camera.name) D-Log M input LUT saved for BOKKI Look videos."
                }
                return
            }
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
        // The batch's shared choice, the separated photos' own edits and the cut-out's layers may hold it too: a save would
        // otherwise quietly draw the shared look in its place. Each goes to the plain one.
        let id = look.id
        if sharedChoice?.lookID == id { sharedChoice?.lookID = plainLook.id }
        photoEdits = photoEdits.mapValues { Self.edit($0, without: id) }
        if let current = cutout, let fixed = Self.cutout(current, without: id) { cutout = fixed }
    }

    /// `edit` with every use of the look `id` changed to the plain one.
    nonisolated static func edit(_ edit: PhotoEdit, without id: String) -> PhotoEdit {
        var fixed = edit
        if fixed.choice.lookID == id { fixed.choice.lookID = plainLook.id }
        if let cutout = fixed.cutout, let layers = Self.cutout(cutout, without: id) { fixed.cutout = layers }
        return fixed
    }

    /// `cutout` with a layer that has the look `id` given the plain one; nil when no layer has it.
    nonisolated static func cutout(_ cutout: Cutout, without id: String) -> Cutout? {
        guard cutout.insideLook?.id == id || cutout.outsideLook?.id == id else { return nil }
        var fixed = cutout
        if fixed.insideLook?.id == id { fixed.insideLook = plainLook }
        if fixed.outsideLook?.id == id { fixed.outsideLook = plainLook }
        return fixed
    }

    func refreshTunedThumbnail() {
        guard let photo, let look = selectedLook else { return }
        let correction = previewCorrection
        let key = thumbnailKey
        tunedThumbnailTask?.cancel()
        tunedThumbnailTask = Task {
            let image = await engine.thumbnail(photo, look: look, preCorrection: correction)
            // Another picture (or another correction) may have come in meanwhile: this one is not for it.
            guard !Task.isCancelled, self.photo?.source === photo.source, key == thumbnailKey else { return }
            thumbnails[look.id] = image
        }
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
            // Reported in steps of a hundredth: the progress ticks far more often, and each report is a hop to the main actor
            // that redraws the bar.
            let step = ProgressStep()
            observation = progress.observe(\.fractionCompleted) { progress, _ in
                let value = progress.fractionCompleted
                if step.passes(value) { onChange(value) }
            }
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

/// Lets a progress value through when it has moved by `step` since the last one let through, or reached the end.
final class ProgressStep: @unchecked Sendable {
    private let lock = NSLock()
    private var last = -1.0
    private let step: Double

    init(step: Double = 0.01) { self.step = step }

    func passes(_ value: Double) -> Bool {
        lock.withLock {
            guard value.isFinite, value >= 1 && last < 1 || abs(value - last) >= step else { return false }
            last = value
            return true
        }
    }
}
