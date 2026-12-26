import CameraLUTRender
import SwiftUI

/// The graphs. Reads the scopes itself, so a new measurement redraws these and nothing around them.
struct ScopesPanel: View {
    let model: EditorModel

    var compact = false

    var body: some View {
        LookScopesView(scopes: model.scopes, ink: Style.ink, compact: compact)
            .onAppear { model.scopeViewAppeared() }
            .onDisappear { model.scopeViewDisappeared() }
    }
}

/// The simplified 2-line look header: title + inline strength on line 1, scene tags/chart chips + look actions + counter on line 2.
struct LookSign: View {
    @Bindable var model: EditorModel
    /// Maximum horizontal width given to the inline strength slider.
    var inlineStrengthWidth: CGFloat = 164
    /// The trash button was tapped: the look waiting for "Delete".
    @State private var deleting: FilterLook?
    @ScaledMetric(relativeTo: .title) private var nameSize = 30.0
    @ScaledMetric(relativeTo: .caption) private var factsSize = 11.5
    @ScaledMetric(relativeTo: .caption) private var chipSize = 11.5
    @ScaledMetric(relativeTo: .caption) private var chipHeight = 24.0

    var body: some View {
        // Holding the picture shows it as it came. The sign keeps its whole layout underneath (hidden), so nothing around
        // the picture moves and the picture keeps its frame.
        sign
            .opacity(model.comparing ? 0 : 1)
            .allowsHitTesting(!model.comparing)
            .accessibilityHidden(model.comparing)
            .overlay(alignment: .topLeading) {
                if model.comparing {
                    Text("As it came")
                        .font(.system(size: min(nameSize, 22), weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(Style.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .padding(.top, showsFacts ? 16 : 8)
                        .accessibilityIdentifier("bokki.filter.as-it-came")
                }
            }
    }

    private var showsFacts: Bool {
        if model.slateStatus != nil || model.captureStatus != nil { return true }
        return !model.hidesGraphs && !factsText.isEmpty
    }

    /// Compact chips beside the scene tags when a colour chart is offered or active.
    @ViewBuilder private var chips: some View {
        if model.canCorrect || model.chartCandidate != nil {
            HStack(spacing: 6) {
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
        }
    }

    private func chip(_ title: String, isOn: Bool, id: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: chipSize, weight: .semibold))
                .foregroundStyle(isOn ? .white : Style.faded)
                .padding(.horizontal, 9)
                .frame(minHeight: chipHeight)
                .background { Capsule().fill(isOn ? Style.ink : Color.white) }
                .overlay { Capsule().stroke(isOn ? Color.clear : Style.track, lineWidth: 1) }
                .contentShape(MinimumHitShape())
        }
        .hoverEffect(.highlight)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityIdentifier(id)
    }

    private var sign: some View {
        let selectedLook = model.selectedLook
        let sceneTags = LookSceneTags.tags(forIdentifier: selectedLook?.id)
        return VStack(alignment: .leading, spacing: 0) {
            if showsFacts { facts.padding(.bottom, 2) }
            nameRow(selectedLook)
            // Fixed-height row 2 so Original <-> Seoul and Looks <-> Tools never shift the picture or batch counter.
            HStack(spacing: 4) {
                Text("Ag")
                    .font(.system(size: factsSize))
                    .hidden()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(alignment: .leading) {
                        if model.canCorrect || model.chartCandidate != nil {
                            chips
                        } else if !sceneTags.isEmpty {
                            SceneTagsLine(tags: sceneTags, size: factsSize * 0.96)
                                .opacity(0.88)
                                .accessibilityIdentifier("bokki.filter.sceneTags")
                        }
                    }
                lookActionRow(selectedLook)
                if !model.batch.isEmpty { counter.padding(.leading, 4) }
            }
            .frame(height: 28)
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

    private var factsText: String {
        if !model.batch.isEmpty { return EditorModel.batchFactsLine(groupTitle: model.batchGroupTitle) }
        if let status = model.slateStatus, let hint = model.slateTrimHint {
            return "\(status) · \(model.facts)\n\(hint)"
        }
        if let status = model.captureStatus { return status + " · " + model.facts }
        return model.facts
    }

    /// Every standalone tool takes 44 pt where room allows.
    static let toolWidth: CGFloat = 44

    private var counter: some View {
        Text(verbatim: EditorModel.itemCounterText(position: model.batchPosition, count: model.batch.count))
            .font(Style.mono(factsSize * 1.15))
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

    /// Line 1: active look title (with flag / PRO / face guard) on the left and inline strength slider on the right.
    private func nameRow(_ mainLook: FilterLook?) -> some View {
        let selectedLook = model.shownLightLayer.part == nil ? mainLook : model.shownLook
        return HStack(alignment: .center, spacing: 10) {
            singleName(selectedLook)
            Spacer(minLength: 6)
            StrengthControl(model: model, inline: true)
                .frame(maxWidth: inlineStrengthWidth)
        }
        .frame(minHeight: 38, alignment: .leading)
    }

    static func nameRowHeight(nameSize: Double, chipSize: Double) -> Double {
        max(44, chipSize * 1.4 + nameSize * 0.66 * 1.4 + 8)
    }

    private func singleName(_ selectedLook: FilterLook?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(selectedLook?.name ?? "")
                .font(.system(size: min(nameSize, 20.5), weight: .semibold))
                .tracking(-0.35)
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
            if let flag = selectedLook.flatMap({ UserLooks.flag(forLook: $0.id) }) {
                Text(flag).font(.system(size: 13.5))
            }
            if let selectedLook, ProLooks.isPro(selectedLook) { ProBadge(size: 8.5) }
            if let selectedLook { signIcons(selectedLook) }
        }
    }

    /// Compact per-look actions pinned on the trailing side of line 2 (order: layers, favorite, save-look, tune, delete-look).
    private func lookActionRow(_ mainLook: FilterLook?) -> some View {
        let wholeLayer = model.shownLightLayer == .whole
        let selectedLook = wholeLayer ? mainLook : model.shownLook
        let saveLocked = !model.allows(.saveLook)
        let actionWidth: CGFloat = 32
        return HStack(spacing: 0) {
            if model.video == nil, model.photo != nil, model.activeCutout != nil, !model.showsLight {
                LayerThumbnails(model: model, rowSide: 24)
                    .padding(.trailing, 4)
            }
            if wholeLayer, selectedLook != nil, selectedLook?.id != plainLook.id {
                let kept = model.selectedFavorite != nil
                Button { model.toggleFavorite() } label: {
                    Image(systemName: kept ? "heart.fill" : "heart")
                        .font(.system(size: 14, weight: kept ? .semibold : .regular))
                        .foregroundStyle(kept ? Style.rose : Style.faded)
                        .frame(width: actionWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel(kept ? "Remove from favorites" : "Add to favorites")
                .accessibilityAddTraits(kept ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.favorite")
            }
            if wholeLayer, let selectedLook, model.canSaveAs(selectedLook) {
                Button { if model.proTool(.saveLook) { model.startSaveAs() } } label: {
                    Image(systemName: "square.and.arrow.down")
                        .font(.system(size: 14))
                        .foregroundStyle(Style.faded)
                        .frame(width: actionWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .opacity(saveLocked ? 0.35 : 1)
                .accessibilityLabel("Save as a new look")
                .accessibilityHint(saveLocked ? "Part of PRO" : "")
                .accessibilityIdentifier("bokki.filter.save-look")
            }
            if let selectedLook, CameraLUTRecipe.isUserEditable(selectedLook.id) {
                Button { model.openTune(selectedLook) } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 14))
                        .foregroundStyle(Style.ink)
                        .opacity(model.allows(.colour) ? 1 : 0.35)
                        .frame(width: actionWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Tune \(selectedLook.name)")
                .accessibilityHint(model.allows(.colour) ? "" : "Part of PRO")
                .accessibilityIdentifier("bokki.filter.tune")
            }
            if wholeLayer, let selectedLook, model.canDelete(selectedLook) {
                Button { deleting = selectedLook } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 14))
                        .foregroundStyle(Style.faded)
                        .frame(width: actionWidth, height: 28)
                        .contentShape(Rectangle())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Delete \(selectedLook.name)")
                .accessibilityIdentifier("bokki.filter.delete-look")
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
    var inline = false

    var body: some View {
        HStack(spacing: inline ? 6 : 10) {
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
                .tint(Style.ink)
                .accessibilityLabel(model.shownLightLayer == .whole ? "Filter strength" : "\(model.shownLightLayer.title) filter strength")
            Text(verbatim: value.wrappedValue.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US"))))
                .font(Style.mono(inline ? 12 : 14))
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: inline ? 30 : 42, height: inline ? 22 : 26)
                .background(Style.ink.opacity(0.06), in: Capsule())
        }
        .frame(height: 32)
        .opacity(model.shownLook?.cube == nil ? 0 : 1)
        .disabled(model.shownLook?.cube == nil)
        // Invisible when the look has nothing to strengthen: not there for VoiceOver either.
        .accessibilityHidden(model.shownLook?.cube == nil)
        .sensoryFeedback(.selection, trigger: model.strength)
    }
}

/// The 8 editing tools arranged as clean labeled Gallery Light cards inside the `Tools` mode of the bottom deck.
struct ToolsGrid: View {
    @Bindable var model: EditorModel
    var columnsCount: Int = 4
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: columnsCount)
        let grid = LazyVGrid(columns: columns, spacing: 7) {
            cards
        }
        .padding(.vertical, 4)
        if typeSize >= .xxxLarge {
            ScrollView(.vertical, showsIndicators: false) {
                grid
            }
        } else {
            grid
        }
    }

    @ViewBuilder private var cards: some View {
        let wholeLayer = model.shownLightLayer == .whole
        let locked = !model.store.hasPro
        let colourLocked = !model.allows(.colour)

        if wholeLayer, model.photo != nil, model.selectedLook.map({ !model.isColorEditable($0) }) ?? true {
            toolCard(
                title: "Color",
                symbol: "paintpalette",
                id: "bokki.filter.color",
                label: "Edit colours",
                hint: colourLocked ? "Part of PRO" : "",
                dimmed: colourLocked,
                active: false
            ) {
                if model.proTool(.colour) { model.openColorEditor() }
            }
        }
        if model.video == nil, model.photo != nil {
            toolCard(
                title: "Cutout",
                symbol: "lasso",
                id: "bokki.filter.cutout",
                label: "Cut out",
                hint: locked ? "Part of PRO" : "",
                dimmed: locked,
                active: model.activeCutout != nil
            ) {
                if model.proTool(.cutout) { model.openCutout() }
            }
        }
        if model.canRetouch {
            toolCard(
                title: "Retouch",
                symbol: "wand.and.stars",
                id: "bokki.filter.retouch",
                label: "Retouch",
                hint: locked ? "Part of PRO" : "",
                dimmed: locked,
                active: false
            ) {
                if model.proTool(.retouch) { model.openRetouch() }
            }
        }
        if model.photo != nil || model.video != nil {
            toolCard(
                title: model.video != nil ? "Video" : "Light",
                symbol: model.lightIsEmpty ? "sparkle" : "sparkles",
                id: "bokki.filter.light",
                label: model.video != nil ? "Blur" : "Light effects",
                hint: locked ? "Part of PRO" : "",
                dimmed: locked,
                active: !model.lightIsEmpty
            ) {
                if model.proTool(.light) { model.openLight() }
            }
        }
        if model.canDecorate {
            toolCard(
                title: "Decorate",
                symbol: "textformat",
                id: "bokki.filter.decorate",
                label: "Decorate",
                hint: locked ? "Part of PRO" : (model.video != nil ? "Text, emoji, stickers and handwriting" : "Text, emoji, stickers, handwriting and frames"),
                dimmed: locked,
                active: model.video != nil ? !(model.decorDesk.decoration.forVideo?.isEmpty ?? true) : !model.decorDesk.decoration.isEmpty
            ) {
                if model.proTool(.decorate) { model.openDecor() }
            }
        }
        if wholeLayer, model.photo != nil || model.video != nil {
            toolCard(
                title: "Crop",
                symbol: "crop.rotate",
                id: "bokki.filter.crop",
                label: "Crop and rotate",
                hint: locked ? "Part of PRO" : "",
                dimmed: locked,
                active: model.framingIsSet
            ) {
                model.openPicture(.crop)
            }
            toolCard(
                title: "Adjust",
                symbol: "dial.low",
                id: "bokki.filter.adjust",
                label: "Adjust",
                hint: locked ? "Part of PRO" : "",
                dimmed: locked,
                active: model.adjustIsSet
            ) {
                model.openPicture(.adjust)
            }
        }
        let folded = model.hidesGraphs
        toolCard(
            title: "Scopes",
            symbol: "chart.bar.xaxis",
            id: "bokki.filter.panels",
            label: folded ? "Show graphs" : "Hide graphs",
            hint: "",
            dimmed: false,
            active: !folded,
            traits: folded ? .isSelected : []
        ) {
            withAnimation(.easeInOut(duration: 0.2)) { model.foldsGraphs.toggle() }
        }
    }

    private func toolCard(
        title: String,
        symbol: String,
        id: String,
        label: String,
        hint: String,
        dimmed: Bool,
        active: Bool,
        traits: AccessibilityTraits = [],
        action: @escaping () -> Void
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(active ? Style.rose.opacity(0.12) : Style.ink.opacity(0.045))
                        .frame(width: 26, height: 26)
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? Style.rose : Style.ink)
                }
                Text(title)
                    .font(PanelType.font(11, weight: active ? .semibold : .medium, typeSize))
                    .foregroundStyle(active ? Style.ink : Style.faded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 54)
            .padding(.horizontal, 4)
            .background(Color.white, in: shape)
            .overlay(shape.strokeBorder(active ? Style.rose.opacity(0.32) : Style.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .opacity(dimmed ? 0.35 : 1)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityAddTraits(traits)
        .accessibilityIdentifier(id)
    }
}

/// Bottom bar of the deck: `Looks | Tools` segmented capsule on the leading side and a matching `Undo · Redo · Reset`
/// segmented capsule on the trailing side, both 34pt tall visually with full 44pt non-overlapping hit targets.
struct EditorDeckPicker: View {
    @Bindable var model: EditorModel
    var horizontalMargin: CGFloat = 20

    private static let visualHeight: CGFloat = 34
    private static let pillInset: CGFloat = 3

    var body: some View {
        let hasHistoryAction = model.canUndoEdit || model.canRedoEdit || model.canResetEdit
        HStack(spacing: 6) {
            ZStack {
                Capsule()
                    .fill(Style.ink.opacity(0.06))
                    .overlay(Capsule().strokeBorder(Style.hairline.opacity(0.65), lineWidth: 0.5))
                    .frame(height: Self.visualHeight)
                HStack(spacing: 2) {
                    segment(.looks)
                    segment(.tools, showsDot: model.hasActiveTools)
                }
                .padding(.horizontal, Self.pillInset)
            }
            .frame(minWidth: 122, idealWidth: 148, maxWidth: 156, minHeight: 44, maxHeight: 44)

            Spacer(minLength: 6)

            ZStack {
                Capsule()
                    .fill(hasHistoryAction ? Color.white : Style.ink.opacity(0.04))
                    .overlay(Capsule().strokeBorder(hasHistoryAction ? Style.hairline : Style.hairline.opacity(0.55), lineWidth: 1))
                    .shadow(color: hasHistoryAction ? Style.floatShadow.opacity(0.5) : .clear, radius: 2, y: 1)
                    .frame(height: Self.visualHeight)
                HStack(spacing: 0) {
                    historyIconButton(
                        symbol: "arrow.uturn.backward",
                        label: "Undo",
                        id: "bokki.filter.undo",
                        enabled: model.canUndoEdit,
                        action: model.undoEdit
                    )
                    .overlay(alignment: .trailing) { capsuleDivider }
                    historyIconButton(
                        symbol: "arrow.uturn.forward",
                        label: "Redo",
                        id: "bokki.filter.redo",
                        enabled: model.canRedoEdit,
                        action: model.redoEdit
                    )
                    .overlay(alignment: .trailing) { capsuleDivider }
                    resetButton
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            .frame(height: 44)
        }
        .padding(.horizontal, horizontalMargin)
        .frame(height: 44)
    }

    private var capsuleDivider: some View {
        Rectangle()
            .fill(Style.hairline)
            .frame(width: 1, height: 14)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func segment(_ tab: EditorDeckTab, showsDot: Bool = false) -> some View {
        let isOn = model.deckTab == tab
        let pillHeight = Self.visualHeight - Self.pillInset * 2
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) { model.deckTab = tab }
        } label: {
            HStack(spacing: 4) {
                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: isOn ? .semibold : .medium))
                    .foregroundStyle(isOn ? Style.ink : Style.faded)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if showsDot {
                    Circle()
                        .fill(Style.rose)
                        .frame(width: 5, height: 5)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: pillHeight)
            .background {
                if isOn {
                    Capsule()
                        .fill(Color.white)
                        .overlay(Capsule().strokeBorder(Style.hairline, lineWidth: 1))
                        .shadow(color: Style.floatShadow, radius: 2, y: 1)
                }
            }
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityLabel(tab.rawValue)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("bokki.filter.deck.\(tab == .looks ? "looks" : "tools")")
    }

    private func historyIconButton(
        symbol: String,
        label: String,
        id: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(enabled ? Style.ink : Style.faded)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private var resetButton: some View {
        let enabled = model.canResetEdit
        return Button(action: model.resetAllEdits) {
            Text("Reset")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(enabled ? Style.ink : Style.faded)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(minWidth: 50, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.42)
        .accessibilityLabel("Reset")
        .accessibilityIdentifier("bokki.filter.reset")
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
                    .font(.system(size: size, weight: .regular))
                    .foregroundStyle(Style.faded)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Text(verbatim: compact)
                    .font(.system(size: size, weight: .regular))
                    .foregroundStyle(Style.faded)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .accessibilityLabel("Best for \(full)")
        }
    }
}
