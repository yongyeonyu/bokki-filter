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
    @Environment(\.dismiss) private var dismiss
    @State private var recipe = CameraLUTRecipe()
    @State private var settle: Task<Void, Never>?
    @State private var confirmingRemoval = false

    private var isImported: Bool { look.id != CameraLUTRecipe.customIdentifier }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button("Reset") { update { $0 = CameraLUTRecipe(replacesCube: !isImported) } }
                    .disabled(recipe.isIdentity)
                if isImported {
                    Button("Remove", role: .destructive) { confirmingRemoval = true }
                        .padding(.leading, 12)
                }
                Spacer()
                Button("Done") { dismiss() }.fontWeight(.semibold)
            }
            .font(.system(size: 15, design: .rounded))
            .frame(minHeight: 44)
            LookScopesView(scopes: scopes, ink: ink)
            VStack(spacing: 2) {
                row("Saturation", \.baseChroma, 0...2, neutral: 1)
                row("Contrast", \.contrast, -0.4...0.4, neutral: 0)
                row("Warmth", \.warmth, -0.04...0.04, neutral: 0)
                row("Tint", \.tint, -0.04...0.04, neutral: 0)
                row("Shadows", \.shadows, -0.1...0.1, neutral: 0)
                row("Highlights", \.highlights, -0.1...0.1, neutral: 0)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .tint(tint)
        .foregroundStyle(ink)
        .onAppear { recipe = CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe() }
        .onDisappear {
            settle?.cancel()
            save(persisting: true)
        }
        .confirmationDialog("Remove \(look.name)?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                dismiss()
                onRemove()
            }
        }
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
                .font(.system(size: 13, design: .rounded))
                .frame(width: 74, alignment: .leading)
            Slider(value: Binding(get: { recipe[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } }), in: range)
                .accessibilityLabel(title)
            Text(verbatim: String(format: "%+.0f", (recipe[keyPath: path] - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 36, alignment: .trailing)
        }
        .frame(height: 34)
    }
}
