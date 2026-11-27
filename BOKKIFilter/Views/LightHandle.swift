import SwiftUI

/// The place of the sun rays' or the lens flare's light on the photo (대표 2026-11-27): a touch or a drag anywhere on the
/// picture moves the light there.
struct LightHandle: View {
    let model: EditorModel
    let light: PlacedLight
    let point: CGPoint
    /// The picture's rectangle in the "bokki.split" space.
    let rect: CGRect
    /// Told of every touch, so the page-turning swipe leaves it alone.
    let touched: () -> Void

    /// A touch the system takes away never reports its end; this goes back by itself.
    @GestureState private var touching = false

    var body: some View {
        ZStack {
            Color.clear
                .frame(width: rect.width, height: rect.height)
                .contentShape(Rectangle())
                .highPriorityGesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .named("bokki.split"))
                        .updating($touching) { _, state, _ in state = true }
                        .onChanged { value in
                            touched()
                            model.pressChanged(false)
                            if !model.dragging { model.dragging = true }
                            model.moveLight(to: EditorModel.picturePoint(at: value.location, in: rect))
                        }
                        .onEnded { _ in touched() }
                )
                .position(x: rect.midX, y: rect.midY)
                .accessibilityHidden(true)
            marker
                .position(x: rect.minX + rect.width * point.x, y: rect.minY + rect.height * point.y)
        }
        .onChange(of: touching) { if !touching { model.dragging = false } }
    }

    private var marker: some View {
        ZStack {
            Circle().stroke(.white, lineWidth: 2).frame(width: 34, height: 34)
            Circle().fill(.white).frame(width: 6, height: 6)
        }
        .shadow(color: .black.opacity(0.6), radius: 2)
        .frame(width: 44, height: 44)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(light == .flare ? "Flare position" : "Sun rays position")
        .accessibilityValue(Self.spoken(point))
        .accessibilityAction(named: "Move left") { move(-Self.step, 0) }
        .accessibilityAction(named: "Move right") { move(Self.step, 0) }
        .accessibilityAction(named: "Move up") { move(0, -Self.step) }
        .accessibilityAction(named: "Move down") { move(0, Self.step) }
        .accessibilityIdentifier("bokki.filter.light.\(light.rawValue).handle")
    }

    private static let step = 0.05

    private func move(_ x: Double, _ y: Double) { model.moveLight(to: CGPoint(x: point.x + x, y: point.y + y)) }

    static func spoken(_ point: CGPoint) -> String {
        "\(Int((point.x * 100).rounded())) percent across, \(Int((point.y * 100).rounded())) percent down"
    }
}
