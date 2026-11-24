import CoreImage
import Foundation
import Vision

/// The blur a movie is drawn with, read by the frame handler on every frame and changed from the screen at any time (the same
/// way `SplitPosition` is): a slider moves the value, a paused movie is asked to draw its frame again, and nothing is rebuilt.
final class VideoBlur: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: LayerBlur?
    /// Found once for this movie and used for all its frames, so the sequence of frames stays in order.
    private let matte = PersonMatte(quality: .fast)

    /// What the movie is drawn with (already the movie's kinds), nil or empty for none.
    var layers: LayerBlur? {
        get { lock.lock(); defer { lock.unlock() }; return stored }
        set { lock.lock(); stored = newValue; lock.unlock() }
    }

    /// `image` with the blur now set; unchanged when there is none.
    func apply(to image: CIImage, canvas: CGRect) -> CIImage {
        guard let blur = layers, !blur.isEmpty else { return image }
        return VideoBlur.draw(blur, on: image, canvas: canvas, matte: matte)
    }

    static func draw(_ blur: LayerBlur, on image: CIImage, canvas: CGRect, matte: PersonMatte) -> CIImage {
        let keep = blur.separatesPeople ? matte.matte(for: image, canvas: canvas) : nil
        return blur.apply(to: image, canvas: canvas, keep: keep)
    }
}

/// The people in a frame, white on black over the frame, found by Vision (`VNGeneratePersonSegmentationRequest`). A movie
/// is handed over frame by frame in order, so one sequence handler keeps the result steady from frame to frame. A frame it cannot
/// read keeps the last matte; before any, nothing is kept.
final class PersonMatte: @unchecked Sendable {
    private let lock = NSLock()
    private let handler = VNSequenceRequestHandler()
    private let request = VNGeneratePersonSegmentationRequest()
    private var last: CIImage?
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
            }
        } catch {
            // Keep what was found before.
            #if DEBUG
            print("PersonMatte failed: \(error)")
            #endif
        }
        return last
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
