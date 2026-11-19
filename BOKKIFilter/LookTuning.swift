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
    /// Keeps the recipe under a name as a look of its own.
    var onSaveAs: ((String, CameraLUTRecipe) -> Void)?
    @State private var naming = false
    @State private var newName = ""
    @Environment(\.dismiss) private var dismiss
    @State private var recipe = CameraLUTRecipe()
    @State private var settle: Task<Void, Never>?
    @State private var confirmingRemoval = false
    /// The look was removed: closing the sheet must not write its recipe back.
    @State private var removed = false
    /// The content's own height: the sheet opens exactly this tall (or full height when it is taller), and scrolls if cut short.
    @State private var contentHeight: CGFloat = 0
    @ScaledMetric(relativeTo: .footnote) private var labelWidth = 74.0
    @ScaledMetric(relativeTo: .caption) private var valueWidth = 36.0

    private var detent: PresentationDetent { contentHeight > 0 ? .height(contentHeight + 24) : .medium }

    /// A cube brought in from a file: the six sliders only.
    private var isImported: Bool { look.id != CameraLUTRecipe.customIdentifier && !UserLooks.isNamedCustom(look.id) }

    var body: some View {
        ScrollView { content }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([detent, .large])
            .presentationBackgroundInteraction(.enabled(upThrough: detent))
            .presentationDragIndicator(.visible)
    }

    private var content: some View {
        VStack(spacing: 8) {
            HStack {
                Button { update { $0 = CameraLUTRecipe(replacesCube: !isImported) } } label: {
                    Text("Reset").contentShape(MinimumHitShape())
                }
                    .disabled(recipe.isIdentity)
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
                    Button { newName = ""; naming = true } label: { Text("Save as…").contentShape(MinimumHitShape()) }
                        .padding(.leading, 12)
                        .disabled(recipe.isIdentity)
                        .accessibilityIdentifier("bokki.filter.color.save")
                }
                Spacer()
                Button { dismiss() } label: { Text("Done").contentShape(MinimumHitShape()) }.fontWeight(.semibold)
            }
            .font(.system(.subheadline, design: .rounded))
            .frame(minHeight: 44)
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
            if full { AdvancedColor(recipe: $recipe) { changed() } }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .frame(maxWidth: 640)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        .tint(tint)
        .foregroundStyle(ink)
        .onAppear { recipe = UserLooks.sanitized(CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe(), for: look.id) }
        .onDisappear {
            settle?.cancel()
            if !removed { save(persisting: true) }
        }
        .alert("Name this look", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") { onSaveAs?(newName, recipe); dismiss() }
            Button("Cancel", role: .cancel) {}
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

    private func save(persisting: Bool) {
        UserLooks.saveRecipe(recipe.isIdentity ? nil : recipe, forIdentifier: look.id, persisting: persisting)
    }

    private func update(_ change: (inout CameraLUTRecipe) -> Void) {
        change(&recipe)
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
