import AVFoundation
import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

/// The tabs of a movie's panel (대표 2026-12-01, Meitu free features, benchmarked against iMovie, CapCut, VN and Meitu): the kept
/// part, the enhancement, the blur (in `LightPanel`) and joining the batch's movies.
enum MovieTab: String, CaseIterable {
    case trim = "Trim", enhance = "Enhance", blur = "Blur", join = "Join"
}

/// Trim, Enhance and Join of the movie panel; Blur is drawn by `LightPanel` itself.
struct MovieTools: View {
    @Bindable var model: EditorModel
    let tab: MovieTab
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        switch tab {
        case .trim: TrimEditor(model: model)
        case .enhance: enhance
        case .join: JoinEditor(model: model)
        case .blur: EmptyView()
        }
    }

    // MARK: Enhance

    private var enhance: some View {
        VStack(alignment: .leading, spacing: 6) {
            enhanceRow("Low light", \.lowLight, id: "lowlight", note: "Brings up dark scenes.")
            enhanceRow("Reduce noise", \.denoise, id: "denoise", note: "Smooths grain from dim light.")
            enhanceRow("Colour boost", \.colour, id: "colour", note: "Makes dull colours livelier, gently on skin.")
            Text("Enhance makes saving a movie slower.")
                .font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
                .accessibilityIdentifier("bokki.filter.movie.enhance.slower")
        }
    }

    private func enhanceRow(_ title: String, _ path: WritableKeyPath<MovieEnhance, Double?>, id: String, note: String) -> some View {
        let value = model.movieEnhance[keyPath: path]
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(PanelType.font(16, weight: .semibold, typeSize)).foregroundStyle(Style.ink)
                    Text(note).font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
                }
                Spacer()
                Toggle(title, isOn: Binding(get: { value != nil }, set: { on in
                    model.movieEnhance[keyPath: path] = on ? MovieEnhance.start : nil
                }))
                .labelsHidden()
                .tint(Style.rose)
                .accessibilityLabel(title)
                .accessibilityIdentifier("bokki.filter.movie.enhance.\(id)")
            }
            .frame(minHeight: 44)
            if let value {
                HStack(spacing: 8) {
                    Text("Strength").font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
                        .frame(width: PanelType.column(104, typeSize), alignment: .leading)
                    Slider(value: Binding(get: { value }, set: { model.movieEnhance[keyPath: path] = $0 }), in: 0...1,
                           onEditingChanged: { model.dragging = $0 })
                        .tint(Style.rose)
                        .accessibilityLabel("\(title) strength")
                        .accessibilityIdentifier("bokki.filter.movie.enhance.\(id).strength")
                    Text(String(format: "%.0f%%", value * 100))
                        .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
                        .frame(width: PanelType.column(42, typeSize), alignment: .trailing)
                }
                .frame(minHeight: 28)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 2)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .hairline(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: Trim

/// A strip of the movie's frames with a handle at each end of the kept part (iMovie, CapCut): dragging one shows its frame on
/// the picture, letting go plays the kept part, and the line under it says how much is kept.
struct TrimEditor: View {
    @Bindable var model: EditorModel
    @State private var frames: [UIImage] = []
    @State private var held: MovieTrim.Handle?
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let stripHeight: CGFloat = 56
    private static let frameCount = 8

    private var duration: Double { model.movieDesk.duration }

    var body: some View {
        let trim = model.movieTrim
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { geo in strip(trim, width: geo.size.width) }
                .frame(height: Self.stripHeight)
                .padding(.horizontal, 22)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("bokki.filter.movie.trim.strip")
            HStack {
                Text(MovieTrim.timeText(trim?.start ?? 0)).accessibilityIdentifier("bokki.filter.movie.trim.startTime")
                Spacer()
                Text(MovieTrim.keepsText(trim, duration: duration))
                    .foregroundStyle(Style.ink)
                    .accessibilityIdentifier("bokki.filter.movie.trim.length")
                Spacer()
                Text(MovieTrim.timeText(trim?.end ?? duration)).accessibilityIdentifier("bokki.filter.movie.trim.endTime")
            }
            .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
            .padding(.horizontal, 6)
            Text(trim == nil ? "Drag the handles to keep only part of the video." : "Only the part between the handles is saved.")
                .font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
                .accessibilityIdentifier("bokki.filter.movie.trim.note")
        }
        .padding(.top, 6)
        .task(id: model.video) { await loadFrames() }
    }

    private func strip(_ trim: MovieTrim?, width: CGFloat) -> some View {
        let start = MovieTrim.fraction(of: trim?.start ?? 0, duration: duration) * width
        let end = MovieTrim.fraction(of: trim?.end ?? duration, duration: duration) * width
        return ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                ForEach(frames.indices, id: \.self) { index in
                    Image(uiImage: frames[index]).resizable().scaledToFill()
                        .frame(width: width / CGFloat(max(1, frames.count)), height: Self.stripHeight).clipped()
                }
            }
            .frame(width: width, height: Self.stripHeight, alignment: .leading)
            .background(Color.black.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
            // What is not kept is dimmed.
            Color.black.opacity(0.55).frame(width: max(0, start), height: Self.stripHeight).accessibilityHidden(true)
            Color.black.opacity(0.55).frame(width: max(0, width - end), height: Self.stripHeight)
                .offset(x: end).accessibilityHidden(true)
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(Style.rose, lineWidth: 3)
                .frame(width: max(0, end - start), height: Self.stripHeight)
                .offset(x: start)
                .accessibilityHidden(true)
            handle(.start, at: start, width: width, trim: trim)
            handle(.end, at: end, width: width, trim: trim)
        }
        // The handles are dragged in the strip's own space (its left edge is 0).
        .coordinateSpace(name: "trimStrip")
    }

    /// A handle: 16 pt to see, 44 pt to touch; VoiceOver moves it half a second at a time.
    private func handle(_ which: MovieTrim.Handle, at x: CGFloat, width: CGFloat, trim: MovieTrim?) -> some View {
        let name = which == .start ? "Start" : "End"
        let time = which == .start ? (trim?.start ?? 0) : (trim?.end ?? duration)
        return ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Style.rose)
                .frame(width: 16, height: Self.stripHeight + 8)
            Image(systemName: which == .start ? "chevron.compact.left" : "chevron.compact.right")
                .font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
        }
        .frame(width: 44, height: Self.stripHeight + 8)
        .contentShape(Rectangle())
        .offset(x: x - 22, y: -4)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("trimStrip"))
            .onChanged { value in
                guard duration > 0, width > 0 else { return }
                if !model.trimmingNow { model.trimmingNow = true }
                held = which
                let seconds = MovieTrim.time(at: Double(value.location.x / width), duration: duration)
                model.movieTrim = MovieTrim.moving(which, to: seconds, from: model.movieTrim, duration: duration)
                let shown = model.movieTrim
                model.showTrimFrame(at: which == .start ? (shown?.start ?? 0) : max(0, (shown?.end ?? duration) - 0.04))
            }
            .onEnded { _ in
                held = nil
                model.trimmingNow = false
                model.playTrimmed()
            })
        .accessibilityElement()
        .accessibilityLabel("\(name) of the kept part")
        .accessibilityValue(MovieTrim.timeText(time))
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.5 : -0.5
            model.movieTrim = MovieTrim.moving(which, to: time + step, from: model.movieTrim, duration: duration)
        }
        .accessibilityIdentifier("bokki.filter.movie.trim.\(which == .start ? "start" : "end")")
    }

    private func loadFrames() async {
        guard let url = model.video else { frames = []; return }
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        let length = (try? await asset.load(.duration).seconds) ?? 0
        guard length.isFinite, length > 0 else { return }
        var made: [UIImage] = []
        for index in 0..<Self.frameCount {
            let at = CMTime(seconds: length * (Double(index) + 0.5) / Double(Self.frameCount), preferredTimescale: 600)
            if let image = try? await generator.image(at: at).image { made.append(UIImage(cgImage: image)) }
            if Task.isCancelled { return }
        }
        frames = made
    }
}

// MARK: Join

/// The batch's movies made into one: a crossfade of fixed lengths (iMovie), music from the person's own files or Music library,
/// looped to the length and faded out at the end, and two volumes.
struct JoinEditor: View {
    @Bindable var model: EditorModel
    @State private var picksFile = false
    @State private var picksSong = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private static func transitionTitle(_ seconds: Double) -> String {
        seconds == 0 ? "None" : (seconds == seconds.rounded() ? String(format: "%.0f s", seconds) : String(format: "%.1f s", seconds))
    }

    var body: some View {
        let count = model.joinableMovies
        VStack(alignment: .leading, spacing: 8) {
            Text(count > 1 ? "Joins the \(count) videos in the order they were picked, each with its look, effects and trim."
                           : "Open two or more videos together to join them.")
                .font(PanelType.font(13, typeSize)).foregroundStyle(count > 1 ? Style.ink : Style.faded)
                .accessibilityIdentifier("bokki.filter.movie.join.summary")
            HStack {
                Text("Crossfade").font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
                Picker("Crossfade", selection: $model.movieDesk.join.transition) {
                    ForEach(MovieJoin.transitions, id: \.self) { Text(Self.transitionTitle($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bokki.filter.movie.join.transition")
            }
            .frame(minHeight: 44)
            music
            volume("Video sound", value: $model.movieDesk.join.videoVolume, id: "videoVolume")
            Button {
                Task { await model.joinMovies() }
            } label: {
                Text("Join and Save").font(PanelType.font(16, weight: .semibold, typeSize)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(count > 1 ? Style.rose : Style.faded.opacity(0.5), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(count < 2 || model.exporting)
            .accessibilityIdentifier("bokki.filter.movie.join.save")
            Text("Saved to Photos at the first video's size. Music only from your own files.")
                .font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
        }
        .padding(.top, 4)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result { model.chooseMusic(file: url) }
        }
        .sheet(isPresented: $picksSong) {
            MusicLibraryPicker { item in
                picksSong = false
                guard let item else { return }
                model.chooseMusic(libraryURL: item.assetURL, title: item.title)
            }
            .ignoresSafeArea()
        }
    }

    @ViewBuilder
    private var music: some View {
        if let title = model.movieDesk.musicTitle {
            HStack(spacing: 8) {
                Image(systemName: "music.note").foregroundStyle(Style.rose).accessibilityHidden(true)
                Text(title).font(PanelType.font(13, weight: .semibold, typeSize)).foregroundStyle(Style.ink).lineLimit(1)
                    .accessibilityIdentifier("bokki.filter.movie.join.musicTitle")
                Spacer()
                Button("Remove") { model.removeMusic() }
                    .font(PanelType.font(13, weight: .semibold, typeSize)).foregroundStyle(Style.rose)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("bokki.filter.movie.join.music.remove")
            }
            volume("Music", value: $model.movieDesk.join.musicVolume, id: "musicVolume")
            Text("The music repeats to fit and fades out at the end.")
                .font(PanelType.font(12, typeSize)).foregroundStyle(Style.faded)
        } else {
            Menu {
                Button { picksFile = true } label: { Label("From Files", systemImage: "folder") }
                    .accessibilityIdentifier("bokki.filter.movie.join.music.files")
                Button { picksSong = true } label: { Label("From Music Library", systemImage: "music.note.list") }
                    .accessibilityIdentifier("bokki.filter.movie.join.music.library")
            } label: {
                Label("Add Music", systemImage: "music.note").font(PanelType.font(13, weight: .semibold, typeSize))
                    .foregroundStyle(Style.rose).frame(minHeight: 44)
            }
            .accessibilityIdentifier("bokki.filter.movie.join.music")
        }
    }

    private func volume(_ title: String, value: Binding<Double>, id: String) -> some View {
        HStack(spacing: 8) {
            Text(title).font(PanelType.font(13, typeSize)).foregroundStyle(Style.faded)
                .frame(width: PanelType.column(104, typeSize), alignment: .leading)
            Slider(value: value, in: 0...1).tint(Style.rose)
                .accessibilityLabel("\(title) volume")
                .accessibilityIdentifier("bokki.filter.movie.join.\(id)")
            Text(String(format: "%.0f%%", value.wrappedValue * 100))
                .font(PanelType.mono(12, typeSize)).foregroundStyle(Style.faded)
                .frame(width: PanelType.column(42, typeSize), alignment: .trailing)
        }
        .frame(minHeight: 32)
    }
}

/// The Music library's own picker, one song; songs in the cloud are not offered (they have no file on the phone).
struct MusicLibraryPicker: UIViewControllerRepresentable {
    let picked: (MPMediaItem?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    func makeUIViewController(context: Context) -> MPMediaPickerController {
        let picker = MPMediaPickerController(mediaTypes: .music)
        picker.allowsPickingMultipleItems = false
        picker.showsCloudItems = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: MPMediaPickerController, context: Context) {}

    final class Coordinator: NSObject, MPMediaPickerControllerDelegate {
        let picked: (MPMediaItem?) -> Void
        init(picked: @escaping (MPMediaItem?) -> Void) { self.picked = picked }
        func mediaPicker(_ mediaPicker: MPMediaPickerController, didPickMediaItems collection: MPMediaItemCollection) {
            picked(collection.items.first)
        }
        func mediaPickerDidCancel(_ mediaPicker: MPMediaPickerController) { picked(nil) }
    }
}
