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
                    .font(.system(size: nameSize, weight: .bold, design: .rounded))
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
        // The facts always sit on their own line under the name (대표 2026-11-20), so the row does not jump between layouts.
        return VStack(alignment: .leading, spacing: 2) {
            nameRow(selectedLook)
            if !factsText.isEmpty { facts }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Two looks from a cut-out: a swipe along the name shows the other part's look.
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard model.hasTwoCutoutLooks, abs(value.translation.width) > abs(value.translation.height) else { return }
            model.cutoutEditing = model.editingPart == .inside ? .outside : .inside
        })
    }

    private var factsText: String {
        model.batch.isEmpty ? model.facts : EditorModel.batchFactsLine(groupTitle: model.batchGroupTitle)
    }

    /// The button that folds the graphs and the name away, the tools, and at the right end where the open item stands in a
    /// batch (대표 2026-11-26). The sign keeps one height whatever the look offers, so the tools draw closer together before
    /// the counter goes on a line of its own.
    private var toolsAndCounter: some View {
        ViewThatFits(in: .horizontal) {
            toolsLine(toolWidth: 44, showsCounter: true)
            toolsLine(toolWidth: 36, showsCounter: true)
            VStack(alignment: .trailing, spacing: 2) {
                toolsLine(toolWidth: 36, showsCounter: false)
                if !model.batch.isEmpty { counter }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toolsLine(toolWidth: CGFloat, showsCounter: Bool) -> some View {
        HStack(spacing: 0) {
            foldButton(width: toolWidth)
            toolRow(model.selectedLook, width: toolWidth)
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
            .lineLimit(1)
    }

    /// Which part's look the tools work on when a cut-out gives the Selected part and the background a look each.
    private var shownPart: EditorModel.CutoutPart { model.editingPart }

    private func nameRow(_ mainLook: FilterLook?) -> some View {
        let selectedLook = shownPart == .outside ? model.cutoutLook(.outside) : mainLook
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            if model.hasTwoCutoutLooks {
                // Selected on the left, Background on the right: tap one to change its look with the list and the slider.
                HStack(spacing: 8) {
                    partButton(.inside)
                    partButton(.outside)
                }
            } else {
                singleName(selectedLook)
            }
        }
        // One height for both layouts (one name, or Selected and Background side by side), so the picture above never changes size when the look changes (대표 2026-11-22).
        .frame(minHeight: Self.nameRowHeight(nameSize: nameSize, chipSize: chipSize), alignment: .leading)
    }

    /// The tall layout (a cut-out's two looks) decides the height; the one-name layout is padded up to it.
    static func nameRowHeight(nameSize: Double, chipSize: Double) -> Double {
        max(44, chipSize * 1.4 + nameSize * 0.66 * 1.4 + 8)
    }

    /// One part of a two-look cut-out: its name, with the part above it. The one being changed is filled.
    private func partButton(_ part: EditorModel.CutoutPart) -> some View {
        let look = model.cutoutLook(part)
        let on = model.editingPart == part
        return Button { model.cutoutEditing = part } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(part == .inside ? "Selected" : "Background")
                    .font(.system(size: chipSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Style.rose)
                HStack(spacing: 4) {
                    Text(look?.name ?? "")
                        .font(.system(size: nameSize * 0.66, weight: .bold, design: .rounded))
                        .foregroundStyle(on ? Style.ink : Style.faded)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    if let flag = look.flatMap({ CameraLUTPresets.flag(forIdentifier: $0.id) }) {
                        Text(flag).font(.system(size: nameSize * 0.45))
                    }
                    if let look, ProLooks.isPro(look) { ProBadge(size: 9) }
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(on ? Style.yellow : Color.clear)
                    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(on ? Color.clear : Style.track, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(part == .inside ? "Selected" : "Background"), \(look?.name ?? "")")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.part.\(part.rawValue)")
    }

    private func singleName(_ selectedLook: FilterLook?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(selectedLook?.name ?? "")
                .font(.system(size: nameSize, weight: .bold, design: .rounded))
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let flag = selectedLook.flatMap({ CameraLUTPresets.flag(forIdentifier: $0.id) }) {
                Text(flag).font(.system(size: nameSize * 2 / 3))
            }
            if let selectedLook, ProLooks.isPro(selectedLook) { ProBadge(size: 10) }
            if let selectedLook { signIcons(selectedLook) }
        }
    }

    /// Under the name, so a long name is never cut short by them: the tools for the look and the picture.
    private func toolRow(_ mainLook: FilterLook?, width: CGFloat) -> some View {
        let selectedLook = shownPart == .outside ? model.cutoutLook(.outside) : mainLook
        // Without PRO the tools are dimmed; a tap says why in one line. The colour editor and the save button stay open while the
        // free version still has its one look to make (CustomAllowance).
        let locked = !model.store.hasPro
        let colourLocked = !model.allows(.colour)
        let saveLocked = !model.allows(.saveLook)
        return HStack(spacing: 0) {
            if model.photo != nil, model.selectedLook.map({ !model.isColorEditable($0) }) ?? true {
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
            if selectedLook != nil, selectedLook?.id != plainLook.id {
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
            if shownPart == .inside, let selectedLook, model.canSaveAs(selectedLook) {
                Button { if model.proTool(.saveLook) { model.startSaveAs() } } label: {
                    FloppyIcon()
                        .frame(width: 18, height: 18)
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
            if shownPart == .inside, let selectedLook, model.canDelete(selectedLook) {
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

/// Strength from 1 to 10; the untouched picture has none.
struct StrengthControl: View {
    @Bindable var model: EditorModel

    var body: some View {
        HStack(spacing: 10) {
            let background = model.editingPart == .outside
            Slider(value: background ? $model.outsideStrength : $model.strength, in: 1...10, step: 1, onEditingChanged: { model.dragging = $0 })
                .tint(Style.rose)
                .accessibilityLabel(background ? "Background filter strength" : "Filter strength")
            Text(verbatim: "\(Int(background ? model.outsideStrength : model.strength))")
                .font(Style.mono(14))
                .foregroundStyle(Style.ink)
                .frame(width: 24, alignment: .trailing)
        }
        .frame(height: 32)
        .opacity(model.selectedLook?.cube == nil ? 0 : 1)
        .disabled(model.selectedLook?.cube == nil)
        // Invisible when the look has nothing to strengthen: not there for VoiceOver either.
        .accessibilityHidden(model.selectedLook?.cube == nil)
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

/// A floppy disk, for the save button (SF Symbols has none).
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
