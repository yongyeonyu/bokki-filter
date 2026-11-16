import CoreGraphics
import Foundation

/// What a saved file is made of. Every default means "exactly like the source": same size, same data rate.
/// Everything here is arithmetic, so it can be tested without a movie.
///
/// The bit-rate and size maths is ported from BOKKI Encoder's `TaptionOutputResolutionPreset`, `TaptionOutputSizePreset`
/// and `resolvedTargetBitrate` (without its "optimization profile" multipliers).
struct ExportSettings: Sendable, Equatable, Codable {
    enum VideoResolution: String, Sendable, Equatable, Codable, CaseIterable {
        case source, uhd4K, qhd1440, fhd1080, hd720, sd480

        /// The landscape frame of the preset; `nil` for the source's own.
        var frame: CGSize? {
            switch self {
            case .source: nil
            case .uhd4K: CGSize(width: 3840, height: 2160)
            case .qhd1440: CGSize(width: 2560, height: 1440)
            case .fhd1080: CGSize(width: 1920, height: 1080)
            case .hd720: CGSize(width: 1280, height: 720)
            case .sd480: CGSize(width: 854, height: 480)
            }
        }
    }

    enum VideoSize: Sendable, Equatable, Codable {
        /// Keeps the source's data rate (scaled by the pixel count when the size changes).
        case source
        case low
        case mid
        case high
        /// The file should come out about this big, in megabytes of 1,000,000 bytes.
        case targetMegabytes(Double)

        var bitsPerPixel: Double? {
            switch self {
            case .source, .targetMegabytes: nil
            case .low: 0.045
            case .mid: 0.075
            case .high: 0.115
            }
        }
    }

    /// What happens when the preset's frame has another shape than the source.
    enum ScaleMode: String, Sendable, Equatable, Codable, CaseIterable {
        /// The whole picture, with black bars.
        case fit
        /// The frame filled, the overflow cropped from the centre.
        case fill
        /// The picture pulled to the frame's shape.
        case stretch
    }

    enum PhotoLongEdge: String, Sendable, Equatable, Codable, CaseIterable {
        case source, px4096, px2048, px1080

        var pixels: CGFloat? {
            switch self {
            case .source: nil
            case .px4096: 4096
            case .px2048: 2048
            case .px1080: 1080
            }
        }
    }

    var videoResolution = VideoResolution.source
    var videoSize = VideoSize.source
    var scaleMode = ScaleMode.fit
    var photoLongEdge = PhotoLongEdge.source

    /// Bit rate bounds of a resolved rate, as the original app had them.
    static let bitrateRange = 300_000...120_000_000
    /// Used when the file does not say what its data rate is.
    static let fallbackBitsPerPixel = 0.115
    /// Two shapes closer than this are the same shape (1918x1080 against 1920x1080).
    static let aspectTolerance = 0.01

    // MARK: What changes

    /// Whether the picture of a movie is made again: another size or another data rate.
    var changesVideo: Bool { videoResolution != .source || videoSize != .source }

    /// Whether any picture, still or moving, comes out different from its source.
    var changesPixels: Bool { changesVideo || photoLongEdge != .source }

    // MARK: Video size

    /// Whether a transform turns the frame a quarter turn (a portrait movie is stored as landscape pixels).
    static func isQuarterTurn(_ transform: CGAffineTransform) -> Bool { abs(transform.b) > 0.5 }

    /// The size of the stored frames of the output, in the orientation they are stored in. The preset is turned to the
    /// orientation the movie is played in; a preset that is not smaller than the source gives the source back.
    func outputSize(source: CGSize, transform: CGAffineTransform = .identity) -> CGSize {
        let turned = Self.isQuarterTurn(transform)
        let shown = turned ? CGSize(width: source.height, height: source.width) : source
        guard let frame = videoResolution.frame, shown.width > 0, shown.height > 0 else { return source }
        let target = shown.height > shown.width ? CGSize(width: frame.height, height: frame.width) : frame
        guard target.width * target.height < shown.width * shown.height else { return source }
        let even = CGSize(width: Self.even(target.width), height: Self.even(target.height))
        return turned ? CGSize(width: even.height, height: even.width) : even
    }

    /// Whether the preset's frame holds more pixels than a movie of `source` (in the orientation it is played in), so
    /// choosing it would enlarge the picture. "Same as source" never does.
    func upscales(_ resolution: VideoResolution, source: CGSize) -> Bool {
        guard let frame = resolution.frame, source.width > 0, source.height > 0 else { return false }
        return frame.width * frame.height > source.width * source.height + 1
    }

    /// Whether the chosen resolution's frame has another shape than a movie of `source`, so that fit, fill or stretch matter.
    func reshapes(source: CGSize) -> Bool {
        guard let frame = videoResolution.frame, source.width > 0, source.height > 0 else { return false }
        let target = source.height > source.width ? CGSize(width: frame.height, height: frame.width) : frame
        return abs(source.width / source.height - target.width / target.height) > Self.aspectTolerance
    }

    private static func even(_ value: CGFloat) -> CGFloat {
        let rounded = max(2, Int(value.rounded()))
        return CGFloat(rounded.isMultiple(of: 2) ? rounded : rounded - 1)
    }

    private func mode(from source: CGSize, to output: CGSize) -> ScaleMode {
        guard source.width > 0, source.height > 0, output.width > 0, output.height > 0 else { return .stretch }
        let different = abs(source.width / source.height - output.width / output.height) > Self.aspectTolerance
        return different ? scaleMode : .stretch
    }

    /// Whether the output has bars: fit into a frame of another shape.
    func letterboxes(from source: CGSize, to output: CGSize) -> Bool {
        source != output && mode(from: source, to: output) == .fit
    }

    /// Where the source frame lands in the output frame, in pixels with the origin at the bottom left, as a scale and a
    /// move. Sizes are whole pixels, so no edge is blended with a bar.
    func scaleTransform(from source: CGSize, to output: CGSize) -> CGAffineTransform {
        guard source != output, source.width > 0, source.height > 0, output.width > 0, output.height > 0 else { return .identity }
        let rx = output.width / source.width, ry = output.height / source.height
        switch mode(from: source, to: output) {
        case .stretch:
            return CGAffineTransform(scaleX: rx, y: ry)
        case .fit:
            let s = min(rx, ry)
            let w = max(1, (source.width * s).rounded()), h = max(1, (source.height * s).rounded())
            return CGAffineTransform(a: w / source.width, b: 0, c: 0, d: h / source.height,
                                     tx: ((output.width - w) / 2).rounded(.down), ty: ((output.height - h) / 2).rounded(.down))
        case .fill:
            let s = max(rx, ry)
            let w = max(output.width, (source.width * s - 1e-6).rounded(.up)), h = max(output.height, (source.height * s - 1e-6).rounded(.up))
            return CGAffineTransform(a: w / source.width, b: 0, c: 0, d: h / source.height,
                                     tx: -((w - output.width) / 2).rounded(.down), ty: -((h - output.height) / 2).rounded(.down))
        }
    }

    // MARK: Data rate

    /// The video bit rate of the output, in bits per second.
    /// - Parameters:
    ///   - sourceSize, outputSize: pixel sizes in any one orientation.
    ///   - sourceBitrate: the source's video data rate; 0 or less when the file does not say.
    ///   - audioBitrate: what the carried sound uses, taken off a target size.
    func videoBitrate(sourceSize: CGSize, outputSize: CGSize, sourceBitrate: Double, frameRate: Double,
                      duration: Double, audioBitrate: Double = 0) -> Int {
        let outPixels = max(1, outputSize.width * outputSize.height)
        let sourcePixels = max(1, sourceSize.width * sourceSize.height)
        let fps = min(max(frameRate > 0 ? frameRate : 30, 1), 120)
        func clamped(_ value: Double) -> Int {
            min(max(Int(value.rounded()), Self.bitrateRange.lowerBound), Self.bitrateRange.upperBound)
        }
        switch videoSize {
        case .source:
            guard sourceBitrate > 0 else { return clamped(outPixels * fps * Self.fallbackBitsPerPixel) }
            // The source's own rate is kept as it is, even above the bounds.
            if outPixels == sourcePixels { return Int(sourceBitrate.rounded()) }
            return clamped(sourceBitrate * outPixels / sourcePixels)
        case .low, .mid, .high:
            return clamped(outPixels * fps * (videoSize.bitsPerPixel ?? Self.fallbackBitsPerPixel))
        case .targetMegabytes(let megabytes):
            guard duration > 0, duration.isFinite, megabytes > 0 else {
                return clamped(outPixels * fps * (VideoSize.mid.bitsPerPixel ?? Self.fallbackBitsPerPixel))
            }
            return clamped(megabytes * 8_000_000 / duration - audioBitrate)
        }
    }

    // MARK: Photos

    /// The pixel size of a photo after the long edge is set; a photo is never enlarged.
    func photoOutputSize(for source: CGSize) -> CGSize {
        guard let edge = photoLongEdge.pixels, source.width > 0, source.height > 0 else { return source }
        let long = max(source.width, source.height)
        guard long > edge else { return source }
        let scale = edge / long
        return CGSize(width: max(1, (source.width * scale).rounded()), height: max(1, (source.height * scale).rounded()))
    }
}
