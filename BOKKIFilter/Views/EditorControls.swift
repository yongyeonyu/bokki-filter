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
    @State private var part = EditorModel.CutoutPart.inside
    @ScaledMetric(relativeTo: .title) private var nameSize = 30.0
    @ScaledMetric(relativeTo: .caption) private var factsSize = 12.0
    @ScaledMetric(relativeTo: .caption) private var chipSize = 12.0
    @ScaledMetric(relativeTo: .caption) private var chipHeight = 26.0

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            sign
            chips
        }
    }

    /// Next to the facts: the correction's switch, and the offer to take a chart in the picture as the reference.
    @ViewBuilder private var chips: some View {
        if (model.canCorrect && !model.comparing) || model.chartCandidate != nil {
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
        let selectedLook = model.selectedLook
        // The facts drop under the name when the row is too narrow for both.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                nameRow(selectedLook)
                Spacer(minLength: 0)
                facts
            }
            VStack(alignment: .leading, spacing: 0) {
                nameRow(selectedLook)
                facts
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Two looks from a cut-out: a swipe along the name shows the other part's look.
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            guard model.hasTwoCutoutLooks, abs(value.translation.width) > abs(value.translation.height) else { return }
            part = part == .inside ? .outside : .inside
        })
        .accessibilityAction(named: "Show the other part's look") {
            if model.hasTwoCutoutLooks { part = part == .inside ? .outside : .inside }
        }
    }

    private var facts: some View {
        Text(verbatim: model.batch.isEmpty ? model.facts : EditorModel.batchFactsLine(groupTitle: model.batchGroupTitle, count: model.batch.count))
            .font(Style.mono(factsSize))
            .foregroundStyle(Style.faded)
            .lineLimit(1)
    }

    /// Which look the name shows when a cut-out gives the Selected part and the background a look each: swipe the name to see the other.
    private var shownPart: EditorModel.CutoutPart { model.hasTwoCutoutLooks ? part : .inside }

    private func nameRow(_ mainLook: FilterLook?) -> some View {
        let selectedLook = shownPart == .outside ? model.cutoutLook(.outside) : mainLook
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            if model.hasTwoCutoutLooks, !model.comparing {
                Text(shownPart == .inside ? "Selected" : "Background")
                    .font(.system(size: chipSize, weight: .semibold, design: .rounded))
                    .foregroundStyle(Style.rose)
                    .accessibilityIdentifier("bokki.filter.part")
            }
            Text(model.comparing ? "As it came" : (selectedLook?.name ?? ""))
                .font(.system(size: nameSize, weight: .bold, design: .rounded))
                .foregroundStyle(Style.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if !model.comparing, let flag = selectedLook.flatMap({ CameraLUTPresets.flag(forIdentifier: $0.id) }) {
                Text(flag).font(.system(size: nameSize * 2 / 3))
            }
            if !model.comparing, let selectedLook, ProLooks.isPro(selectedLook) { ProBadge(size: 10) }
            if !model.comparing, let selectedLook { signIcons(selectedLook) }
            if !model.comparing, model.photo != nil, model.selectedLook.map({ !model.isColorEditable($0) }) ?? true {
                Button { model.openColorEditor() } label: {
                    Image(systemName: "paintpalette")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: 44, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Edit colours")
                .accessibilityIdentifier("bokki.filter.color")
            }
            if !model.comparing, model.video == nil, model.photo != nil {
                Button { model.openCutout() } label: {
                    Image(systemName: "lasso")
                        .font(.system(size: 17))
                        .foregroundStyle(model.activeCutout == nil ? Style.ink : Style.rose)
                        .frame(minWidth: 44, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Cut out")
                .accessibilityIdentifier("bokki.filter.cutout")
                Button { model.openLight() } label: {
                    Image(systemName: model.light.isEmpty ? "sparkle" : "sparkles")
                        .font(.system(size: 17))
                        .foregroundStyle(model.light.isEmpty ? Style.ink : Style.rose)
                        .frame(minWidth: 44, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel("Light effects")
                .accessibilityIdentifier("bokki.filter.light")
            }
            if !model.comparing, selectedLook != nil, selectedLook?.id != plainLook.id {
                let kept = model.selectedFavorite != nil
                Button { model.toggleFavorite() } label: {
                    Image(systemName: kept ? "heart.fill" : "heart")
                        .font(.system(size: 17))
                        .foregroundStyle(kept ? Style.rose : Style.ink)
                        .frame(minWidth: 44, minHeight: 28)
                        .contentShape(MinimumHitShape())
                }
                .hoverEffect(.highlight)
                .accessibilityLabel(kept ? "Remove from favorites" : "Add to favorites")
                .accessibilityAddTraits(kept ? .isSelected : [])
                .accessibilityIdentifier("bokki.filter.favorite")
            }
            if !model.comparing, let selectedLook, CameraLUTRecipe.isUserEditable(selectedLook.id) {
                Button { model.tuning = selectedLook } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 17))
                        .foregroundStyle(Style.ink)
                        .frame(minWidth: 44, minHeight: 28)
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
            Slider(value: $model.strength, in: 1...10, step: 1, onEditingChanged: { model.dragging = $0 })
                .tint(Style.rose)
                .accessibilityLabel("Filter strength")
            Text(verbatim: "\(Int(model.strength))")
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
