import CoreMedia
import Foundation

/// The part of a movie that is saved (대표 2026-12-01, Meitu free features): from `start` to `end`, in seconds of the movie's
/// own time. A trim that keeps the whole movie is no trim (`clamped` gives nil), so an untouched movie still goes out as it is.
struct MovieTrim: Equatable, Codable, Sendable {
    var start: Double
    var end: Double

    /// The shortest part that can be kept: a handle stops this far from the other.
    static let minimumLength = 0.5
    /// Closer than this to the movie's own ends counts as the end itself (a frame or so).
    static let edgeSlack = 0.02

    var length: Double { max(0, end - start) }

    /// `start` and `end` brought inside a movie of `duration` seconds, at least `minimumLength` apart (a movie shorter than
    /// that keeps all of itself). Nil when it keeps the whole movie, or the duration is not a real length.
    static func clamped(start: Double, end: Double, duration: Double) -> MovieTrim? {
        guard duration.isFinite, duration > 0 else { return nil }
        guard duration > minimumLength else { return nil }
        var s = start.isFinite ? min(max(start, 0), duration) : 0
        var e = end.isFinite ? min(max(end, 0), duration) : duration
        if e < s { swap(&s, &e) }
        if e - s < minimumLength {
            // Keep the handle that did not move where it is, and push the other out; at an end, push back the other way.
            e = min(duration, s + minimumLength)
            s = max(0, e - minimumLength)
        }
        if s <= edgeSlack { s = 0 }
        if e >= duration - edgeSlack { e = duration }
        return s == 0 && e == duration ? nil : MovieTrim(start: s, end: e)
    }

    /// One handle moved to `time`: the other stays, and the result is clamped as above.
    static func moving(_ handle: Handle, to time: Double, from current: MovieTrim?, duration: Double) -> MovieTrim? {
        let now = current ?? MovieTrim(start: 0, end: duration)
        switch handle {
        case .start: return clamped(start: min(time, now.end - minimumLength), end: now.end, duration: duration)
        case .end: return clamped(start: now.start, end: max(time, now.start + minimumLength), duration: duration)
        }
    }

    enum Handle: Sendable { case start, end }

    /// The time range the reader and the writer take, in `timescale` (600 when the file says none).
    func timeRange(timescale: CMTimeScale) -> CMTimeRange {
        let scale = timescale > 0 ? timescale : 600
        let from = CMTime(seconds: start, preferredTimescale: scale)
        return CMTimeRange(start: from, end: CMTime(seconds: end, preferredTimescale: scale))
    }

    /// A share (0…1) of the strip for a time, and back: the handles are drawn and dragged in shares of the movie.
    static func fraction(of time: Double, duration: Double) -> Double {
        guard duration > 0, time.isFinite else { return 0 }
        return min(1, max(0, time / duration))
    }

    static func time(at fraction: Double, duration: Double) -> Double {
        guard duration > 0, fraction.isFinite else { return 0 }
        return min(1, max(0, fraction)) * duration
    }

    /// "0:08.4": minutes, seconds and tenths (hours when there are any: "1:02:08.4").
    static func timeText(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, seconds) : 0
        let tenths = Int((value * 10).rounded())
        let whole = tenths / 10, tenth = tenths % 10
        let hours = whole / 3600, minutes = (whole % 3600) / 60, secs = whole % 60
        return hours > 0 ? String(format: "%d:%02d:%02d.%d", hours, minutes, secs, tenth)
                         : String(format: "%d:%02d.%d", minutes, secs, tenth)
    }

    /// The line under the strip: "Keeps 0:08.4 of 0:21.0".
    static func keepsText(_ trim: MovieTrim?, duration: Double) -> String {
        "Keeps \(timeText(trim?.length ?? duration)) of \(timeText(duration))"
    }
}
