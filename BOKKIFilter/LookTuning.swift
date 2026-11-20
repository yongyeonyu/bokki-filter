import CameraLUTRender
import SwiftUI

/// Six sliders for the Custom look or an imported one, with the graphs above them so they can be watched.
/// The picture stays visible behind the sheet.
struct LookTuning: View {
    let look: FilterLook
    let scopes: LookScopes?
    let ink: Color
    let tint: Color
    let onChange: () -> Void
    let onRemove: () -> Void
    /// The colour editor (PRO): the custom slot and a named custom look also get the curve, the colour chart and every other field.
    var full = false
    /// How the picture is like now, for the automatic first guess; nil when there is no picture.
    var measure: (() async -> CustomRecipe.Measure?)?
    /// A bundled look: the first change makes a custom look of it (given back here), and that one takes every change after.
    var onFork: ((CameraLUTRecipe) -> FilterLook?)?
    @State private var forked: FilterLook?
    /// The look the changes go to: the fork once there is one.
    private var editing: FilterLook { forked ?? look }
    @Environment(\.dismiss) private var dismiss
    @State private var recipe = CameraLUTRecipe()
    /// The colour editor only: vignette, glows, paper, local tone and the drawing style.
    @State private var finish = UserFinish()
    @State private var settle: Task<Void, Never>?
    @State private var confirmingRemoval = false
    /// The look was removed: closing the sheet must not write its recipe back.
    @State private var removed = false
    /// The content's own height: the sheet opens exactly this tall (or full height when it is taller), and scrolls if cut short.
    @State private var contentHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var labelWidth = 74.0
    @ScaledMetric(relativeTo: .caption) private var valueWidth = 36.0

    private var detent: PresentationDetent { contentHeight > 0 ? .height(contentHeight + 74) : .medium }

    /// A cube brought in from a file: the six sliders only.
    private var isImported: Bool { onFork == nil && look.id != CameraLUTRecipe.customIdentifier && !UserLooks.isNamedCustom(look.id) }
    /// Still the bundled look itself: nothing is written until the first change.
    private var isUntouchedBundled: Bool { onFork != nil && forked == nil }

    /// The picture as the changes make it, shown above the controls (beside them on a wide screen).
    var preview: AnyView?

    var body: some View {
        if let preview {
            GeometryReader { proxy in
                let wide = proxy.size.width > proxy.size.height && proxy.size.width > 700
                VStack(spacing: 0) {
                    topBar.padding(.horizontal, 20)
                    if wide {
                        HStack(spacing: 0) {
                            preview.frame(maxWidth: .infinity, maxHeight: .infinity).padding(12)
                            controls.frame(width: min(480, proxy.size.width * 0.45))
                        }
                    } else {
                        preview
                            .frame(maxWidth: .infinity)
                            .frame(height: Self.previewHeight(total: proxy.size.height))
                            .padding(.horizontal, 12)
                            .padding(.bottom, 6)
                        controls
                    }
                }
            }
            .background { ZStack { Color.white; Style.paper }.ignoresSafeArea() }
            .tint(tint)
            .foregroundStyle(ink)
        } else {
            ScrollView { VStack(spacing: 0) { topBar.padding(.horizontal, 20).padding(.top, 6); content } }
                .scrollBounceBehavior(.basedOnSize)
                .presentationDetents([detent, .large])
                .presentationBackgroundInteraction(.enabled(upThrough: detent))
                .presentationDragIndicator(.visible)
        }
    }

    /// How tall the picture is on a tall screen: about two fifths, never less than 180 points.
    static func previewHeight(total: CGFloat) -> CGFloat {
        max(180, (total * 0.42).rounded())
    }

    /// The controls under (or beside) the picture: they scroll, the picture stays.
    private var controls: some View {
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.visible)
            .accessibilityIdentifier("bokki.filter.color.controls")
    }

    private var topBar: some View {
            HStack {
                Button { reset() } label: {
                    Text("Reset").contentShape(MinimumHitShape())
                }
                    .disabled(recipe.isIdentity && finish.isEmpty)
                if isImported {
                    Button(role: .destructive) { confirmingRemoval = true } label: {
                        Text("Remove").contentShape(MinimumHitShape())
                    }
                        .padding(.leading, 12)
                }
                if full {
                    Button { Task { await auto() } } label: { Text("Auto").contentShape(MinimumHitShape()) }
                        .padding(.leading, 12)
                        .accessibilityIdentifier("bokki.filter.color.auto")
                }
                Spacer()
                Button { dismiss() } label: { Text("Done").contentShape(MinimumHitShape()) }.fontWeight(.semibold)
            }
            .font(.system(.subheadline, design: .rounded))
            .frame(minHeight: 44)
            .tint(tint)
            .foregroundStyle(ink)
    }

    private var content: some View {
        VStack(spacing: 8) {
            if onFork != nil {
                // Which look the changes are going to, so the new look in Yours is no surprise.
                Text(forked.map { "Changes are kept in \($0.name), in Yours." } ?? "Editing \(look.name). Your changes become a new look.")
                    .font(.system(.caption, design: .rounded))
                    .foregroundStyle(ink.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("bokki.filter.color.target")
            }
            LookScopesView(scopes: scopes, ink: ink)
            if full {
                CurveEditor(scopes: scopes, recipe: $recipe, ink: ink, tint: tint) { changed() }
                ColorChart(scopes: scopes, recipe: $recipe, ink: ink, tint: tint) { changed() }
            }
            VStack(spacing: 2) {
                row("Saturation", \.baseChroma, UserLooks.Tuning.saturation, neutral: 1)
                row("Contrast", \.contrast, UserLooks.Tuning.contrast, neutral: 0)
                row("Warmth", \.warmth, UserLooks.Tuning.warmth, neutral: 0)
                row("Tint", \.tint, UserLooks.Tuning.tint, neutral: 0)
                row("Shadows", \.shadows, UserLooks.Tuning.shadows, neutral: 0)
                row("Highlights", \.highlights, UserLooks.Tuning.highlights, neutral: 0)
            }
            if full {
                FinishControls(finish: Binding(get: { finish }, set: { value in update { _ in } finishing: { $0 = value } }))
                AdvancedColor(recipe: $recipe) { changed() }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .tint(tint)
        .foregroundStyle(ink)
        .onAppear {
            recipe = onFork != nil ? UserLooks.startingRecipe(for: look)
                : UserLooks.sanitized(CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe(), for: look.id)
            if full { finish = UserFinish.starting(for: look) }
        }
        .onDisappear {
            settle?.cancel()
            if !removed { save(persisting: true) }
        }
        .confirmationDialog("Remove \(look.name)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                removed = true
                settle?.cancel()
                dismiss()
                onRemove()
            }
        }
    }

    /// An edit made by the curve, the chart or a field: the same path as a slider.
    private func changed() { update { _ in } }

    private func auto() async {
        guard let measured = await measure?() else { return }
        update { $0 = CustomRecipe.automatic(for: measured, from: $0) }
    }

    /// Back to where editing began: the chosen look's own recipe and finish, or nothing.
    private func reset() {
        update { $0 = onFork != nil ? UserLooks.startingRecipe(for: look) : CameraLUTRecipe(replacesCube: !isImported) }
            finishing: { $0 = onFork != nil ? UserFinish.starting(for: look) : UserFinish() }
    }

    private func save(persisting: Bool) {
        guard !isUntouchedBundled else { return }
        UserLooks.saveRecipe(recipe.isIdentity ? nil : recipe, forIdentifier: editing.id, persisting: persisting)
        if full { UserLooks.saveFinish(finish, forIdentifier: editing.id, persisting: persisting) }
    }

    private func update(_ change: (inout CameraLUTRecipe) -> Void, finishing: (inout UserFinish) -> Void = { _ in }) {
        let before = (recipe, finish)
        change(&recipe)
        finishing(&finish)
        if isUntouchedBundled {
            guard recipe != before.0 || finish != before.1, let made = onFork?(recipe) else {
                (recipe, finish) = before
                return
            }
            forked = made
        }
        // The look and graphs follow at once; writing to disk waits for the slider to pause.
        save(persisting: false)
        onChange()
        settle?.cancel()
        settle = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !Task.isCancelled { save(persisting: true) }
        }
    }

    private func row(_ title: String, _ path: WritableKeyPath<CameraLUTRecipe, Double>,
                     _ range: ClosedRange<Double>, neutral: Double) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(.footnote, design: .rounded))
                .frame(width: labelWidth, alignment: .leading)
            Slider(value: Binding(get: { recipe[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } }), in: range)
                .accessibilityLabel(title)
            Text(verbatim: String(format: "%+.0f", (recipe[keyPath: path] - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(.caption, design: .monospaced))
                .frame(width: valueWidth, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}
