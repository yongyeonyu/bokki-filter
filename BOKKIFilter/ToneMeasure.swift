@preconcurrency import AVFoundation
import CoreImage
import Foundation
import ImageIO

/// Reading a picture's `ToneMatch.Stats` for a batch: cheap, from a small copy of the picture, and always the same way, so the
/// stats of the open item in the editor and the stats of the same item in the batch are equal.
enum ToneMeasure {
    private static let context = CIContext(options: [.cacheIntermediates: false])
    /// The longest side of the small copy a photo is read as.
    static let photoSide = 256
    /// How many frames of a movie are measured, spread over its length.
    static let movieFrames = 5

    /// A photo from its file data, after the colour reference's correction. The small copy is decoded by ImageIO (no full-size
    /// decode) and turned upright. A picture with transparency is laid on white first, as an export does, so that the numbers
    /// are those of the saved picture. Nil when the data cannot be read.
    static func photo(data: Data, correction: FilterEngine.PreCorrection?) -> ToneMatch.Stats? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: photoSide,
              ] as CFDictionary) else { return nil }
        var image = CIImage(cgImage: small)
        switch small.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: break
        default: image = FilterEngine.flattenedOnWhite(image)
        }
        return ToneMatch.stats(of: correction?(image) ?? image, context: context)
    }

    /// The times of a movie's poster frames: the middles of equal parts of its length (one frame for a very short movie).
    static func frameTimes(duration: Double, count: Int = movieFrames) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [0] }
        let n = duration < 1 ? 1 : max(1, count)
        return (0..<n).map { duration * (Double($0) + 0.5) / Double(n) }
    }

    /// The same for a video track that starts at `start` on the movie's timeline (a movie whose picture begins after its sound).
    static func frameTimes(start: Double, duration: Double, count: Int = movieFrames) -> [Double] {
        let first = start.isFinite ? max(start, 0) : 0
        return frameTimes(duration: duration, count: count).map { first + $0 }
    }

    /// A movie from up to `movieFrames` poster frames spread over its picture, after the colour reference's correction and the Log
    /// conversion, averaged into one set of stats. Measured once per movie: the movie then gets one fixed adjustment.
    /// A Log conversion expects the frame's stored values read as Rec.709, so that is how the frames are read then.
    static func movie(url: URL, correction: FilterEngine.PreCorrection?, conversion: DLogConversion?) async -> ToneMatch.Stats? {
        let asset = AVURLAsset(url: url)
        // The frames are spread over the video track, not over the whole movie: the sound may start earlier or run longer.
        var start = 0.0
        var length = (try? await asset.load(.duration))?.seconds ?? .nan
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let range = try? await track.load(.timeRange), range.duration.seconds.isFinite, range.duration.seconds > 0 {
            start = range.start.seconds
            length = range.duration.seconds
        }
        guard length.isFinite else { return nil }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: photoSide, height: photoSide)
        let times = frameTimes(start: start, duration: length).map { CMTime(seconds: $0, preferredTimescale: 600) }
        // Under a conversion the frames are read as stored, not tone-mapped to SDR first (an HLG movie's would be darker).
        let stored = conversion == nil ? nil : await VideoFilter.storedSpace(asset)
        var found: [ToneMatch.Stats] = []
        for time in times {
            if Task.isCancelled { return nil }
            var image: CIImage
            if let stored {
                guard let frame = try? await VideoFilter.storedFrame(generator, at: time, space: stored) else { continue }
                image = frame
            } else {
                guard let frame = try? await generator.image(at: time).image else { continue }
                var options: [CIImageOption: Any] = [:]
                if conversion != nil, let space = DLogConversion.videoRec709 { options[.colorSpace] = space }
                image = CIImage(cgImage: frame, options: options)
            }
            image = correction?(image) ?? image
            image = conversion?.apply(to: image) ?? image
            if let stats = ToneMatch.stats(of: image, context: context) { found.append(stats) }
        }
        guard !found.isEmpty else { return nil }
        return ToneMatch.average(found, framesOfOneItem: true) ?? ToneMatch.Stats(logLuminance: 0, neutral: SIMD3(1, 1, 1), reliable: false)
    }
}

/// What has been measured for the items of a batch, so that nothing is measured twice (not by the pass that finds the batch
/// average and then again by the item's own export, nor by a second save of the same batch).
final class MatchStatsCache: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: ToneMatch.Stats] = [:]

    func stats(for key: String) -> ToneMatch.Stats? { lock.withLock { values[key] } }
    func store(_ stats: ToneMatch.Stats, for key: String) { lock.withLock { values[key] = stats } }
    var count: Int { lock.withLock { values.count } }
    func removeAll() { lock.withLock { values = [:] } }
}
