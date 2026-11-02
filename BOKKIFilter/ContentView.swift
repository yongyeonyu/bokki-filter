import AVFoundation
import CameraLUTRender
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Sky, pink and yellow pastels, with a soft ink for reading. Each look is a station on a line.
private enum Style {
    static let ink = Color(red: 0.17, green: 0.22, blue: 0.35)
    static let faded = ink.opacity(0.62)
    static let track = ink.opacity(0.16)
    static let sky = Color(red: 0.74, green: 0.89, blue: 0.98)
    static let pink = Color(red: 0.99, green: 0.82, blue: 0.87)
    static let yellow = Color(red: 1, green: 0.94, blue: 0.70)
    static let rose = Color(red: 0.96, green: 0.60, blue: 0.72)
    /// The first screen, in full colour.
    static let dawn = LinearGradient(colors: [sky, pink, yellow], startPoint: .top, endPoint: .bottom)
    /// Behind a picture, too pale to pull on the colours being judged.
    static let paper = LinearGradient(colors: [sky.opacity(0.28), pink.opacity(0.2), yellow.opacity(0.28)],
                                      startPoint: .top, endPoint: .bottom)
    static func mono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }
}

/// The logo: three soft lenses overlapping. The app icon draws the same three circles.
private struct BokkiMark: View {
    var size: CGFloat

    var body: some View {
        let k = size / 674
        ZStack(alignment: .topLeading) {
            lens(Color(red: 0.63, green: 0.84, blue: 0.97), x: 0, y: 0, k)
            lens(Color(red: 0.98, green: 0.73, blue: 0.82), x: 222, y: 0, k)
            lens(Color(red: 1, green: 0.89, blue: 0.54), x: 111, y: 202, k)
        }
        .compositingGroup()
        .frame(width: size, height: size, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func lens(_ color: Color, x: CGFloat, y: CGFloat, _ k: CGFloat) -> some View {
        Circle().fill(color).opacity(0.82).frame(width: 452 * k, height: 452 * k).offset(x: x * k, y: y * k)
    }
}

/// The untouched picture; there is one before the cube files have been read.
private let plainLook = FilterLook(id: "original", name: "Original", group: nil, cube: nil)

struct ContentView: View {
    @State private var engine = FilterEngine()
    @State private var looks: [FilterLook] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    /// More than one picked: the first is shown, and saving goes through them all.
    @State private var batchItems: [PhotosPickerItem] = []
    @State private var photo: FilterEngine.Photo?
    @State private var original: UIImage?
    @State private var graded: UIImage?
    @State private var thumbnails: [String: UIImage] = [:]
    @State private var selected = "original"
    @State private var group: String?
    @State private var comparing = false
    @State private var holding: Task<Void, Never>?
    @State private var importTask: Task<Void, Never>?
    @State private var importProgress: Double?
    @State private var opened = 0
    @State private var shared: SharedFiles?
    @State private var lastShared: SharedFiles?
    @State private var tuning: FilterLook?
    @State private var recipeRevision = 0
    @State private var importingCube = false
    @State private var exporting = false
    @State private var message: String?
    @State private var facts = ""
    @State private var video: URL?
    @State private var player: AVPlayer?
    @State private var firstFrame = CMTime.zero
    @State private var compositions: [String: AVVideoComposition] = [:]
    @State private var shownComposition: String?
    @State private var exportProgress: Double?
    @State private var exportTask: Task<Void, Never>?
    @State private var strength = 10.0
    @State private var usesFaces = true
    @State private var convertsLog = false
    @State private var scopes: LookScopes?

    private var selectedLook: FilterLook? { looks.first { $0.id == selected } ?? (selected == plainLook.id ? plainLook : nil) }
    private var visibleLooks: [FilterLook] {
        guard let group else { return looks }
        return looks.filter { $0.group == group }
    }

    var body: some View {
        ZStack {
            if photo == nil, player == nil {
                Style.dawn.ignoresSafeArea()
                start
            } else {
                Color.white.ignoresSafeArea()
                Style.paper.ignoresSafeArea()
                editor
            }
            if let importProgress { opening(importProgress) }
        }
        .preferredColorScheme(.light)
        .sensoryFeedback(.selection, trigger: selected)
        .task {
            Self.removeLeftoverVideos()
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
        .onChange(of: pickerItems) { _, items in
            // Cleared below so the same thing can be picked again; that change is not a new pick.
            guard let item = items.first else { return }
            importTask?.cancel()
            importProgress = nil
            batchItems = items.count > 1 ? items : []
            pickerItems = []
            #if DEBUG
            FilterBench.importBegin()
            #endif
            importProgress = 0
            importTask = Task { await load(item) }
        }
        .task(id: "\(opened)|\(looks.count)|\(selected)|\(strength)|\(usesFaces)|\(convertsLog)|\(recipeRevision)") {
            await renderSelected()
            await measureSelected()
        }
        .task(id: comparing) { await showComparison() }
        .sheet(item: $shared, onDismiss: finishSharing) { files in
            ShareSheet(urls: files.urls).presentationDetents([.medium, .large])
        }
        .sheet(item: $tuning, onDismiss: refreshTunedThumbnail) { look in
            LookTuning(look: look, scopes: scopes, ink: Style.ink, tint: Style.rose,
                       onChange: { recipeRevision += 1 }, onRemove: { remove(look) })
                .presentationDetents([.height(424)])
                .presentationBackgroundInteraction(.enabled(upThrough: .height(424)))
                .presentationDragIndicator(.visible)
        }
        .fileImporter(isPresented: $importingCube, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .data]) { result in
            if case .success(let url) = result { Task { await importCube(url) } }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    // MARK: Start

    private var start: some View {
        VStack(spacing: 0) {
            Spacer()
            BokkiMark(size: 148)
            Text("BOKKI Filter")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Style.ink)
                .padding(.top, 26)
            Text("Every city has its own light.")
                .font(.system(size: 17, weight: .regular, design: .rounded))
                .foregroundStyle(Style.faded)
                .padding(.top, 8)
            Spacer()
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 50, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current, photoLibrary: .shared()) {
                Text("Choose a photo or video")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Style.ink)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(.white, in: Capsule())
                    .shadow(color: Style.ink.opacity(0.1), radius: 14, y: 6)
            }
            .accessibilityIdentifier("bokki.filter.choose")
            .padding(.horizontal, 28)
            .padding(.bottom, 20)
        }
    }

    /// From the moment something is picked until it is on screen. A movie may first have to come down from iCloud.
    private func opening(_ progress: Double) -> some View {
        HStack(spacing: 10) {
            ProgressView().tint(Style.ink)
            Text("Opening")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Style.ink)
            if progress > 0 {
                Text(verbatim: "\(Int(progress * 100))%").font(Style.mono(13)).foregroundStyle(Style.faded)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 44)
        .background(.white, in: Capsule())
        .shadow(color: Style.ink.opacity(0.1), radius: 14, y: 6)
        .allowsHitTesting(false)
    }

    // MARK: Editor

    private var editor: some View {
        VStack(spacing: 0) {
            toolbar.padding(.horizontal, 20).padding(.top, 6)
            picture.padding(.vertical, 10)
            LookScopesView(scopes: scopes, ink: Style.ink).padding(.horizontal, 20).padding(.bottom, 10)
            sign.padding(.horizontal, 20).padding(.bottom, 2)
            strengthControl.padding(.horizontal, 20)
            groups.padding(.bottom, 6)
            stations.padding(.bottom, 6)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 22) {
            HStack(spacing: 8) {
                BokkiMark(size: 24)
                Text("BOKKI Filter")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(Style.ink)
            }
            Spacer()
            // Only once a camera's log footage has been measured and the conversion ships with the app.
            if video != nil, DLogConversion.action6 != nil {
                Button {
                    convertsLog.toggle()
                } label: {
                    Text("LOG")
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(convertsLog ? Style.ink : Style.faded)
                        .frame(width: 36, height: 36)
                        .background { if convertsLog { Circle().fill(Style.yellow) } }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Convert D-Log footage")
                .accessibilityValue(convertsLog ? "On" : "Off")
            }
            PhotosPicker(selection: $pickerItems, maxSelectionCount: 50, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current, photoLibrary: .shared()) {
                Image(systemName: "photo")
                    .font(.system(size: 19))
                    .foregroundStyle(Style.ink)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Choose another photo or video")
            Button {
                if exportProgress != nil { exportTask?.cancel() } else { exportTask = Task { await share() } }
            } label: {
                Group {
                    if let exportProgress {
                        VStack(spacing: 0) {
                            Text(verbatim: "\(Int(exportProgress * 100))%").font(Style.mono(12))
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        }
                    } else if exporting {
                        ProgressView().tint(Style.ink)
                    } else {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 19))
                    }
                }
                .foregroundStyle(Style.ink)
                .frame(width: 44, height: 44)
            }
            .disabled(exporting && exportProgress == nil)
            .accessibilityLabel(exportProgress == nil ? "Share" : "Cancel saving the video")
            .accessibilityIdentifier("bokki.filter.share")
        }
    }

    private var picture: some View {
        let shown = comparing ? original : (graded ?? original)
        return ZStack {
            if let player {
                VideoSurface(player: player, firstFrame: firstFrame).allowsHitTesting(false)
                    .accessibilityIdentifier("bokki.filter.picture")
            } else if let shown {
                Image(uiImage: shown)
                    .resizable()
                    .scaledToFit()
                    .accessibilityIdentifier("bokki.filter.picture")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // Hold to see the photo as it came; swipe to go to the next city.
        // A touch alone changes nothing: the press is reported at once, the comparison waits for a real hold.
        .onLongPressGesture(minimumDuration: 0.12, perform: {}, onPressingChanged: { pressing in
            holding?.cancel()
            guard pressing else { comparing = false; return }
            holding = Task {
                try? await Task.sleep(for: .milliseconds(120))
                if !Task.isCancelled { comparing = true }
            }
        })
        .simultaneousGesture(DragGesture(minimumDistance: 30).onEnded { value in
            guard abs(value.translation.width) > abs(value.translation.height) else { return }
            step(value.translation.width < 0 ? 1 : -1)
        })
    }

    /// The station sign: where you are, and the picture's facts.
    private var sign: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(comparing ? "As it came" : (selectedLook?.name ?? ""))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if !comparing, let flag = selectedLook.flatMap({ CameraLUTPresets.flag(forIdentifier: $0.id) }) {
                Text(flag).font(.system(size: 20))
            }
            if !comparing, let selectedLook { signIcons(selectedLook) }
            if !comparing, let selectedLook, CameraLUTRecipe.isUserEditable(selectedLook.id) {
                Button { tuning = selectedLook } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.vertical, -8)
                .accessibilityLabel("Tune \(selectedLook.name)")
                .accessibilityIdentifier("bokki.filter.tune")
            }
            Spacer(minLength: 0)
            Text(verbatim: batchItems.isEmpty ? facts : "\(batchItems.count) items")
                .font(Style.mono(12))
                .foregroundStyle(Style.faded)
                .lineLimit(1)
        }
    }

    /// Strength from 1 to 10; the untouched picture has none.
    private var strengthControl: some View {
        HStack(spacing: 10) {
            Slider(value: $strength, in: 1...10, step: 1)
                .tint(Style.rose)
                .accessibilityLabel("Filter strength")
            Text(verbatim: "\(Int(strength))")
                .font(Style.mono(14))
                .foregroundStyle(Style.ink)
                .frame(width: 24, alignment: .trailing)
        }
        .frame(height: 32)
        .opacity(selectedLook?.cube == nil ? 0 : 1)
        .disabled(selectedLook?.cube == nil)
        .sensoryFeedback(.selection, trigger: strength)
    }

    /// By the name, the face marks turn the look's face work on and off once a face has been found.
    @ViewBuilder private func signIcons(_ look: FilterLook) -> some View {
        if photo?.faces.isEmpty == false, CameraLUTFaceGuard.strength(forIdentifier: look.id) != nil
            || CameraLUTFaceGuard.softGlow(forIdentifier: look.id) != nil {
            Button {
                usesFaces.toggle()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: usesFaces ? "face.smiling" : "face.dashed")
                    if CameraLUTFaceGuard.softGlow(forIdentifier: look.id) != nil, usesFaces { Image(systemName: "sparkles") }
                }
                .font(.system(size: 17))
                .foregroundStyle(usesFaces ? Style.rose : Style.faded)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .padding(.vertical, -8)
            .accessibilityLabel("Face retouching")
            .accessibilityValue(usesFaces ? "On" : "Off")
            .accessibilityIdentifier("bokki.filter.faces")
        } else {
            lookIcons(look, size: 15)
        }
    }

    /// Marks the looks that recognize faces and the ones that add a soft glow to them.
    @ViewBuilder private func lookIcons(_ look: FilterLook, size: CGFloat) -> some View {
        if CameraLUTFaceGuard.strength(forIdentifier: look.id) != nil {
            Image(systemName: "face.smiling")
                .font(.system(size: size))
                .foregroundStyle(Style.rose)
                .accessibilityLabel("Recognizes faces")
        }
        if CameraLUTFaceGuard.softGlow(forIdentifier: look.id) != nil {
            Image(systemName: "sparkles")
                .font(.system(size: size))
                .foregroundStyle(Style.rose)
                .accessibilityLabel("Soft glow on faces")
        }
    }

    private var groups: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                word("All", isOn: group == nil) { group = nil }
                ForEach(CameraLUTPresets.groupNames + [UserLooks.groupName], id: \.self) { name in
                    word(name, isOn: group == name) { group = name }
                }
            }
            .padding(.horizontal, 20)
        }
    }

    private func word(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14, weight: isOn ? .bold : .medium))
                .foregroundStyle(isOn ? Style.ink : Style.faded)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background { if isOn { Capsule().fill(Style.yellow) } }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private var stations: some View {
        let list = visibleLooks
        return ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(list) { look in
                        Button { selected = look.id } label: {
                            station(look, first: look.id == list.first?.id, last: look.id == list.last?.id)
                        }
                        .id(look.id)
                        .accessibilityLabel(look.name)
                        .accessibilityIdentifier("bokki.filter.look.\(look.id)")
                    }
                    if group == nil || group == UserLooks.groupName, !list.isEmpty { importStation }
                }
                .padding(.horizontal, 12)
            }
            .frame(height: 102)
            .overlay { if list.isEmpty { ProgressView().tint(Style.ink) } }
            .onChange(of: selected) { _, id in
                withAnimation(.easeOut(duration: 0.2)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    /// Last on the line: bring in a `.cube` file.
    private var importStation: some View {
        Button { importingCube = true } label: {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Style.sky.opacity(0.18))
                    Circle().stroke(Style.track, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    Image(systemName: "plus").font(.system(size: 20, weight: .medium)).foregroundStyle(Style.ink)
                }
                .frame(width: 62, height: 62)
                .frame(height: 78)
                Text("Import").font(.system(size: 12)).foregroundStyle(Style.faded)
            }
            .frame(width: 82)
        }
        .accessibilityLabel("Import a cube file")
        .accessibilityIdentifier("bokki.filter.import")
    }

    private func station(_ look: FilterLook, first: Bool, last: Bool) -> some View {
        let isOn = look.id == selected
        return VStack(spacing: 6) {
            ZStack {
                // The line stops at the first and last stations.
                HStack(spacing: 0) {
                    Rectangle().fill(first ? .clear : Style.track)
                    Rectangle().fill(last ? .clear : Style.track)
                }
                .frame(height: 4)
                ZStack {
                    Style.sky.opacity(0.18)
                    if let image = thumbnails[look.id] {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .frame(width: 62, height: 62)
                .clipShape(Circle())
                .overlay { Circle().stroke(isOn ? Style.rose : .white, lineWidth: isOn ? 4 : 3) }
                .scaleEffect(isOn ? 1.14 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: isOn)
            }
            .frame(height: 78)
            HStack(spacing: 2) {
                Text(look.name)
                    .font(.system(size: 12, weight: isOn ? .bold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(isOn ? Style.ink : Style.faded)
                lookIcons(look, size: 9)
            }
        }
        .frame(width: 82)
    }

    // MARK: Work

    private func step(_ by: Int) {
        let list = visibleLooks
        guard let index = list.firstIndex(where: { $0.id == selected }) ?? (list.isEmpty ? nil : 0) else { return }
        selected = list[min(max(index + by, 0), list.count - 1)].id
    }

    private func open(_ data: Data) async {
        guard let loaded = await engine.load(data) else {
            message = "This photo could not be read."
            return
        }
        closeVideo()
        selected = plainLook.id
        facts = "\(loaded.isHEIF ? "HEIC" : "JPG") \(Int(loaded.source.extent.width))×\(Int(loaded.source.extent.height))"
        await show(loaded)
    }

    private func load(_ item: PhotosPickerItem) async {
        defer { if !Task.isCancelled { importProgress = nil } }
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

    private func loadVideoFile(_ item: PhotosPickerItem) async -> VideoFile? {
        let loading = VideoLoading()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let progress = item.loadTransferable(type: VideoFile.self) { result in
                    continuation.resume(returning: try? result.get())
                }
                loading.watch(progress) { value in
                    Task { @MainActor in if importProgress != nil { importProgress = value } }
                }
            }
        } onCancel: {
            loading.cancel()
        }
    }

    private static var pickedFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("picked", isDirectory: true) }

    /// Picked movies from an earlier run; `closeVideo` removes them during one.
    private static func removeLeftoverVideos() {
        try? FileManager.default.removeItem(at: pickedFolder)
        let folder = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix("source-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Plays first; the still that the thumbnails and graphs read comes after, behind the moving picture.
    private func open(video url: URL) async {
        closeVideo()
        video = url
        // Asked for before the player starts: left until it is playing, the request did not come back on the phone.
        let still = Task { try? await VideoFilter.poster(url) }
        let player = AVPlayer(playerItem: AVPlayerItem(url: url))
        player.isMuted = true
        player.actionAtItemEnd = .none
        firstFrame = await Self.firstFrameTime(url)
        await player.seek(to: firstFrame, toleranceBefore: .zero, toleranceAfter: .zero)
        guard video == url else { return }
        self.player = player
        photo = nil
        graded = nil
        original = nil
        scopes = nil
        thumbnails = [:]
        selected = plainLook.id
        convertsLog = false
        await apply(lookID: plainLook.id)
        player.play()
        #if DEBUG
        Task {
            while player.timeControlStatus != .playing { try? await Task.sleep(for: .milliseconds(10)) }
            FilterBench.importMark("playing")
        }
        #endif
        guard let info = try? await VideoFilter.info(url), video == url else { return }
        #if DEBUG
        FilterBench.importMark("info")
        #endif
        facts = "MOV \(Int(info.size.width))×\(Int(info.size.height))"
        importProgress = nil
        guard let poster = await still.value, let loaded = await engine.load(poster), video == url else {
            if video == url {
                closeVideo()
                message = "This video could not be read."
            }
            return
        }
        #if DEBUG
        FilterBench.importMark("engine_load")
        #endif
        await show(loaded)
        #if DEBUG
        FilterBench.importMark("thumbnails")
        #endif
    }

    /// Where the picture starts. A movie's video can begin after 0:00, and before that a composition draws black.
    private static func firstFrameTime(_ url: URL) async -> CMTime {
        guard let track = try? await AVURLAsset(url: url).loadTracks(withMediaType: .video).first,
              let segments = try? await track.load(.segments),
              let first = segments.first(where: { !$0.isEmpty }) else { return .zero }
        return first.timeMapping.target.start
    }

    private func closeVideo() {
        player?.pause()
        player = nil
        compositions = [:]
        shownComposition = nil
        if let video { try? FileManager.default.removeItem(at: video) }
        video = nil
    }

    /// Swaps the look on the playing movie; each look's composition is built once.
    private func apply(lookID: String) async {
        guard let video, let look = lookID == plainLook.id ? plainLook : looks.first(where: { $0.id == lookID }) else { return }
        let key = compositionKey(lookID)
        if compositions[key] == nil {
            compositions[key] = try? await VideoFilter.previewComposition(video, look: look, intensity: strength / 10, usesFaces: usesFaces,
                                                                         conversion: logConversion)
        }
        guard self.video == video, !Task.isCancelled, shownComposition != key else { return }
        shownComposition = key
        // Each one holds a cube: keep only the chosen look and the untouched picture it is compared with.
        compositions = compositions.filter { $0.key == compositionKey(selected) || $0.key == plainLook.id }
        player?.currentItem?.videoComposition = compositions[key]
    }

    private var logConversion: DLogConversion? { convertsLog ? DLogConversion.action6 : nil }

    private func compositionKey(_ lookID: String) -> String {
        lookID == plainLook.id && !convertsLog ? lookID : "\(lookID)|\(strength)|\(usesFaces)|\(convertsLog)"
    }

    private func showComparison() async {
        guard video != nil else { return }
        await apply(lookID: comparing ? plainLook.id : selected)
    }

    private func show(_ loaded: FilterEngine.Photo) async {
        photo = loaded
        opened += 1
        thumbnails = [:]
        usesFaces = true
        graded = nil
        original = await engine.preview(loaded, look: plainLook)
        await makeThumbnails(loaded)
    }

    private func makeThumbnails(_ loaded: FilterEngine.Photo) async {
        for look in looks where thumbnails[look.id] == nil {
            let image = await engine.thumbnail(loaded, look: look)
            guard photo?.source === loaded.source else { return }
            thumbnails[look.id] = image
        }
    }

    private func renderSelected() async {
        guard let look = selectedLook else { return }
        if video != nil {
            // Swapping restarts the movie's pipeline, so a dragged slider swaps only where it comes to rest.
            try? await Task.sleep(for: .milliseconds(80))
            await apply(lookID: look.id)
            return
        }
        guard let photo else { return }
        guard look.cube != nil else { graded = nil; return }
        let image = await engine.preview(photo, look: look, intensity: strength / 10, usesFaces: usesFaces)
        if !Task.isCancelled { graded = image }
    }

    private func measureSelected() async {
        guard let photo, let look = selectedLook, !Task.isCancelled else { return }
        let measured = await engine.scopes(photo, look: look, intensity: strength / 10, usesFaces: usesFaces)
        if !Task.isCancelled { scopes = measured }
        #if DEBUG
        measured.dumpIfAsked(look: look.id, strength: strength, usesFaces: usesFaces, cancelled: Task.isCancelled)
        #endif
    }

    private func share() async {
        guard let photo, let look = selectedLook else { return }
        exporting = true
        defer { exporting = false }
        do {
            if !batchItems.isEmpty {
                try await saveBatch(look: look)
                return
            }
            if let video {
                // The look on a movie takes real time; the phone stays awake for it.
                UIApplication.shared.isIdleTimerDisabled = true
                defer {
                    UIApplication.shared.isIdleTimerDisabled = false
                    exportProgress = nil
                }
                if look.cube == nil, !convertsLog {
                    shared = SharedFiles(urls: [video])
                } else {
                    exportProgress = 0
                    let saved = try await VideoFilter.export(video, look: look, intensity: strength / 10, usesFaces: usesFaces, conversion: logConversion) { value in
                        Task { @MainActor in if exportProgress != nil { exportProgress = value } }
                    }
                    shared = SharedFiles(urls: [saved])
                }
                return
            }
            shared = SharedFiles(urls: [try await engine.export(photo, look: look, intensity: strength / 10, usesFaces: usesFaces)])
        } catch is CancellationError {
            // The person asked for this; nothing to report.
        } catch {
            message = error.localizedDescription
        }
    }

    /// Everything picked, into one share sheet: Save to Photos works from there for the whole set, with no permission to ask
    /// for and the same step as a single picture.
    private func saveBatch(look: FilterLook) async throws {
        UIApplication.shared.isIdleTimerDisabled = true
        exportProgress = 0
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            exportProgress = nil
        }
        // Numbered in a folder of their own, because each saved file is named after its source.
        let folder = Self.pickedFolder
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var sources: [URL] = []
        var unread = 0
        for (index, item) in batchItems.enumerated() {
            try Task.checkCancellation()
            if let file = await loadBatchFile(item, as: String(format: "%03d", index + 1), in: folder) { sources.append(file) } else { unread += 1 }
            exportProgress = 0.15 * Double(index + 1) / Double(batchItems.count)
        }
        try Task.checkCancellation()
        let result = try await BatchExport.run(sources, look: look, intensity: strength / 10, usesFaces: usesFaces, engine: engine) { value in
            Task { @MainActor in if exportProgress != nil { exportProgress = 0.15 + 0.85 * value } }
        }
        finishBatch(saved: result.saved, failed: result.failed + unread)
    }

    private func finishBatch(saved: [URL], failed: Int) {
        let note = failed > 0 ? "\(failed) of \(saved.count + failed) items could not be saved." : nil
        if saved.isEmpty {
            message = note
        } else {
            let files = SharedFiles(urls: saved, temporary: true, note: note)
            lastShared = files
            shared = files
        }
    }

    private func loadBatchFile(_ item: PhotosPickerItem, as name: String, in folder: URL) async -> URL? {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let copy = await loadVideoFile(item)?.url else { return nil }
            let file = folder.appendingPathComponent(name).appendingPathExtension(copy.pathExtension)
            return (try? FileManager.default.moveItem(at: copy, to: file)) == nil ? nil : file
        }
        guard let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        let suffix = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        let file = folder.appendingPathComponent(name).appendingPathExtension(suffix)
        return (try? data.write(to: file)) == nil ? nil : file
    }

    private func finishSharing() {
        guard let files = lastShared else { return }
        lastShared = nil
        if files.temporary { files.urls.forEach { try? FileManager.default.removeItem(at: $0) } }
        message = files.note
    }

    private func importCube(_ url: URL) async {
        do {
            let look = try await Task.detached(priority: .userInitiated) { try UserLooks.importCube(from: url) }.value
            looks.append(look)
            selected = look.id
            if let photo { await makeThumbnails(photo) }
        } catch {
            message = error.localizedDescription
        }
    }

    private func remove(_ look: FilterLook) {
        UserLooks.remove(look.id)
        looks.removeAll { $0.id == look.id }
        thumbnails[look.id] = nil
        if selected == look.id { selected = plainLook.id }
    }

    private func refreshTunedThumbnail() {
        guard let photo, let look = selectedLook else { return }
        Task { thumbnails[look.id] = await engine.thumbnail(photo, look: look) }
    }

    /// Debug builds open `Documents/demo.jpg` when launched with `-BokkiDemoPhoto`, so a device can be checked by command.
    /// `-BokkiDemoLook id`, `-BokkiDemoStrength n` and `-BokkiDemoFacesOff` set what a touch would; `-BokkiDemoEarly` opens
    /// the picture before the looks are ready.
    private func openDebugPhoto() async {
        #if DEBUG
        func applyArguments() async {
            let arguments = ProcessInfo.processInfo.arguments
            func value(_ name: String) -> String? {
                arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            }
            let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            if arguments.contains("-BokkiDemoForgetYours") {
                for look in looks where look.id != CameraLUTRecipe.customIdentifier && CameraLUTRecipe.isUserEditable(look.id) { remove(look) }
                UserLooks.saveRecipe(nil, forIdentifier: CameraLUTRecipe.customIdentifier)
            }
            // Each file brought in as a pick would be; the last one that reads ends up selected.
            for name in value("-BokkiDemoImport")?.split(separator: ",") ?? [] {
                let start = Date()
                await importCube(documents.appendingPathComponent(String(name)))
                let line = "\(name): \(Int(Date().timeIntervalSince(start) * 1000)) ms: \(message ?? "ok")\n"
                let log = documents.appendingPathComponent("import-log.txt")
                try? ((try? String(contentsOf: log, encoding: .utf8)) ?? "").appending(line).write(to: log, atomically: true, encoding: .utf8)
                message = nil
            }
            if arguments.contains("-BokkiDemoCustom") { selected = CameraLUTRecipe.customIdentifier }
            if let tune = value("-BokkiDemoTune") {
                var recipe = CameraLUTRecipe.recipe(forIdentifier: selected) ?? CameraLUTRecipe()
                let numbers = tune.split(separator: ",").compactMap { Double($0) }
                if numbers.count == 6 {
                    (recipe.baseChroma, recipe.contrast, recipe.warmth, recipe.tint, recipe.shadows, recipe.highlights)
                        = (numbers[0], numbers[1], numbers[2], numbers[3], numbers[4], numbers[5])
                    UserLooks.saveRecipe(recipe, forIdentifier: selected)
                    recipeRevision += 1
                }
            }
            if arguments.contains("-BokkiDemoShowTuning") { tuning = selectedLook }
            if arguments.contains("-BokkiDemoGroupYours") { group = UserLooks.groupName }
            if arguments.contains("-BokkiDemoSave") { exportTask = Task { await share() } }
            if let list = value("-BokkiDemoBatch"), let look = selectedLook {
                // Copies of files in Documents, standing in for picked items; the result goes to a log.
                var sources: [URL] = []
                for name in list.split(separator: ",") {
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString)-\(name)")
                    if (try? FileManager.default.copyItem(at: documents.appendingPathComponent(String(name)), to: copy)) != nil { sources.append(copy) }
                }
                let start = Date()
                let result = try? await BatchExport.run(sources, look: look, intensity: strength / 10, usesFaces: usesFaces, engine: engine) { _ in }
                let text = "seconds \(Date().timeIntervalSince(start)), saved \(result?.saved.map(\.lastPathComponent) ?? []), failed \(result?.failed ?? -1), \(result?.failures ?? [])\n"
                try? text.write(to: documents.appendingPathComponent("batch-log.txt"), atomically: true, encoding: .utf8)
                for file in result?.saved ?? [] { try? FileManager.default.copyItem(at: file, to: documents.appendingPathComponent("batchout-\(file.lastPathComponent)")) }
                if let result { finishBatch(saved: result.saved, failed: result.failed) }
            }
            if let index = arguments.firstIndex(of: "-BokkiDemoStrength"), arguments.indices.contains(index + 1),
               let value = Double(arguments[index + 1]) { strength = value }
            if arguments.contains("-BokkiDemoFacesOff") { usesFaces = false }
        }
        if ProcessInfo.processInfo.arguments.contains("-BokkiDemoVideo"),
           let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("demo-video.mov")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: documents.appendingPathComponent("bench-4k.mov"), to: copy)
            await open(video: copy)
            if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-BokkiDemoLook"),
               ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
                selected = ProcessInfo.processInfo.arguments[index + 1]
            }
            await applyArguments()
            await FilterBench.notePreviewSpeed(seconds: 8)
            return
        }
        guard ProcessInfo.processInfo.arguments.contains("-BokkiDemoPhoto"),
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
              let data = try? Data(contentsOf: documents.appendingPathComponent("demo.jpg")) else { return }
        await open(data)
        if let index = ProcessInfo.processInfo.arguments.firstIndex(of: "-BokkiDemoLook"),
           ProcessInfo.processInfo.arguments.indices.contains(index + 1) {
            selected = ProcessInfo.processInfo.arguments[index + 1]
        }
        await applyArguments()
        #endif
    }
}

/// A library load under way, so that picking something else can stop it.
private final class VideoLoading: @unchecked Sendable {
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

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}

/// A playing movie, fitted inside its space. The looped end of the file jumps back to the first frame.
private struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer
    let firstFrame: CMTime

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
        var loop: NSObjectProtocol?
        var firstFrame = CMTime.zero
        deinit { if let loop { NotificationCenter.default.removeObserver(loop) } }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.playerLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {
        view.firstFrame = firstFrame
        guard view.playerLayer.player !== player else { return }
        view.playerLayer.player = player
        if let loop = view.loop { NotificationCenter.default.removeObserver(loop) }
        view.loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                           object: player.currentItem, queue: .main) { [weak player, weak view] _ in
            player?.seek(to: view?.firstFrame ?? .zero, toleranceBefore: .zero, toleranceAfter: .zero)
            player?.play()
        }
    }
}

private struct SharedFiles: Identifiable {
    let id = UUID()
    let urls: [URL]
    var temporary = false
    var note: String?
}

private struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
