import SwiftUI

enum ExportOptionsRoute: Hashable {
    case agents
}

/// What a saved photo or movie is made of. Every default says "same as source". The choices are kept between launches.
struct ExportOptionsView: View {
    @Bindable var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var estimate: Int64?
    @State private var targetText = ""

    private enum SizeChoice: String, CaseIterable {
        case source, low, mid, high, target

        var title: String {
            switch self {
            case .source: "Same as source"
            case .low: "Low"
            case .mid: "Medium"
            case .high: "High"
            case .target: "Target size"
            }
        }
    }

    private var settings: ExportSettings { model.exportSettings }

    private var sizeChoice: SizeChoice {
        switch settings.videoSize {
        case .source: .source
        case .low: .low
        case .mid: .mid
        case .high: .high
        case .targetMegabytes: .target
        }
    }

    var body: some View {
        NavigationStack(path: $model.optionsPath) {
            Form {
                Section("Video resolution") {
                    ForEach(ExportSettings.VideoResolution.allCases, id: \.self) { resolution in
                        // A batch holds movies of other sizes: a size larger than one of them just does not enlarge that one.
                        let blocked = isBatch ? false : (model.videoSize.map { settings.upscales(resolution, source: $0) } ?? false)
                        row(Self.title(resolution), selected: settings.videoResolution == resolution, enabled: !blocked,
                            id: "resolution.\(resolution.rawValue)") { model.exportSettings.videoResolution = resolution }
                    }
                }
                Section {
                    NavigationLink(value: ExportOptionsRoute.agents) {
                        Label("AI Agents", systemImage: "sparkles")
                    }.accessibilityIdentifier("bokki.filter.options.agents")
                }
                Section("Video size") {
                    ForEach(SizeChoice.allCases, id: \.self) { choice in
                        row(choice.title, selected: sizeChoice == choice, enabled: true, id: "size.\(choice.rawValue)") { choose(choice) }
                    }
                    if sizeChoice == .target {
                        HStack {
                            Text("Target size")
                            Spacer()
                            TextField("MB", text: $targetText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(minWidth: 60, maxWidth: 120)
                                .accessibilityIdentifier("bokki.filter.options.target")
                                .onChange(of: targetText) { _, text in
                                    if let megabytes = Double(text.replacingOccurrences(of: ",", with: ".")), megabytes > 0 {
                                        model.exportSettings.videoSize = .targetMegabytes(megabytes)
                                    }
                                }
                            Text("MB").foregroundStyle(.secondary)
                        }
                        if movieCount > 1 {
                            Toggle("Total for all videos", isOn: $model.exportSettings.totalTarget)
                                .accessibilityIdentifier("bokki.filter.options.target.total")
                        }
                    }
                    if model.video != nil || (isBatch && movieCount > 0) {
                        HStack {
                            Text("Estimated size")
                            Spacer()
                            Text(isBatch ? "varies by item" : (estimate.map { "about " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…"))
                                .foregroundStyle(.secondary)
                                .accessibilityIdentifier("bokki.filter.options.estimate")
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if showsFit {
                    Section {
                        ForEach(ExportSettings.ScaleMode.allCases, id: \.self) { mode in
                            row(Self.title(mode), selected: settings.scaleMode == mode, enabled: true, id: "fit.\(mode.rawValue)") {
                                model.exportSettings.scaleMode = mode
                            }
                        }
                    } header: {
                        Text("Fit")
                    } footer: {
                        Text("Fit keeps the whole picture and adds bars. Fill crops the edges. Stretch changes the shape.")
                    }
                }
                if isBatch {
                    Section {
                        ForEach(ToneMatch.Target.allCases, id: \.self) { target in
                            row(Self.title(target), selected: settings.toneMatch == target, enabled: true, id: "match.\(target.rawValue)") {
                                model.exportSettings.toneMatch = target
                            }
                        }
                    } header: {
                        Text("Match colors")
                    } footer: {
                        Text("Evens out exposure and white balance across the batch before the look.")
                    }
                }
                Section {
                    ForEach(ExportSettings.PhotoLongEdge.allCases, id: \.self) { edge in
                        // Upscale is PRO (2026-12-01): without it the row stays in sight, greyed, and says so.
                        let locked = edge == .upscale2x && !model.store.hasPro
                        row(Self.title(edge) + (locked ? " · PRO" : ""), selected: settings.photoLongEdge == edge, enabled: !locked,
                            id: "photo.\(edge.rawValue)") {
                            model.exportSettings.photoLongEdge = edge
                        }
                    }
                } header: {
                    Text("Photo size")
                } footer: {
                    Text("The long edge. Only Upscale ×2 makes a photo larger: it doubles each side on this iPhone, sharpening edges as it goes.")
                }
                Section {
                    // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment to re-enable Market Profile row:
                    /*
                    NavigationLink { ProfileView(model: model) } label: {
                        HStack {
                            Text("Profile")
                            Spacer()
                            Text(model.profileNickname).foregroundStyle(Style.faded)
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 26))
                                .foregroundStyle(Style.ink)
                                .accessibilityHidden(true)
                        }
                    }
                    .accessibilityIdentifier("bokki.filter.options.profile")
                    */
                } footer: {
                    Text(CityNames.attribution)
                }
            }
            .navigationTitle("Export options")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ExportOptionsRoute.self) { route in
                switch route {
                case .agents: AgentReviewView(model: model)
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("bokki.filter.options.done")
                }
            }
            .task(id: model.exportSettings) { await refreshEstimate() }
            .onAppear {
                if case .targetMegabytes(let megabytes) = settings.videoSize { targetText = Self.text(megabytes) }
            }
        }
        .accessibilityIdentifier("bokki.filter.options.sheet")
        .presentationDetents([.large])
    }

    /// More than one item is picked: choices that depend on one item's size are not decided from the open one.
    private var isBatch: Bool { model.batch.count > 1 }

    private var movieCount: Int { model.batch.filter(\.isMovie).count }

    /// Fit, fill and stretch only matter when the frame's shape is not the movie's.
    private var showsFit: Bool {
        guard settings.videoResolution != .source else { return false }
        if isBatch { return true }
        guard let size = model.videoSize else { return true }
        return settings.reshapes(source: size)
    }

    private func choose(_ choice: SizeChoice) {
        switch choice {
        case .source: model.exportSettings.videoSize = .source
        case .low: model.exportSettings.videoSize = .low
        case .mid: model.exportSettings.videoSize = .mid
        case .high: model.exportSettings.videoSize = .high
        case .target:
            let megabytes = estimate.map { max(1, Double($0) / 1_000_000) } ?? 50
            let rounded = megabytes.rounded()
            targetText = Self.text(rounded)
            model.exportSettings.videoSize = .targetMegabytes(rounded)
        }
    }

    private func refreshEstimate() async {
        guard let video = model.video else { return }
        estimate = nil
        estimate = await VideoFilter.estimatedBytes(video, settings: model.exportSettings)
    }

    private func row(_ title: String, selected: Bool, enabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(Style.rose).fontWeight(.semibold) }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(enabled ? Color.primary : Color.secondary)
        .disabled(!enabled)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.options.\(id)")
    }

    private static func text(_ megabytes: Double) -> String {
        megabytes == megabytes.rounded() ? String(Int(megabytes)) : String(format: "%.1f", megabytes)
    }

    static func title(_ resolution: ExportSettings.VideoResolution) -> String {
        switch resolution {
        case .source: "Same as source"
        case .uhd4K: "4K"
        case .qhd1440: "1440p"
        case .fhd1080: "1080p"
        case .hd720: "720p"
        case .sd480: "480p"
        }
    }

    static func title(_ target: ToneMatch.Target) -> String {
        switch target {
        case .off: "Off"
        case .openItem: "To this item"
        case .average: "To the average"
        }
    }

    static func title(_ mode: ExportSettings.ScaleMode) -> String {
        switch mode {
        case .fit: "Fit"
        case .fill: "Fill"
        case .stretch: "Stretch"
        }
    }

    static func title(_ edge: ExportSettings.PhotoLongEdge) -> String {
        switch edge {
        case .source: "Same as source"
        case .upscale2x: "Upscale ×2"
        case .px4096: "4096 px"
        case .px2048: "2048 px"
        case .px1080: "1080 px"
        }
    }
}
