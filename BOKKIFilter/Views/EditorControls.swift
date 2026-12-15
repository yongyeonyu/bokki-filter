import CameraLUTRender
import SwiftUI

/// The graphs. Reads the scopes itself, so a new measurement redraws these and nothing around them.
struct ScopesPanel: View {
    let model: EditorModel

    var body: some View {
        LookScopesView(scopes: model.scopes, ink: Style.ink)
            .onAppear { model.scopeViewAppeared() }
            .onDisappear { model.scopeViewDisappeared() }
    }
}

/// The station sign: where you are, and the picture's facts.
struct LookSign: View {
    @Bindable var model: EditorModel
    /// The trash button was tapped: the look waiting for "Delete".
    @State private var deleting: FilterLook?
    @ScaledMetric(relativeTo: .title) private var nameSize = 30.0
    @ScaledMetric(relativeTo: .caption) private var factsSize = 12.0
    @ScaledMetric(relativeTo: .caption) private var chipSize = 12.0
    @ScaledMetric(relativeTo: .caption) private var chipHeight = 26.0

    var body: some View {
        // Holding the picture shows it as it came. The sign keeps its whole layout underneath (hidden), so nothing around
        // the picture moves and the picture keeps its frame.
        VStack(alignment: .trailing, spacing: 0) {
            sign
            chips
        }
        .opacity(model.comparing ? 0 : 1)
        .allowsHitTesting(!model.comparing)
        .accessibilityHidden(model.comparing)
        .overlay(alignment: .topLeading) {
            if model.comparing {
                Text("As it came")
                    .font(.system(size: nameSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Style.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .accessibilityIdentifier("bokki.filter.as-it-came")
            }
        }
    }

    /// Next to the facts: the correction's switch, and the offer to take a chart in the picture as the reference.
    @ViewBuilder private var chips: some View {
        if model.canCorrect || model.chartCandidate != nil {
            HStack(spacing: 8) {
                if model.chartCandidate != nil {
                    chip("Use as reference", isOn: true, id: "bokki.filter.chart.use") { model.useChartAsReference() }
                }
                if model.canCorrect {
                    chip("Chart", isOn: model.usesColorReference, id: "bokki.filter.chart", value: model.usesColorReference ? "On" : "Off") {
                        model.toggleColorReference()
                    }
                    .opacity(model.allows(.chart) ? 1 : 0.35)
                    .accessibilityHint(model.allows(.chart) ? "" : "Part of PRO")
                }
            }
            .padding(.top, 2)
        }
    }

    private func chip(_ title: String, isOn: Bool, id: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: chipSize, weight: .semibold, design: .rounded))
                .foregroundStyle(isOn ? Style.ink : Style.faded)
                .padding(.horizontal, 10)
                .frame(minHeight: chipHeight)
                .background { Capsule().fill(isOn ? Style.yellow : Color.clear) }
                .overlay { Capsule().stroke(isOn ? Color.clear : Style.track, lineWidth: 1) }
                .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityIdentifier(id)
    }

    private var sign: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !model.hidesGraphs { nameAndFacts }
            toolsAndCounter
        }
        .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let deleting { model.remove(deleting) }
                deleting = nil
            }
        } message: {
            Text("It goes from Yours on this phone. This can't be undone.")
        }
    }

    private var nameAndFacts: some View {
        let selectedLook = model.selectedLook
        let sceneTags = LookSceneTags.tags(forIdentifier: selectedLook?.id)
        // The facts always sit on their own line under the name (대표 2026-11-20), so the row does not jump between layouts.
        return VStack(alignment: .leading, spacing: 2) {
            nameRow(selectedLook)
            if !factsText.isEmpty { facts }
            if !sceneTags.isEmpty {
                SceneTagsLine(tags: sceneTags, size: factsSize)
                    .accessibilityIdentifier("bokki.filter.sceneTags")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var factsText: String {
        if !model.batch.isEmpty { return EditorModel.batchFactsLine(groupTitle: model.batchGroupTitle) }
        if let status = model.slateStatus, let hint = model.slateTrimHint {
            return "\(status) · \(model.facts)\n\(hint)"
        }
        if let status = model.captureStatus { return status + " · " + model.facts }
        return model.facts
    }

    /// Every tool takes a full 44 pt, side by side, so no two touch areas overlap.
    static let toolWidth: CGFloat = 44

    /// The button that folds the graphs and the name away, the tools, and at the right end where the open item stands in a
    /// batch (대표 2026-11-26). The sign keeps one height whatever the look offers: the counter goes on a line of its own first,
    /// and when the tools still do not fit (a narrow iPhone, the side panel of an unfolded iPhone Duo) they slide sideways
    /// (대표 2026-12-09) rather than draw closer than 44 pt.
    private var toolsAndCounter: some View {
        ViewThatFits(in: .horizontal) {
            toolsLine(showsCounter: true)
            VStack(alignment: .trailing, spacing: 2) {
                toolsLine(showsCounter: false)
                if !model.batch.isEmpty { counter }
            }
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 0) {
                    foldButton(width: Self.toolWidth)
                    // The row is drawn 28 pt high like the others; the padding gives the scroll view the full 44 pt touch height
                    // without making the sign taller.
                    ScrollView(.horizontal) {
                        toolRow(model.selectedLook, width: Self.toolWidth)
                            .padding(.vertical, 8)
                    }
                    .scrollIndicators(.hidden)
                    .padding(.vertical, -8)
                }
                if !model.batch.isEmpty { counter }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toolsLine(showsCounter: Bool) -> some View {
        HStack(spacing: 0) {
            foldButton(width: Self.toolWidth)
            toolRow(model.selectedLook, width: Self.toolWidth)
            Spacer(minLength: 0)
            if showsCounter, !model.batch.isEmpty { counter.padding(.leading, 8) }
        }
    }

    /// Hides the graphs and the look's name so the picture is larger, and brings them back.
    private func foldButton(width: CGFloat) -> some View {
        let folded = model.hidesGraphs
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { model.foldsGraphs.toggle() }
        } label: {
            Image(systemName: folded ? "chevron.up" : "chevron.down")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Style.ink)
                .frame(minWidth: width, minHeight: 28)
                .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .accessibilityLabel(folded ? "Show graphs" : "Hide graphs")
        .accessibilityAddTraits(folded ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.panels")
    }

    private var counter: some View {
        Text(verbatim: EditorModel.itemCounterText(position: model.batchPosition, count: model.batch.count))
            .font(Style.mono(factsSize * 1.25))
            .foregroundStyle(Style.faded)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Item \(model.batchPosition + 1) of \(model.batch.count)")
            .accessibilityIdentifier("bokki.filter.itemCounter")
    }

    private var facts: some View {
        Text(verbatim: factsText)
            .font(Style.mono(factsSize))
            .foregroundStyle(Style.faded)
            .lineLimit(model.captureStatus != nil || model.slateStatus != nil ? 3 : 1)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The name of the picked layer's look (the layers are picked with the previews on the picture).
    private func nameRow(_ mainLook: FilterLook?) -> some View {
        let selectedLook = model.shownLightLayer.part == nil ? mainLook : model.shownLook
        return HStack(alignment: .firstTextBaseline, spacing: 8) { singleName(selectedLook) }
            // One height whatever the look offers, so the picture above never changes size when the look changes (대표 2026-11-22).
            .frame(minHeight: Self.nameRowHeight(nameSize: nameSize, chipSize: chipSize), alignment: .leading)
    }

    static func nameRowHeight(nameSize: Double, chipSize: Double) -> Double {
        max(44, chipSize * 1.4 + nameSize * 0.66 * 1.4 + 8)
    }

    private func singleName(_ selectedLook: FilterLook?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(selectedLook?.name ?? "")
                .font(.system(size: nameSize, weight: .semibold, design: .rounded))
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let flag = selectedLook.flatMap({ UserLooks.flag(forLook: $0.id) }) {
                Text(flag).font(.system(size: nameSize * 2 / 3))
            }
            if let selectedLook, ProLooks.isPro(selectedLook) { ProBadge(size: 10) }
            if let selectedLook { signIcons(selectedLook) }
        }
    }

    /// Under the name, so a long name is never cut short by them: the tools for the look and the picture.
    private func toolRow(_ mainLook: FilterLook?, width: CGFloat) -> some View {
        let wholeLayer = model.shownLightLayer == .whole
        let selectedLook = wholeLayer ? mainLook : model.shownLook
        // Without PRO the tools are dimmed; a tap says why in one line. The colour editor and the save button stay open while the
        // free version still has its one look to make (CustomAllowance).
        let locked = !model.store.hasPro
        let colourLocked = !model.allows(.colour)
        let saveLocked = !model.allows(.saveLook)
        return HStack(spacing: 0) {
            // The palette, like the heart, the save button and the trash, acts on the whole picture's look (대표 2026-11-28).
            if wholeLayer, model.photo != nil, model.selectedLook.map({ !model.isColorEditable($0) }) ?? true {
                Button { if model.proTool(.colour) { model.openColorEditor() } } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(colourLocked ? 0.35 : 1)
                .accessibilityLabel("Edit colours")
                .accessibilityHint(colourLocked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.color")
            }
            if model.video == nil, model.photo != nil {
                Button { if model.proTool(.cutout) { model.openCutout() } } label: {
                    Image(systemName: "lasso")
                        .font(.system(size: 17))
                        .foregroundStyle(model.activeCutout == nil ? Style.ink : Style.rose)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(locked ? 0.35 : 1)
                .accessibilityLabel("Cut out")
                .accessibilityHint(locked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.cutout")
            }
            // Retouch (2026-12-01): beauty, spots, the eraser and old photo repair, for one photo at a time.
            if model.canRetouch {
                Button { if model.proTool(.retouch) { model.openRetouch() } } label: {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(locked ? 0.35 : 1)
                .accessibilityLabel("Retouch")
                .accessibilityHint(locked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.retouch")
            }
            // A photo has all the light effects; a movie has the blur alone.
            if model.photo != nil || model.video != nil {
                Button { if model.proTool(.light) { model.openLight() } } label: {
                    Image(systemName: model.lightIsEmpty ? "sparkle" : "sparkles")
                        .font(.system(size: 17))
                        .foregroundStyle(model.lightIsEmpty ? Style.ink : Style.rose)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(locked ? 0.35 : 1)
                .accessibilityLabel(model.video != nil ? "Blur" : "Light effects")
                .accessibilityHint(locked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.light")
            }
            // The two layers, small, right of the light button: the picture stays clear (대표 2026-12-01).
            // While the light panel covers this row, they are on the picture instead (one place at a time).
            if model.video == nil, model.photo != nil, model.activeCutout != nil, !model.showsLight {
                LayerThumbnails(model: model, rowSide: 30)
                    .padding(.horizontal, 6)
            }
            // Words, stickers, a drawing and a frame (one photo at a time).
            if model.canDecorate {
                Button { if model.proTool(.decorate) { model.openDecor() } } label: {
                    Image(systemName: "textformat")
                        .font(.system(size: 17))
                        .foregroundStyle(model.decorDesk.decoration.isEmpty ? Style.ink : Style.rose)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(locked ? 0.35 : 1)
                .accessibilityLabel("Decorate")
                .accessibilityHint(locked ? "Part of PRO" : "Text, stickers, drawing and frames")
                .accessibilityIdentifier("bokki.filter.decorate")
            }
            // Crop and Adjust (2026-12-01): photos and movies, on the whole picture.
            if wholeLayer, model.photo != nil || model.video != nil {
                PictureToolButtons(model: model, width: width, locked: locked)
            }
            if wholeLayer, selectedLook != nil, selectedLook?.id != plainLook.id {
                let kept = model.selectedFavorite != nil
                Button { model.toggleFavorite() } label: {
                    Image(systemName: kept ? "heart.fill" : "heart")
                        .font(.system(size: 17))
                        .foregroundStyle(kept ? Style.rose : Style.ink)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel(kept ? "Remove from favorites" : "Add to favorites")
                .accessibilityAddTraits(kept ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.favorite")
            }
            if wholeLayer, let selectedLook, model.canSaveAs(selectedLook) {
                Button { if model.proTool(.saveLook) { model.startSaveAs() } } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .opacity(saveLocked ? 0.35 : 1)
                .accessibilityLabel("Save as a new look")
                .accessibilityHint(saveLocked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.save-look")
            }
            if wholeLayer, let selectedLook, model.canDelete(selectedLook) {
                Button { deleting = selectedLook } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Delete \(selectedLook.name)")
                .accessibilityIdentifier("bokki.filter.delete-look")
            }
            if let selectedLook, CameraLUTRecipe.isUserEditable(selectedLook.id) {
                Button { model.openTune(selectedLook) } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .opacity(model.allows(.colour) ? 1 : 0.35)
                        .frame(minWidth: width, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Tune \(selectedLook.name)")
                .accessibilityHint(model.allows(.colour) ? "" : "Part of PRO")
                .accessibilityIdentifier("bokki.filter.tune")
            }
        }
    }

    /// By the name, the face marks turn the look's face work on and off once a face has been found.
    @ViewBuilder private func signIcons(_ look: FilterLook) -> some View {
        let hasFaceWork = CameraLUTFaceGuard.strength(forIdentifier: look.id) != nil
            || CameraLUTFaceGuard.softGlow(forIdentifier: look.id) != nil
        if model.photo?.faces.isEmpty == false && hasFaceWork {
            Button {
                model.usesFaces.toggle()
            } label: {
                HStack(spacing: 2) {
                    Image(systemName: model.usesFaces ? "face.smiling" : "face.dashed")
                    if CameraLUTFaceGuard.softGlow(forIdentifier: look.id) != nil, model.usesFaces { Image(systemName: "sparkles") }
                }
                .font(.system(size: 17))
                .foregroundStyle(model.usesFaces ? Style.rose : Style.faded)
                .frame(minWidth: 44, minHeight: 28)
                .contentShape(MinimumHitShape())
            }
            .hoverEffect(.highlight)
            .accessibilityLabel("Face retouching")
            .accessibilityValue(model.usesFaces ? "On" : "Off")
            .accessibilityIdentifier("bokki.filter.faces")
        } else {
            LookIcons(look: look, size: 15)
        }
    }
}

/// QR videos also accept 0 for input conversion without a creative look.
struct StrengthControl: View {
    @Bindable var model: EditorModel

    var body: some View {
        HStack(spacing: 10) {
            let value: Binding<Double> = switch model.shownLightLayer {
            case .whole: $model.strength
            case .selected: $model.insideStrength
            case .background: $model.outsideStrength
            }
            // A saved favourite or project can also carry a zero-strength QR edit.
            let minimum = model.lookSlate != nil || model.captureLook?.state == .original || value.wrappedValue < 1 ? 0.0 : 1.0
            Slider(value: value, in: minimum...10, step: 1, onEditingChanged: { editing in
                model.dragging = editing
                if !editing {
                    FilterAnalytics.feature("look", "strength_change",
                                            ["look_kind": FilterAnalytics.lookKind(model.shownLook?.id).rawValue,
                                             "value_bucket": FilterAnalytics.strengthBucket(value.wrappedValue)])
                }
            })
                .tint(Style.rose)
                .accessibilityLabel(model.shownLightLayer == .whole ? "Filter strength" : "\(model.shownLightLayer.title) filter strength")
            Text(verbatim: value.wrappedValue.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))))
                .font(Style.mono(14))
                .foregroundStyle(Style.ink)
                .frame(width: 24, alignment: .trailing)
        }
        .frame(height: 32)
        .opacity(model.shownLook?.cube == nil ? 0 : 1)
        .disabled(model.shownLook?.cube == nil)
        // Invisible when the look has nothing to strengthen: not there for VoiceOver either.
        .accessibilityHidden(model.shownLook?.cube == nil)
        .sensoryFeedback(.selection, trigger: model.strength)
    }
}

/// How a DNG / RAW is developed before the look: the boost from flat light toward a camera-style contrast. Shown for RAW only.
struct RawControl: View {
    @Bindable var model: EditorModel

    var body: some View {
        if model.photo?.rawDevelop != nil {
            HStack(spacing: 10) {
                Text("RAW")
                    .font(Style.mono(12))
                    .foregroundStyle(Style.faded)
                    .frame(width: 34, alignment: .leading)
                Slider(value: $model.rawBoostDraft, in: RawDevelopParams.boostRange,
                       onEditingChanged: { editing in if !editing { model.commitRawBoost() } })
                    .tint(Style.rose)
                    .accessibilityLabel("RAW boost")
                    .accessibilityIdentifier("bokki.filter.raw.boost")
                Text(verbatim: "\(Int((model.rawBoostDraft / RawDevelopParams.boostRange.upperBound * 100).rounded()))")
                    .font(Style.mono(14))
                    .foregroundStyle(Style.ink)
                    .frame(width: 30, alignment: .trailing)
                // RAWSTACK (대표 2026-12-02): only when the batch has frames of the same burst as the open RAW.
                if let count = model.rawStackOffer {
                    Button { model.stackRawBurst() } label: {
                        Text(verbatim: "Stack \(count)")
                            .font(Style.mono(12))
                            .foregroundStyle(Style.ink)
                            .padding(.horizontal, 10)
                            .frame(minWidth: 44, minHeight: 28)
                            .overlay(Capsule().stroke(Style.rose, lineWidth: 1))
                            .contentShape(Rectangle().inset(by: -8))
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isStacking)
                    .opacity(model.isStacking ? 0.4 : 1)
                    .accessibilityLabel(RawStacking.buttonTitle(count))
                    .accessibilityIdentifier("bokki.filter.raw.stack")
                }
            }
            .frame(height: 32)
        }
    }
}

/// Marks the looks that recognize faces and the ones that add a soft glow to them.
struct LookIcons: View {
    let look: FilterLook
    let size: CGFloat

    var body: some View {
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
}

/// A floppy disk, for the button that saves the picture (SF Symbols has none).
struct FloppyIcon: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height, line = max(1.6, w * 0.09)
            let r = w * 0.12
            var body = Path()
            body.move(to: CGPoint(x: r, y: 0))
            body.addLine(to: CGPoint(x: w * 0.78, y: 0))
            body.addLine(to: CGPoint(x: w, y: h * 0.22))
            body.addLine(to: CGPoint(x: w, y: h - r))
            body.addQuadCurve(to: CGPoint(x: w - r, y: h), control: CGPoint(x: w, y: h))
            body.addLine(to: CGPoint(x: r, y: h))
            body.addQuadCurve(to: CGPoint(x: 0, y: h - r), control: CGPoint(x: 0, y: h))
            body.addLine(to: CGPoint(x: 0, y: r))
            body.addQuadCurve(to: CGPoint(x: r, y: 0), control: .zero)
            body.closeSubpath()
            let inset = line / 2
            let shape = body.applying(CGAffineTransform(translationX: inset, y: inset)
                .scaledBy(x: (w - line) / w, y: (h - line) / h))
            context.stroke(shape, with: .foreground, style: StrokeStyle(lineWidth: line, lineJoin: .round))
            // The shutter at the top and the label at the bottom.
            context.fill(Path(CGRect(x: w * 0.28, y: inset, width: w * 0.38, height: h * 0.28)), with: .foreground)
            context.stroke(Path(roundedRect: CGRect(x: w * 0.22, y: h * 0.56, width: w * 0.56, height: h * 0.44 - inset),
                                cornerRadius: w * 0.04), with: .foreground, lineWidth: line)
        }
        .accessibilityHidden(true)
    }
}

/// Scene tags for a look, read straight from the engine's canonical table without copying or translating (SCENETAGS1214).
enum LookSceneTags {
    /// Returns the engine's scene tags for a look identifier (empty for Original, imported cubes, or unknown IDs).
    static func tags(forIdentifier id: String?) -> [String] {
        guard let id, !id.isEmpty else { return [] }
        let base = CameraLUTRecipe.baseIdentifier(id)
        return CameraLUTPresets.sceneTags(for: base)
    }

    /// Joins up to `maxTags` non-empty tags with " · ", or returns nil when there are none.
    static func line(for tags: [String], maxTags: Int = 3) -> String? {
        guard maxTags > 0 else { return nil }
        let clean = tags.prefix(maxTags)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return clean.isEmpty ? nil : clean.joined(separator: " · ")
    }

    static func line(forIdentifier id: String?, maxTags: Int = 3) -> String? {
        line(for: tags(forIdentifier: id), maxTags: maxTags)
    }
}

/// One quiet line of scene tags ("Night · Night walk · City lights"). Drops to two tags when horizontal room runs out,
/// then truncates with an ellipsis rather than wrapping to a second line (Option A, 대표 2026-12-08).
struct SceneTagsLine: View {
    let tags: [String]
    let size: CGFloat

    var body: some View {
        if let full = LookSceneTags.line(for: tags, maxTags: 3) {
            let compact = LookSceneTags.line(for: tags, maxTags: 2) ?? full
            ViewThatFits(in: .horizontal) {
                Text(verbatim: full)
                    .font(.system(size: size, weight: .regular, design: .rounded))
                    .foregroundStyle(Style.faded)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(verbatim: compact)
                    .font(.system(size: size, weight: .regular, design: .rounded))
                    .foregroundStyle(Style.faded)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityLabel("Best for \(full)")
        }
    }
}
