import CoreGraphics
import Foundation

/// The numbers the video export is tuned with, and the small decisions made from them. All pure, so they are tested without a movie.
enum VideoLimits {
    /// Frames rendering at once on a small picture. A13 reaches the encoder's own speed at this many and no further.
    static let framesInFlight = 3
    /// Above this many pixels (about 8.5 MP, just past 4K) only two frames are in flight; above `hugePixels`, one.
    static let largePixels = 8_500_000.0
    static let hugePixels = 16_000_000.0
    /// Frames between two progress reports.
    static let progressStep = 15
    /// What the hardware HEVC encoder is asked for at most when the source's own rate is kept.
    static let hevcBitrateCeiling = 200_000_000
    /// For a source that is not H.264 or HEVC (ProRes, for one), whose own rate says nothing about what HEVC needs.
    static let intermediateBitsPerPixel = 0.15
    /// A target file size is mostly video; a container's tables and the sound's packaging take about this share.
    static let containerOverheadFactor = 0.95
    /// A look that fails on more than `gradeFailureCount` frames fails the export; so does a failed share above
    /// `gradeFailureShare`, but only once there are `gradeShareMinimumFrames` frames to judge it by (a short clip would
    /// otherwise fail on one frame).
    static let gradeFailureShare = 0.01
    static let gradeFailureCount = 3
    static let gradeShareMinimumFrames = 100

    /// How many frames may render at once for a picture of `pixels`; never more than `requested`, never less than 1.
    static func inFlight(requested: Int = framesInFlight, pixels: Double) -> Int {
        let cap = pixels > hugePixels ? 1 : pixels > largePixels ? 2 : Int.max
        return max(1, min(requested, cap))
    }

    enum GradeVerdict: Equatable { case clean, warn, fail }

    /// What to do about frames the look could not be applied to.
    static func gradeVerdict(failed: Int, total: Int) -> GradeVerdict {
        guard failed > 0 else { return .clean }
        if failed > gradeFailureCount { return .fail }
        if total >= gradeShareMinimumFrames, Double(failed) / Double(total) > gradeFailureShare { return .fail }
        return .warn
    }
}

/// Counts the frames a look could not be applied to; the frame loop and the export read it.
final class GradeFailures: @unchecked Sendable {
    private let lock = NSLock()
    private var failed = 0
    var count: Int { lock.withLock { failed } }
    func record() { lock.withLock { failed += 1 } }
}
