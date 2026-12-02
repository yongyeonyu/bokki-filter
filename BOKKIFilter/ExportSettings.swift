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
        case source, upscale2x, px4096, px2048, px1080

        var pixels: CGFloat? {
            switch self {
            case .source, .upscale2x: nil
            case .px4096: 4096
            case .px2048: 2048
            case .px1080: 1080
            }
        }

        /// How many times larger the photo is made: 2 for "Upscale ×2" (PRO, 2026-12-01), 1 for every other size.
        var upscale: CGFloat { self == .upscale2x ? 2 : 1 }
    }

    var videoResolution = VideoResolution.source
    var videoSize = VideoSize.source
    var scaleMode = ScaleMode.fit
    var photoLongEdge = PhotoLongEdge.source
    /// "Match colors" for a batch: evens out exposure and white balance across the items before the look. A single item ignores it.
    var toneMatch = ToneMatch.Target.off
    /// A target size for a batch is for all the movies together (split by length), not for each one.
    var totalTarget = false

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
    var changesPixels: Bool { changesVideo || photoLongEdge != .source || matchesTone }

    /// Match colors is on. Whether an item really changes is decided per item, by its adjustment (`ToneMatch.Adjustment.isIdentity`).
    var matchesTone: Bool { toneMatch != .off }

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

    /// The nearest even whole number, at least 2.
    static func nearestEven(_ value: CGFloat) -> CGFloat { max(2, 2 * (value / 2).rounded()) }
    /// The even whole number at or below `value`, at least 0.
    static func evenDown(_ value: CGFloat) -> CGFloat { max(0, 2 * (value / 2).rounded(.down)) }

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
            // Even sizes and offsets keep the 4:2:0 chroma samples off the bar edge (no colour fringe).
            let w = min(Self.evenDown(output.width), Self.nearestEven(source.width * s))
            let h = min(Self.evenDown(output.height), Self.nearestEven(source.height * s))
            return CGAffineTransform(a: w / source.width, b: 0, c: 0, d: h / source.height,
                                     tx: Self.evenDown((output.width - w) / 2), ty: Self.evenDown((output.height - h) / 2))
        case .fill:
            let s = max(rx, ry)
            let w = max(output.width, (source.width * s - 1e-6).rounded(.up)), h = max(output.height, (source.height * s - 1e-6).rounded(.up))
            return CGAffineTransform(a: w / source.width, b: 0, c: 0, d: h / source.height,
                                     tx: -((w - output.width) / 2).rounded(.down), ty: -((h - output.height) / 2).rounded(.down))
        }
    }

    // MARK: Data rate

    /// The video rate that makes a file of `megabytes` over `duration` seconds with `audioBitrate` of sound, before the bounds.
    static func targetRate(megabytes: Double, duration: Double, audioBitrate: Double) -> Double {
        megabytes * 8_000_000 / duration * VideoLimits.containerOverheadFactor - audioBitrate
    }

    /// Whether a target size leaves the video its lowest rate once the sound is paid for. False: the target cannot be met.
    func targetIsReachable(duration: Double, audioBitrate: Double) -> Bool {
        guard case .targetMegabytes(let megabytes) = videoSize else { return true }
        guard megabytes.isFinite, megabytes > 0, duration > 0, duration.isFinite else { return true }
        return Self.targetRate(megabytes: megabytes, duration: duration, audioBitrate: audioBitrate) >= Double(Self.bitrateRange.lowerBound)
    }

    /// The video bit rate of the output, in bits per second.
    /// - Parameters:
    ///   - sourceSize, outputSize: pixel sizes in any one orientation.
    ///   - sourceBitrate: the source's video data rate; 0 or less when the file does not say.
    ///   - audioBitrate: what the carried sound uses, taken off a target size.
    ///   - sourceIsDelivery: the source is H.264 or HEVC, so its rate is a fair guide; otherwise the rate comes from bits per pixel.
    func videoBitrate(sourceSize: CGSize, outputSize: CGSize, sourceBitrate: Double, frameRate: Double,
                      duration: Double, audioBitrate: Double = 0, sourceIsDelivery: Bool = true) -> Int {
        let outPixels = max(1, outputSize.width * outputSize.height)
        let sourcePixels = max(1, sourceSize.width * sourceSize.height)
        let fps = min(max(frameRate > 0 ? frameRate : 30, 1), 120)
        func clamped(_ value: Double) -> Int {
            // Bounded as a number first: a rate that is not a real number or is astronomically large never reaches `Int(_:)`.
            let low = Double(Self.bitrateRange.lowerBound), high = Double(Self.bitrateRange.upperBound)
            return Int((value.isNaN ? low : min(max(value, low), high)).rounded())
        }
        switch videoSize {
        case .source:
            guard sourceIsDelivery else { return clamped(outPixels * fps * VideoLimits.intermediateBitsPerPixel) }
            // Less than a bit a second is not a rate the file really has (it would round to 0, which the writer refuses).
            guard sourceBitrate >= 1, sourceBitrate.isFinite else { return clamped(outPixels * fps * Self.fallbackBitsPerPixel) }
            // The source's own rate is kept, even above the usual bounds, up to what the encoder takes.
            if outPixels == sourcePixels { return Int(min(sourceBitrate, Double(VideoLimits.hevcBitrateCeiling)).rounded()) }
            return clamped(sourceBitrate * outPixels / sourcePixels)
        case .low, .mid, .high:
            return clamped(outPixels * fps * (videoSize.bitsPerPixel ?? Self.fallbackBitsPerPixel))
        case .targetMegabytes(let megabytes):
            guard megabytes.isFinite, megabytes > 0, duration > 0, duration.isFinite else {
                return clamped(outPixels * fps * (VideoSize.mid.bitsPerPixel ?? Self.fallbackBitsPerPixel))
            }
            return clamped(Self.targetRate(megabytes: megabytes, duration: duration, audioBitrate: audioBitrate))
        }
    }

    /// A batch's total target size, in megabytes, taken by a movie of `duration` seconds out of `totalDuration` seconds of movies.
    /// The shares of all the movies add up to the total.
    static func share(ofTarget megabytes: Double, duration: Double, totalDuration: Double) -> Double {
        guard megabytes.isFinite, megabytes > 0 else { return megabytes }
        guard duration.isFinite, duration > 0, totalDuration.isFinite, totalDuration > 0 else { return megabytes }
        return megabytes * min(1, duration / totalDuration)
    }

    /// These settings for one movie of a batch whose movies add up to `totalDuration` seconds: with "total for all videos"
    /// on and a target size, the target becomes this movie's share of it.
    func sharingTarget(duration: Double, totalDuration: Double) -> ExportSettings {
        guard totalTarget, case .targetMegabytes(let megabytes) = videoSize else { return self }
        var copy = self
        copy.videoSize = .targetMegabytes(Self.share(ofTarget: megabytes, duration: duration, totalDuration: totalDuration))
        return copy
    }

    // MARK: Photos

    /// The pixel size of a photo after the long edge is set; a photo is never enlarged.
    func photoOutputSize(for source: CGSize) -> CGSize {
        if photoLongEdge == .upscale2x { return Upscale.size(of: source, factor: Upscale.factor(for: source, wanted: 2)) }
        guard let edge = photoLongEdge.pixels, source.width > 0, source.height > 0 else { return source }
        let long = max(source.width, source.height)
        guard long > edge else { return source }
        let scale = edge / long
        return CGSize(width: max(1, (source.width * scale).rounded()), height: max(1, (source.height * scale).rounded()))
    }
}

extension ExportSettings {
    /// Settings saved by an earlier version have fewer keys: every key is optional, and a missing one keeps its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        videoResolution = try values.decodeIfPresent(VideoResolution.self, forKey: .videoResolution) ?? videoResolution
        videoSize = try values.decodeIfPresent(VideoSize.self, forKey: .videoSize) ?? videoSize
        scaleMode = try values.decodeIfPresent(ScaleMode.self, forKey: .scaleMode) ?? scaleMode
        photoLongEdge = try values.decodeIfPresent(PhotoLongEdge.self, forKey: .photoLongEdge) ?? photoLongEdge
        toneMatch = try values.decodeIfPresent(ToneMatch.Target.self, forKey: .toneMatch) ?? toneMatch
        totalTarget = try values.decodeIfPresent(Bool.self, forKey: .totalTarget) ?? totalTarget
    }
}
