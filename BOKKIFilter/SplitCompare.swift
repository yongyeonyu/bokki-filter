import CoreImage
import Foundation

/// Where the split line is, shared with the video frame handler, which runs off the main actor.
final class SplitPosition: @unchecked Sendable {
    private let lock = NSLock()
    private var storedFraction: Double
    private var storedOn = true

    /// The line starts in the middle: the left half shows the original, the right half the look.
    init(fraction: Double = SplitCompare.start) {
        storedFraction = SplitCompare.clamped(fraction)
    }

    /// 0...1 across the picture's width, clamped.
    var fraction: Double {
        get { lock.lock(); defer { lock.unlock() }; return storedFraction }
        set { lock.lock(); defer { lock.unlock() }; storedFraction = SplitCompare.clamped(newValue) }
    }

    var isOn: Bool {
        get { lock.lock(); defer { lock.unlock() }; return storedOn }
        set { lock.lock(); defer { lock.unlock() }; storedOn = newValue }
    }
}

/// The before/after split: pure geometry and the per-frame composite.
enum SplitCompare {
    /// A round button in a top corner of the picture area takes 44 pt.
    static let cornerButton: CGFloat = 44
    /// The picture's top left holds two of them side by side: Save project and Close (`PictureSurface`).
    static let leadingButtons: CGFloat = cornerButton * 2

    /// Where the "Before" and "After" badges are centred over a picture at `rect` in an area of `bounds`: in the picture's top
    /// corners, but when the picture reaches the area's top (a wide, short area such as an iPhone Duo spread) a badge that
    /// would sit under a corner button moves in beside it. Where there is no room beside them (a narrow area), both badges
    /// stay in the picture's corners and step down below the buttons instead.
    static func captionCenters(rect: CGRect, bounds: CGSize) -> (before: CGPoint, after: CGPoint) {
        let before = CGPoint(x: rect.minX + 36, y: rect.minY + 18)
        let after = CGPoint(x: rect.maxX - 32, y: rect.minY + 18)
        guard rect.minY < cornerButton + 4 else { return (before, after) }
        let beside = (before: CGPoint(x: max(before.x, leadingButtons + 4 + 30), y: before.y),
                      after: CGPoint(x: min(after.x, bounds.width - cornerButton - 4 - 28), y: after.y))
        if beside.before.x + 30 <= beside.after.x - 28, beside.before.x - 30 >= rect.minX, beside.after.x + 28 <= rect.maxX {
            return beside
        }
        let below = cornerButton + 4 + 18
        return (CGPoint(x: before.x, y: below), CGPoint(x: after.x, y: below))
    }

    /// Where the line starts (and returns to when the picture is closed): across the middle.
    static let start = 0.5

    /// The line goes the whole way, edge to edge.
    static func clamped(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0 }
        return min(1, max(0, fraction))
    }

    /// The part that shows the original: from the left edge to the line, whole pixels.
    static func leftRect(fraction: Double, in extent: CGRect) -> CGRect {
        let width = (extent.width * clamped(fraction)).rounded()
        return CGRect(x: extent.minX, y: extent.minY, width: width, height: extent.height)
    }

    /// Original on the left of the line, graded on the right; both images share `extent`. Used per video frame.
    static func composite(original: CIImage, graded: CIImage, fraction: Double, extent: CGRect) -> CIImage {
        // At either edge one side is all there is.
        if clamped(fraction) <= 0 { return graded.cropped(to: extent) }
        if clamped(fraction) >= 1 { return original.cropped(to: extent) }
        let left = leftRect(fraction: fraction, in: extent)
        let right = CGRect(x: left.maxX, y: extent.minY, width: extent.width - left.width, height: extent.height)
        return graded.cropped(to: right)
            .composited(over: original.cropped(to: left))
            .cropped(to: extent)
    }

    /// Where the handle sits for a line at `lineX` in an area `width` wide. The line itself goes edge to edge, but the round
    /// handle (a 44 pt touch area) stops half a touch away from the area's sides, so a line moved to the very edge can still be
    /// taken back, and the touch is not the system's swipe from the screen edge.
    static func handleX(lineX: CGFloat, width: CGFloat) -> CGFloat {
        let inset = cornerButton / 2
        guard lineX.isFinite, width > 2 * inset else { return width / 2 }
        return min(width - inset, max(inset, lineX))
    }

    /// The line's position for a touch at `x` in a picture `width` wide.
    static func fraction(forDragAt x: CGFloat, width: CGFloat) -> Double {
        guard width > 0 else { return 0 }
        return clamped(Double(x / width))
    }

    /// For accessibility increment and decrement.
    static func step(_ fraction: Double, by delta: Double) -> Double {
        clamped(fraction + delta)
    }

    /// Where a picture of `content` size sits when it is fitted inside `bounds`, centred.
    static func fittedRect(content: CGSize, in bounds: CGSize) -> CGRect {
        guard content.width > 0, content.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }
        let scale = min(bounds.width / content.width, bounds.height / content.height)
        let size = CGSize(width: content.width * scale, height: content.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
}

/// Folds many redraw asks into one at a time: while a redraw runs, the next ask is only remembered, and when the running one
/// finishes a single further redraw covers all of them.
struct RedrawGate {
    private var running = false
    private var queued = false

    /// True when the caller starts the redraw now; false when one is running and this ask waits for it.
    mutating func request() -> Bool {
        if running { queued = true; return false }
        running = true
        return true
    }

    /// The running redraw ended. True when asks came in meanwhile: the caller redraws once more (the gate stays busy).
    mutating func finished() -> Bool {
        if queued { queued = false; return true }
        running = false
        return false
    }
}
