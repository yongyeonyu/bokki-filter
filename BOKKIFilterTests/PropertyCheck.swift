import CoreGraphics
import Foundation
import Testing

/// Seeded random inputs for property tests. The same seed gives the same cases on every run,
/// so a failure names its seed and case number and can be run again exactly.
struct Gen: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &self) }
    mutating func bool() -> Bool { Bool.random(using: &self) }
    mutating func pick<T>(_ items: [T]) -> T { items[int(0...(items.count - 1))] }

    /// Mostly ordinary values in `range`, sometimes its ends and sometimes values just outside it.
    mutating func double(_ range: ClosedRange<Double>) -> Double {
        switch int(0...9) {
        case 0: return range.lowerBound
        case 1: return range.upperBound
        case 2: return range.lowerBound - Double.random(in: 0...1, using: &self) * max(1, range.upperBound - range.lowerBound)
        case 3: return range.upperBound + Double.random(in: 0...1, using: &self) * max(1, range.upperBound - range.lowerBound)
        default: return Double.random(in: range, using: &self)
        }
    }

    /// Any double, including zero, negative zero, the infinities, NaN and the extremes.
    mutating func anyDouble() -> Double {
        switch int(0...12) {
        case 0: return 0
        case 1: return -0.0
        case 2: return .infinity
        case 3: return -.infinity
        case 4: return .nan
        case 5: return .greatestFiniteMagnitude
        case 6: return .leastNonzeroMagnitude
        case 7: return -.greatestFiniteMagnitude
        default: return Double.random(in: -1e6...1e6, using: &self)
        }
    }

    mutating func size(maxSide: Int = 12_000) -> CGSize {
        CGSize(width: int(0...maxSide), height: int(0...maxSide))
    }

    /// Text mixing letters, digits, spaces, path and control characters, combining marks, emoji and other scripts.
    mutating func text(maxLength: Int = 40) -> String {
        let pieces: [String] = ["a", "Z", "7", " ", "-", "_", ".", "..", "/", "\\", ":", "*", "?", "\"", "<", ">", "|",
                                "\n", "\t", "\u{0}", "\u{200B}", "\u{202E}", "\u{301}", "é", "e\u{301}", "한", "글",
                                "東京", "😀", "👨‍👩‍👧", "🇰🇷", "ß", "İ", "ﬁ", "~", "%", "#", "&", "'", "\u{FEFF}"]
        let length = int(0...maxLength)
        return (0..<length).map { _ in pick(pieces) }.joined()
    }
}

/// Runs `body` on `cases` seeded inputs and returns the first counterexample, described with its seed and case,
/// or nil when every case holds. `body` returns nil when the property holds and a description when it does not.
func counterexample(cases: Int = 2_000, seed: UInt64 = 0xB0CC_F11E,
                    _ body: (inout Gen) throws -> String?) rethrows -> String? {
    for index in 0..<cases {
        var gen = Gen(seed: seed &+ UInt64(index))
        if let failure = try body(&gen) { return "seed \(seed) case \(index): \(failure)" }
    }
    return nil
}
