import CoreImage
import Foundation
import Vision

/// The blur a movie is drawn with, read by the frame handler on every frame and changed from the screen at any time (the same
/// way `SplitPosition` is): a slider moves the value, a paused movie is asked to draw its frame again, and nothing is rebuilt.
final class VideoBlur: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LayerBlur?
    private var storedEnhance: MovieEnhance?
    /// Used for all of one movie's frames, so the sequence stays in order; the next movie gets its own (`startMovie`).
    private var matte = PersonMatte(quality: .fast)

    /// What the movie is drawn with (already the movie's kinds), nil or empty for none.
    var layers: LayerBlur? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }

    /// The movie's low light, noise and colour (2026-12-01), drawn before the look; nil or empty for none.
    var enhance: MovieEnhance? {
        get { lock.withLock { storedEnhance } }
        set { lock.withLock { storedEnhance = newValue.flatMap { $0.isEmpty ? nil : $0 } } }
    }

    /// Whether anything is drawn on the frames: a blur or an enhancement.
    var isActive: Bool {
        lock.withLock { !(stored?.isEmpty ?? true) || storedEnhance != nil }
    }

    /// `image` with the enhancement now set, before the look; unchanged when there is none.
    func enhanced(_ image: CIImage) -> CIImage {
        guard let enhance = lock.withLock({ storedEnhance }) else { return image }
        return enhance.apply(to: image)
    }

    /// Another movie is being opened: nothing found in the last one (the people kept from its last frame) is used on it.
    func startMovie() {
        lock.withLock { matte = PersonMatte(quality: .fast) }
    }

    /// `image` with the blur now set; unchanged when there is none.
    func apply(to image: CIImage, canvas: CGRect) -> CIImage {
        let (blur, matte) = lock.withLock { (stored, self.matte) }
        guard let blur, !blur.isEmpty else { return image }
        return VideoBlur.draw(blur, on: image, canvas: canvas, matte: matte)
    }

    static func draw(_ blur: LayerBlur, on image: CIImage, canvas: CGRect, matte: PersonMatte) -> CIImage {
        let keep = blur.separatesPeople ? matte.matte(for: image, canvas: canvas) : nil
        return blur.apply(to: image, canvas: canvas, keep: keep)
    }

    /// A frame as the file stores it (an export's), drawn on as it is seen: turned upright by the track's `transform`, handed
    /// to `drawing`, and turned back. The preview's frames are upright, so faces, a Motion angle, the Hexagon cells and the
    /// person matte come out in the saved movie as they were shown.
    static func upright(_ image: CIImage, turned transform: CGAffineTransform, drawing: (CIImage) -> CIImage) -> CIImage {
        let extent = image.extent
        let turn = uprightTurn(transform)
        guard !turn.isIdentity, !extent.isInfinite else { return drawing(image) }
        let turned = image.transformed(by: turn)
        let origin = turned.extent.origin
        return drawing(turned.transformed(by: CGAffineTransform(translationX: -origin.x, y: -origin.y)))
            .transformed(by: CGAffineTransform(translationX: origin.x, y: origin.y))
            .transformed(by: turn.inverted())
            .cropped(to: extent)
    }

    /// The quarter turn or mirror of a track's `transform` (y downwards) as Core Image (y upwards) applies it, without its
    /// move or any scale; identity for anything else.
    static func uprightTurn(_ transform: CGAffineTransform) -> CGAffineTransform {
        func sign(_ value: CGFloat) -> CGFloat { value > 0.001 ? 1 : value < -0.001 ? -1 : 0 }
        let a = sign(transform.a), b = sign(transform.b), c = sign(transform.c), d = sign(transform.d)
        let straight = a != 0 && d != 0 && b == 0 && c == 0
        let quarter = a == 0 && d == 0 && b != 0 && c != 0
        guard straight || quarter else { return .identity }
        return CGAffineTransform(a: a, b: b == 0 ? 0 : -b, c: c == 0 ? 0 : -c, d: d, tx: 0, ty: 0)
    }
}

/// The people in a frame, white on black over the frame, found by Vision (`VNGeneratePersonSegmentationRequest`). A movie
/// is handed over frame by frame in order, so one sequence handler keeps the result steady from frame to frame. A frame it cannot
/// read keeps the last matte (before any, nothing is kept) and is counted, so an export can say so.
final class PersonMatte: @unchecked Sendable {
    private let lock = NSLock()
    private let handler = VNSequenceRequestHandler()
    private let request = VNGeneratePersonSegmentationRequest()
    private var last: CIImage?
    private var failed = 0
    /// How many frames Vision gave no matte for.
    var failedFrames: Int { lock.withLock { failed } }
    /// The frame is looked at this small: the people's outline does not need more, and a 4K frame would cost a lot.
    static let side: CGFloat = 512

    init(quality: VNGeneratePersonSegmentationRequest.QualityLevel) {
        request.qualityLevel = quality
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    func matte(for image: CIImage, canvas: CGRect) -> CIImage? {
        guard !canvas.isInfinite, canvas.width > 0, canvas.height > 0, !image.extent.isInfinite else { return nil }
        lock.lock(); defer { lock.unlock() }
        let scale = min(1, Self.side / max(canvas.width, canvas.height))
        let small = image.cropped(to: canvas)
            .transformed(by: CGAffineTransform(translationX: -canvas.minX, y: -canvas.minY))
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        do {
            try handler.perform([request], on: small)
            if let buffer = request.results?.first?.pixelBuffer {
                last = Self.fit(CIImage(cvPixelBuffer: buffer, options: [.colorSpace: NSNull()]), to: canvas)
            } else {
                failed += 1
            }
        } catch {
            failed += 1
            // Keep what was found before.
            #if DEBUG
            print("PersonMatte failed: \(error)")
            #endif
        }
        return last
    }

    /// What an export says about frames without a matte; nil when there were none.
    static func warning(failedFrames: Int) -> String? {
        failedFrames > 0 ? "People could not be separated in \(failedFrames) frame\(failedFrames == 1 ? "" : "s")." : nil
    }

    /// The matte stretched over `canvas`, its edge softened a little so the join is not a stair.
    static func fit(_ matte: CIImage, to canvas: CGRect) -> CIImage {
        let extent = matte.extent
        guard extent.width > 0, extent.height > 0 else { return matte }
        let stretched = matte
            .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
            .transformed(by: CGAffineTransform(scaleX: canvas.width / extent.width, y: canvas.height / extent.height))
            .transformed(by: CGAffineTransform(translationX: canvas.minX, y: canvas.minY))
        let sigma = Double(min(canvas.width, canvas.height)) * 0.004
        return stretched.clampedToExtent().applyingGaussianBlur(sigma: max(0.5, sigma)).cropped(to: canvas)
    }
}
