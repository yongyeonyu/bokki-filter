import SwiftUI
import UIKit

/// How far the cut-out picture is zoomed and where it sits. `scale` 1 is the whole picture fitted; `center` is the picture's
/// centre in the view (nil: fitted in the middle). The picture never leaves a gap at an edge it could cover.
struct CanvasZoom: Equatable {
    var scale: CGFloat = 1
    var center: CGPoint?

    static let range: ClosedRange<CGFloat> = 1...8

    /// Where the picture is drawn, given where it sits when fitted and the view's size.
    func shown(_ fitted: CGRect, in bounds: CGSize) -> CGRect {
        let size = CGSize(width: fitted.width * scale, height: fitted.height * scale)
        let wanted = center ?? CGPoint(x: fitted.midX, y: fitted.midY)
        func clamp(_ value: CGFloat, length: CGFloat, view: CGFloat, fittedMid: CGFloat) -> CGFloat {
            guard length > view else { return fittedMid }
            return min(length / 2, max(view - length / 2, value))
        }
        let c = CGPoint(x: clamp(wanted.x, length: size.width, view: bounds.width, fittedMid: fitted.midX),
                        y: clamp(wanted.y, length: size.height, view: bounds.height, fittedMid: fitted.midY))
        return CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Two fingers: `factor` is how much they spread since the last call, `anchor` the point between them, `moved` how far that
    /// point travelled. The point under the fingers stays under them.
    mutating func pinch(by factor: CGFloat, at anchor: CGPoint, moved: CGSize, fitted: CGRect, bounds: CGSize) {
        guard factor.isFinite, factor > 0 else { return }
        let now = shown(fitted, in: bounds)
        let next = min(Self.range.upperBound, max(Self.range.lowerBound, scale * factor))
        let f = next / scale
        scale = next
        guard next > 1.001 else { scale = 1; center = nil; return }
        let c = CGPoint(x: anchor.x + (now.midX - anchor.x) * f + moved.width, y: anchor.y + (now.midY - anchor.y) * f + moved.height)
        center = c
        // Keep the stored centre where it was actually drawn, so a later pinch starts from what is on screen.
        let drawn = shown(fitted, in: bounds)
        center = CGPoint(x: drawn.midX, y: drawn.midY)
    }

    /// A point in the view as 0...1 across the picture (top left first), held inside the picture.
    static func normalized(_ point: CGPoint, in rect: CGRect) -> CGPoint {
        guard rect.width > 0, rect.height > 0 else { return .zero }
        return CGPoint(x: min(1, max(0, (point.x - rect.minX) / rect.width)), y: min(1, max(0, (point.y - rect.minY) / rect.height)))
    }
}

/// The touches on the cut-out picture, from UIKit so one finger and two can be told apart: one finger taps or draws, two pinch
/// and move the picture. A drawing that a second finger interrupts is cancelled (so it can be taken back).
struct CutoutTouchSurface: UIViewRepresentable {
    enum Phase { case began, changed, ended, cancelled }
    var onTap: (CGPoint) -> Void
    var onDraw: (Phase, CGPoint) -> Void
    var onPinch: (_ factor: CGFloat, _ anchor: CGPoint, _ moved: CGSize) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let coordinator = context.coordinator
        let tap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.tapped(_:)))
        let draw = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.drew(_:)))
        draw.maximumNumberOfTouches = 1
        let pinch = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.pinched(_:)))
        pinch.delegate = coordinator
        draw.delegate = coordinator
        coordinator.draw = draw
        [tap, draw, pinch].forEach(view.addGestureRecognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.surface = self }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var surface: CutoutTouchSurface?
        weak var draw: UIPanGestureRecognizer?
        private var drawing = false
        private var lastScale: CGFloat = 1
        private var lastAnchor = CGPoint.zero

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, let view = gesture.view else { return }
            surface?.onTap(gesture.location(in: view))
        }

        @objc func drew(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let point = gesture.location(in: view)
            switch gesture.state {
            case .began:
                drawing = true
                // The pan starts a few points after the finger went down: begin where it went down.
                let moved = gesture.translation(in: view)
                surface?.onDraw(.began, CGPoint(x: point.x - moved.x, y: point.y - moved.y))
                surface?.onDraw(.changed, point)
            case .changed: if drawing { surface?.onDraw(.changed, point) }
            case .ended: if drawing { drawing = false; surface?.onDraw(.ended, point) }
            case .cancelled, .failed: if drawing { drawing = false; surface?.onDraw(.cancelled, point) }
            default: break
            }
        }

        @objc func pinched(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let anchor = gesture.location(in: view)
            switch gesture.state {
            case .began:
                // A second finger: whatever the first was drawing is not a drawing.
                if let draw, drawing { draw.isEnabled = false; draw.isEnabled = true }
                lastScale = gesture.scale
                lastAnchor = anchor
            case .changed:
                guard gesture.numberOfTouches >= 2 else { lastScale = gesture.scale; lastAnchor = anchor; return }
                surface?.onPinch(gesture.scale / lastScale, anchor, CGSize(width: anchor.x - lastAnchor.x, height: anchor.y - lastAnchor.y))
                lastScale = gesture.scale
                lastAnchor = anchor
            default: break
            }
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            (gesture is UIPinchGestureRecognizer) != (other is UIPinchGestureRecognizer)
        }
    }
}
