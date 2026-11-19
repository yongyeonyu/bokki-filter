import CameraLUTRender
import SwiftUI

/// The curve of the grey ramp as the look makes it, with three handles on it: the dark end, the contrast and the light end.
/// A drag changes the recipe's own `shadows`, `contrast` and `highlights`, so the curve drawn is always the real one.
struct CurveEditor: View {
    let scopes: LookScopes?
    @Binding var recipe: CameraLUTRecipe
    let ink: Color
    let tint: Color
    let onChange: () -> Void
    /// The value a handle had when it was taken, so the drag measures from there.
    @State private var taken: [Int: Double] = [:]
    private let height: CGFloat = 150

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                Canvas { context, size in draw(&context, size) }
                ForEach(Array(CustomRecipe.Handle.allCases.enumerated()), id: \.offset) { index, handle in
                    knob(handle, index: index, size: size)
                }
            }
        }
        .frame(height: height)
        .background(Color.white.opacity(0.7), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("bokki.filter.curve")
    }

    private func y(at position: Double, in size: CGSize) -> CGFloat {
        guard let values = scopes?.curves[1], values.count > 1 else { return size.height * (1 - position) }
        let i = min(values.count - 1, max(0, Int((position * Double(values.count - 1)).rounded())))
        return size.height * (1 - CGFloat(values[i]))
    }

    private func draw(_ context: inout GraphicsContext, _ size: CGSize) {
        var straight = Path()
        straight.move(to: CGPoint(x: 0, y: size.height))
        straight.addLine(to: CGPoint(x: size.width, y: 0))
        context.stroke(straight, with: .color(ink.opacity(0.16)), lineWidth: 1)
        guard let values = scopes?.curves[1], values.count > 1 else { return }
        var path = Path()
        for (i, value) in values.enumerated() {
            let point = CGPoint(x: size.width * CGFloat(i) / CGFloat(values.count - 1), y: size.height * (1 - CGFloat(value)))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(ink), lineWidth: 2)
    }

    private func knob(_ handle: CustomRecipe.Handle, index: Int, size: CGSize) -> some View {
        let name: String = switch handle { case .shadows: "Shadows"; case .contrast: "Contrast"; case .highlights: "Highlights" }
        return Circle()
            .fill(tint)
            .overlay(Circle().stroke(.white, lineWidth: 2))
            .frame(width: 22, height: 22)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .position(x: size.width * handle.position, y: y(at: handle.position, in: size))
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let start = taken[index] ?? CustomRecipe.value(of: handle, in: recipe)
                    taken[index] = start
                    CustomRecipe.dragged(handle, from: start, delta: -value.translation.height / size.height, in: &recipe)
                    onChange()
                }
                .onEnded { _ in taken[index] = nil })
            .accessibilityLabel(name)
            .accessibilityValue("\(Int((CustomRecipe.value(of: handle, in: recipe) / handle.range.upperBound * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                let step = handle.range.upperBound * 0.1
                var next = recipe
                CustomRecipe.dragged(handle, from: CustomRecipe.value(of: handle, in: recipe),
                                     delta: (direction == .increment ? step : -step) / handle.reach, in: &next)
                recipe = next
                onChange()
            }
            .accessibilityIdentifier("bokki.filter.curve.\(name.lowercased())")
    }
}

/// The colour chart: the spectrum with six ranges. Choose one, then turn its hue, saturation and lightness.
struct ColorChart: View {
    let scopes: LookScopes?
    @Binding var recipe: CameraLUTRecipe
    let ink: Color
    let tint: Color
    let onChange: () -> Void
    @State private var chosen = 0

    private static let swatches: [Color] = [
        Color(hue: 0.0, saturation: 0.8, brightness: 0.95), Color(hue: 0.14, saturation: 0.85, brightness: 0.95),
        Color(hue: 0.33, saturation: 0.75, brightness: 0.8), Color(hue: 0.5, saturation: 0.7, brightness: 0.9),
        Color(hue: 0.62, saturation: 0.75, brightness: 0.95), Color(hue: 0.85, saturation: 0.7, brightness: 0.9),
    ]

    var body: some View {
        let change = CustomRecipe.change(in: recipe, range: chosen)
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(CustomRecipe.ranges.indices, id: \.self) { index in
                    let edited = !CustomRecipe.change(in: recipe, range: index).isNeutral
                    Button { chosen = index } label: {
                        Circle().fill(Self.swatches[index])
                            .frame(width: 26, height: 26)
                            .overlay(Circle().stroke(chosen == index ? ink : .white, lineWidth: chosen == index ? 3 : 2))
                            .overlay(alignment: .topTrailing) { if edited { Circle().fill(ink).frame(width: 8, height: 8) } }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(CustomRecipe.ranges[index].name)
                    .accessibilityAddTraits(chosen == index ? .isSelected : [])
                    .accessibilityIdentifier("bokki.filter.chart.range.\(index)")
                }
            }
            row("Hue", value: change.hueShift, range: -90...90, neutral: 0, id: "hue") { $0.hueShift = $1 }
            row("Saturation", value: change.chroma, range: 0...3, neutral: 1, id: "saturation") { $0.chroma = $1 }
            row("Lightness", value: change.lightness, range: -0.3...0.3, neutral: 0, id: "lightness") { $0.lightness = $1 }
        }
    }

    private func row(_ title: String, value: Double, range: ClosedRange<Double>, neutral: Double, id: String,
                     set: @escaping (inout CustomRecipe.Change, Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 80, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { new in
                var next = CustomRecipe.change(in: recipe, range: chosen)
                set(&next, new)
                CustomRecipe.setChange(next, range: chosen, in: &recipe)
                onChange()
            }), in: range)
            .accessibilityLabel("\(CustomRecipe.ranges[chosen].name) \(title.lowercased())")
            .accessibilityIdentifier("bokki.filter.chart.\(id)")
            Text(verbatim: String(format: "%+.0f", (value - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}

/// Everything else the recipe can do: the dark and light ends' colour, twists, the pull toward a few hues, density, flip, skin.
struct AdvancedColor: View {
    @Binding var recipe: CameraLUTRecipe
    let onChange: () -> Void

    var body: some View {
        DisclosureGroup("More") {
            VStack(spacing: 2) {
                row("Dark warmth", \.shadowWarmth, -0.08...0.08, 0)
                row("Light warmth", \.highlightWarmth, -0.08...0.08, 0)
                row("Dark tint", \.shadowTint, -0.08...0.08, 0)
                row("Light tint", \.highlightTint, -0.08...0.08, 0)
                row("Hue by light", \.lightnessTwist, -120...120, 0)
                row("Hue by colour", \.chromaTwist, -300...300, 0)
                row("Hue pull", \.attractorStrength, 0...1, 0)
                row("Hue points", \.attractors, 0...12, 0, step: 1)
                row("Pull at", \.attractorHue, 0...360, 0)
                row("Density", \.chromaDensity, 0...1.5, 0)
                row("Flip light", \.lightnessFlip, 0...1, 0)
                row("Skin care", \.skinProtection, 0...1, 0)
                row("Exposure", \.exposure, -1.5...1.5, 0)
            }
        }
        .font(.system(.subheadline, design: .rounded))
        .accessibilityIdentifier("bokki.filter.advanced")
    }

    private func row(_ title: String, _ path: WritableKeyPath<CameraLUTRecipe, Double>, _ range: ClosedRange<Double>, _ neutral: Double,
                     step: Double? = nil) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(.footnote, design: .rounded)).frame(width: 96, alignment: .leading)
            Slider(value: Binding(get: { recipe[keyPath: path] }, set: { value in recipe[keyPath: path] = value; onChange() }), in: range)
                .accessibilityLabel(title)
            Text(verbatim: String(format: "%+.0f", (recipe[keyPath: path] - neutral) / (range.upperBound - range.lowerBound) * 200))
                .font(.system(.caption, design: .monospaced)).frame(width: 36, alignment: .trailing)
        }
        .frame(minHeight: 36)
    }
}
