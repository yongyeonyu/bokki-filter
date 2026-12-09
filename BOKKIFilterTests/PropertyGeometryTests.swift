import CameraLUTRender
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import Testing
import simd
@testable import BOKKIFilter

/// Seeded property tests for on-screen geometry (the compare line, a fitted picture, its badges, light placement), colour maths
/// (Match colors, the colour reference, the chart, the Log conversions, the watermark's ink) and the parsing of untrusted file
/// metadata. Each property runs on a few hundred to a few thousand seeded inputs; a failure names its seed and case.
struct PropertyGeometryTests {
    // MARK: Compare line

    /// The split line is always on the picture: `clamped`, `fraction(forDragAt:width:)`, `step` and `SplitPosition` give a finite
    /// value in 0...1 for any input, NaN, the infinities and a zero or negative width included (a NaN line once drew nothing).
    @Test func theSplitLineStaysOnThePicture() {
        let found = counterexample(cases: 4_000) { g in
            let a = g.anyDouble(), b = g.anyDouble(), width = g.bool() ? g.anyDouble() : g.double(0...2_000)
            let position = SplitPosition(fraction: a)
            position.fraction = b
            let values = [SplitCompare.clamped(a), SplitCompare.fraction(forDragAt: CGFloat(a), width: CGFloat(width)),
                          SplitCompare.step(a, by: b), position.fraction]
            let bad = values.first { !$0.isFinite || $0 < 0 || $0 > 1 }
            return bad.map { "a \(a) b \(b) width \(width) -> \($0)" }
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The line follows the finger: on a picture of positive width a drag further right never puts the line further left, and a
    /// touch on the picture puts the line exactly under it.
    @Test func theSplitLineFollowsTheFinger() {
        let found = counterexample { g in
            let width = g.within(1...5_000)
            let x1 = g.double(0...width), x2 = x1 + g.within(0...width)
            let f1 = SplitCompare.fraction(forDragAt: CGFloat(x1), width: CGFloat(width))
            let f2 = SplitCompare.fraction(forDragAt: CGFloat(x2), width: CGFloat(width))
            guard f1 <= f2 else { return "width \(width) x \(x1) -> \(f1), x \(x2) -> \(f2)" }
            if (0...width).contains(x1), abs(f1 * width - x1) > 1e-9 * max(1, width) { return "width \(width) x \(x1) -> \(f1)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The original's part is whole pixels from the left edge, never wider than the picture, and the per-frame composite keeps
    /// the frame's extent for any line position (a NaN or infinite fraction included).
    @Test func theSplitCompositeKeepsTheFrame() {
        let original = CIImage(color: .red), graded = CIImage(color: .blue)
        let found = counterexample(cases: 1_000) { g in
            let extent = CGRect(x: g.int(-1_000...1_000), y: g.int(-1_000...1_000), width: g.int(1...4_000), height: g.int(1...4_000))
            let fraction = g.bool() ? g.anyDouble() : g.double(0...1)
            let left = SplitCompare.leftRect(fraction: fraction, in: extent)
            guard left.minX == extent.minX, left.minY == extent.minY, left.height == extent.height, left.width >= 0,
                  left.width <= extent.width, left.width == left.width.rounded() else { return "extent \(extent) fraction \(fraction) -> \(left)" }
            let out = SplitCompare.composite(original: original.cropped(to: extent), graded: graded.cropped(to: extent),
                                             fraction: fraction, extent: extent)
            return out.extent == extent ? nil : "extent \(extent) fraction \(fraction) -> composite \(out.extent)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A fitted picture lies inside its area, keeps its shape, is centred and fills one side; a zero, negative or NaN size gives
    /// `.zero` (the view then falls back to the whole area) and never NaN.
    @Test func aFittedPictureFitsCentredAndKeepsItsShape() {
        let found = counterexample(cases: 4_000) { g in
            let content = g.bool() ? g.size() : CGSize(width: g.finiteOrNaN(), height: g.finiteOrNaN())
            let bounds = g.bool() ? g.size(maxSide: 3_000) : CGSize(width: g.finiteOrNaN(), height: g.finiteOrNaN())
            let rect = SplitCompare.fittedRect(content: content, in: bounds)
            let describe = "content \(content) bounds \(bounds) -> \(rect)"
            guard content.width > 0, content.height > 0, bounds.width > 0, bounds.height > 0 else {
                return rect == .zero ? nil : describe
            }
            let values = [rect.minX, rect.minY, rect.width, rect.height]
            guard values.allSatisfy(\.isFinite) else { return describe }
            let eps = 1e-9 * max(bounds.width, bounds.height, 1)
            guard rect.minX >= -eps, rect.minY >= -eps, rect.maxX <= bounds.width + eps, rect.maxY <= bounds.height + eps else { return "outside: " + describe }
            guard abs(rect.midX - bounds.width / 2) <= eps, abs(rect.midY - bounds.height / 2) <= eps else { return "off centre: " + describe }
            guard abs(rect.width * content.height - rect.height * content.width) <= 1e-9 * rect.width * content.height + eps else { return "shape: " + describe }
            guard abs(rect.width - bounds.width) <= eps || abs(rect.height - bounds.height) <= eps else { return "fills neither side: " + describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The "Before" and "After" badges (about 60 and 56 pt wide) stay on the area, in their order, and out from under the 44 pt
    /// corner buttons when the picture reaches the top (the iPhone Duo spread fix): beside them where there is room, below
    /// them where there is not, for any picture at least 160 pt wide on an area at least 160 pt wide.
    @Test func theBadgesStayClearOfTheButtonsAndInOrder() {
        let found = counterexample { g in
            let bounds = CGSize(width: g.int(160...3_000), height: g.int(200...3_000))
            let content = CGSize(width: g.int(1...12_000), height: g.int(1...12_000))
            let rect = SplitCompare.fittedRect(content: content, in: bounds)
            guard rect.width >= 160 else { return nil }
            let c = SplitCompare.captionCenters(rect: rect, bounds: bounds)
            let describe = "bounds \(bounds) rect \(rect) -> before \(c.before) after \(c.after)"
            guard c.before.x - 30 >= 0, c.after.x + 28 <= bounds.width, c.before.x + 30 <= c.after.x - 28 else { return describe }
            guard c.before.x - 30 >= rect.minX, c.after.x + 28 <= rect.maxX else { return "off the picture: " + describe }
            guard c.before.y == c.after.y else { return "not level: " + describe }
            let belowButtons = c.before.y - 18 >= SplitCompare.cornerButton + 4
            if rect.minY < SplitCompare.cornerButton + 4, !belowButtons,
               c.before.x - 30 < SplitCompare.leadingButtons || c.after.x + 28 > bounds.width - SplitCompare.cornerButton {
                return "under a button: " + describe
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Many redraw asks fold into one at a time: a redraw starts only when none runs, every ask is covered by a redraw that
    /// starts after it, and there are never more redraws than asks.
    @Test func redrawAsksFoldIntoOneAtATime() {
        let found = counterexample(cases: 1_000) { g in
            var gate = RedrawGate()
            var running = false, uncovered = 0, asks = 0, starts = 0
            var log: [String] = []
            for _ in 0..<g.int(1...40) {
                if !running || g.bool() {
                    asks += 1; uncovered += 1; log.append("ask")
                    let starts1 = gate.request()
                    if starts1 { guard !running else { return "started twice: \(log)" }; running = true; uncovered = 0; starts += 1 }
                    else if !running { return "refused with nothing running: \(log)" }
                } else {
                    log.append("end")
                    if gate.finished() { uncovered = 0; starts += 1 } else { running = false }
                }
            }
            while running { if gate.finished() { uncovered = 0; starts += 1 } else { running = false } }
            guard uncovered == 0 else { return "\(uncovered) asks never redrawn: \(log)" }
            return starts <= asks ? nil : "\(starts) redraws for \(asks) asks: \(log)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Light placement

    /// A place on the screen is always a point of the picture: inside the unit square and finite for any finite or infinite
    /// touch and any rect, and the middle for an empty rect. A touch on the picture maps back to itself.
    @Test func aTouchIsAlwaysAPointOfThePicture() {
        let found = counterexample(cases: 4_000) { g in
            let location = CGPoint(x: g.noNaN(), y: g.noNaN())
            let rect = CGRect(x: g.double(-2_000...2_000), y: g.double(-2_000...2_000), width: g.finiteOrNaN(), height: g.finiteOrNaN())
            let p = EditorModel.picturePoint(at: location, in: rect)
            let describe = "location \(location) rect \(rect) -> \(p)"
            guard p.x.isFinite, p.y.isFinite, (0...1).contains(p.x), (0...1).contains(p.y) else { return describe }
            if !(rect.width > 0 && rect.height > 0) { return p == CGPoint(x: 0.5, y: 0.5) ? nil : describe }
            if rect.contains(location) {
                let back = CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
                if abs(back.x - location.x) > 1e-6 * max(1, rect.width) || abs(back.y - location.y) > 1e-6 * max(1, rect.height) {
                    return "round trip: " + describe
                }
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A hand-placed flare's light (the 2026-11-27 fix for flares on dark places): finite and not negative for any patch, NaN
    /// and infinities included; a dim place is a white light; a bright one keeps its own colour and strength; its strongest
    /// channel is the patch's peak or 1, whichever is more.
    @Test func aHandPlacedLightIsFiniteWhiteWhenDimAndOwnWhenBright() {
        let found = counterexample(cases: 4_000) { g in
            let raw = g.bool() ? [g.anyDouble(), g.anyDouble(), g.anyDouble()] : [g.double(0...3), g.double(0...3), g.double(0...3)]
            let light = HandPlacedLight.colour(under: CIVector(x: raw[0], y: raw[1], z: raw[2]))
            let out = [Double(light.x), Double(light.y), Double(light.z)]
            let own = raw.map { $0.isFinite ? max($0, 0) : 0 }
            let peak = own.max() ?? 0
            let describe = "patch \(raw) -> \(out)"
            guard out.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return describe }
            if peak <= 0.5 { return out == [1, 1, 1] ? nil : "dim not white: " + describe }
            guard abs((out.max() ?? 0) - max(peak, 1)) <= 1e-9 * max(peak, 1) else { return "strength: " + describe }
            if peak >= 1, zip(out, own).contains(where: { abs($0 - $1) > 1e-9 * peak }) { return "own colour: " + describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Match colors

    /// A Match colors gain is finite and inside the limits for any stats, measured or not (each channel within ±1 EV of
    /// exposure times the 0.8...1.25 white balance, so 0.4...2.5); unreliable stats, a non-positive or NaN strength and equal
    /// stats give exactly no change.
    @Test func matchGainsStayInsideTheLimits() {
        let found = counterexample(cases: 4_000) { g in
            let garbageItem = g.int(0...3) == 0, garbageTarget = g.int(0...3) == 0
            let item = g.stats(garbage: garbageItem), target = g.stats(garbage: garbageTarget)
            let strength = g.int(0...4) == 0 ? g.anyDouble() : g.double(0...1)
            let gains = ToneMatch.adjustment(from: item, to: target, strength: strength).gains
            let describe = "item \(item) target \(target) strength \(strength) -> \(gains)"
            let all = [gains.x, gains.y, gains.z]
            guard all.allSatisfy({ $0.isFinite && $0 >= 0.4 - 1e-12 && $0 <= 2.5 + 1e-12 }) else { return describe }
            if !item.reliable || !target.reliable || !(strength > 0), gains != SIMD3(1, 1, 1) { return "not identity: " + describe }
            let same = ToneMatch.adjustment(from: item, to: item, strength: strength)
            return same.isIdentity ? nil : "same stats moved: item \(item) -> \(same.gains)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The 69b6f77 fix: a brightening stops at the item's highlights. The gain may push the item's 99th-percentile highlight to
    /// white and no further, unless the white balance alone already does (the exposure part never adds to it).
    @Test func aBrighteningStopsAtTheHighlights() {
        let found = counterexample(cases: 4_000) { g in
            var item = g.stats(garbage: false)
            item.highlight = g.within(0.01...1.2)
            let target = g.stats(garbage: false)
            let strength = g.double(0...1)
            var level = target
            level.logLuminance = item.logLuminance
            let moved = ToneMatch.adjustment(from: item, to: target, strength: strength).gains.max()
            let balanceOnly = ToneMatch.adjustment(from: item, to: level, strength: strength).gains.max()
            let limit = max(1, item.highlight * balanceOnly)
            return item.highlight * moved <= limit * (1 + 1e-9) ? nil
                : "item \(item) target \(target) strength \(strength): highlight \(item.highlight) x \(moved) > \(limit)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Measuring any pixels (NaN, infinite, negative and huge values among them) gives finite stats; reliable ones have a
    /// positive neutral of luminance 1, a trust in 0...1 and a finite highlight; a picture with more than 40 % clipped pixels or
    /// with too few usable ones is never trusted (69b6f77: mostly clipped pictures are not measured).
    @Test func measuringAnyPixelsGivesSaneStats() {
        let found = counterexample(cases: 600) { g in
            let pixels = (0..<g.int(0...200)).map { _ in g.pixel() }
            let stats = ToneMatch.stats(fromLinearRGB: pixels)
            let describe = "\(pixels.count) pixels \(pixels.prefix(6))... -> \(stats)"
            let finite = pixels.filter { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
            let clipped = finite.filter { SIMD3<Float>(max($0.x, 0), max($0.y, 0), max($0.z, 0)).max() >= ToneMatch.clipLevel }.count
            guard stats.reliable else { return nil }
            if Double(clipped) > ToneMatch.maxClippedShare * Double(finite.count) { return "mostly clipped yet trusted: " + describe }
            let n = stats.neutral
            guard stats.logLuminance.isFinite, n.x.isFinite, n.y.isFinite, n.z.isFinite, n.min() > 0,
                  abs(simd_dot(n, SIMD3(0.2126, 0.7152, 0.0722)) - 1) < 1e-9, (0...1).contains(stats.neutralConfidence),
                  stats.highlight.isFinite, stats.highlight >= 0 else { return describe }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The batch target is the median (69b6f77): it lies within the reliable entries, its neutral has luminance 1, and with three
    /// or more entries one wild outlier cannot move it outside the range of the others. A movie's frames keep the brightest
    /// highlight (0 if any is unknown) and the least trust.
    @Test func theBatchTargetIsTheTypicalItem() {
        let found = counterexample(cases: 2_000) { g in
            var all = (0..<g.int(0...9)).map { _ in g.stats(garbage: false) }
            let good = all.filter(\.reliable)
            guard let target = ToneMatch.average(all) else { return good.isEmpty ? nil : "nil for \(good.count) reliable" }
            guard !good.isEmpty else { return "a target from no reliable entry" }
            let logs = good.map(\.logLuminance)
            guard target.reliable, target.logLuminance >= logs.min()! - 1e-12, target.logLuminance <= logs.max()! + 1e-12,
                  abs(simd_dot(target.neutral, SIMD3(0.2126, 0.7152, 0.0722)) - 1) < 1e-9 else { return "\(all) -> \(target)" }
            if let frames = ToneMatch.average(all, framesOfOneItem: true), good.count > 1 {
                let highlight = good.contains { $0.highlight == 0 } ? 0 : good.map(\.highlight).max()!
                guard frames.highlight == highlight, frames.neutralConfidence == good.map(\.neutralConfidence).min()! else {
                    return "frames \(all) -> \(frames)"
                }
            }
            guard good.count >= 3, let index = all.firstIndex(where: \.reliable) else { return nil }
            let others = good.dropFirst().map(\.logLuminance)
            all[index].logLuminance = g.bool() ? 1e6 : -1e6
            guard let moved = ToneMatch.average(all) else { return "lost the target" }
            return moved.logLuminance >= others.min()! - 1e-12 && moved.logLuminance <= others.max()! + 1e-12 ? nil
                : "an outlier moved the target to \(moved.logLuminance), others \(others)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A movie's measured frames: at least one time, all finite, in order, inside the video track, one for a movie under a
    /// second; any duration, start or count (NaN, infinite, negative, zero) is safe.
    @Test func movieFrameTimesLieInsideTheTrack() {
        let found = counterexample(cases: 4_000) { g in
            let long = g.within(0...1e5), short = g.within(0...2), later = g.within(0...1e5)
            let duration = g.pick([Double.nan, .infinity, -.infinity, 0, -5, 0.3, long, short])
            let start = g.pick([Double.nan, .infinity, -.infinity, -3, 0, later])
            let count = g.int(-3...40)
            let times = ToneMeasure.frameTimes(start: start, duration: duration, count: count)
            let first = start.isFinite ? max(start, 0) : 0
            let describe = "start \(start) duration \(duration) count \(count) -> \(times)"
            guard !times.isEmpty, times.allSatisfy(\.isFinite), zip(times, times.dropFirst()).allSatisfy({ $0 <= $1 }) else { return describe }
            guard duration.isFinite, duration > 0 else { return times == [first] ? nil : describe }
            if duration < 1, times.count != 1 { return "short movie: " + describe }
            if duration >= 1, times.count != max(1, count) { return "count: " + describe }
            return times.allSatisfy({ $0 >= first && $0 <= first + duration }) ? nil : "outside: " + describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Colour reference (untrusted file metadata)

    /// A colour reference matrix read from a file is used only when it is sane (8696b3b: entries within ±4): every accepted
    /// matrix has finite entries within the limit, rows that keep white near white, an inverse that is finite (it can be undone),
    /// and keeps any colour of the unit cube finite and bounded. Random, near-identity, singular and garbage matrices are tried;
    /// both verdicts must occur.
    @Test func anAcceptedColourMatrixIsSafe() {
        var accepted = 0, refused = 0
        let found = counterexample(cases: 4_000) { g in
            let matrix = g.matrix()
            let reference = CameraColorReference(matrix: matrix, chartID: "chart", deviceModel: "iPhone", cameraID: "back",
                                                 createdAt: Date(timeIntervalSince1970: 0), appliedToPixels: false)
            guard ColorReferences.isSane(reference) else { refused += 1; return nil }
            accepted += 1
            let describe = "matrix \(matrix)"
            guard matrix.allSatisfy({ $0.isFinite && abs($0) <= ColorReferences.entryLimit }) else { return "entries: " + describe }
            let m = simd_double3x3(rows: [SIMD3(matrix[0], matrix[1], matrix[2]), SIMD3(matrix[3], matrix[4], matrix[5]),
                                         SIMD3(matrix[6], matrix[7], matrix[8])])
            let white = m * SIMD3(repeating: 1)
            guard [white.x, white.y, white.z].allSatisfy(ChartReference.rowSumRange.contains) else { return "white: " + describe }
            guard abs(m.determinant) > ColorReferences.minimumDeterminant else { return "det: " + describe }
            let inverse = m.inverse
            guard (0..<3).allSatisfy({ c in (0..<3).allSatisfy { inverse[c][$0].isFinite } }) else { return "inverse: " + describe }
            let colour = m * SIMD3(g.within(0...1), g.within(0...1), g.within(0...1))
            return [colour.x, colour.y, colour.z].allSatisfy({ $0.isFinite && abs($0) <= 12 }) ? nil : "colour: " + describe
        }
        #expect(found == nil, "\(found ?? "")")
        #expect(accepted > 100 && refused > 100, "accepted \(accepted) refused \(refused)")
    }

    /// The text fields of a colour reference from a file are short: an accepted one holds at most 128 characters and at most
    /// `longestTextBytes` bytes. One character can carry any number of combining marks, so a count of characters alone let a
    /// field of one "character" and tens of kilobytes through.
    @Test func anAcceptedReferenceHasShortTextFields() {
        let found = counterexample(cases: 2_000) { g in
            let text = g.untrustedText()
            let field = g.int(0...3)
            let reference = CameraColorReference(matrix: [1, 0, 0, 0, 1, 0, 0, 0, 1], chartID: field == 0 ? text : "chart",
                                                 focus: field == 1 ? text : nil, deviceModel: field == 2 ? text : "iPhone",
                                                 cameraID: field == 3 ? text : "back", createdAt: Date(timeIntervalSince1970: 0),
                                                 appliedToPixels: false)
            guard ColorReferences.isSane(reference) else { return nil }
            return text.count <= ColorReferences.longestText && text.utf8.count <= ColorReferences.longestTextBytes ? nil
                : "field \(field): \(text.count) characters, \(text.utf8.count) bytes accepted"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A camera or lens name from a reference shot's EXIF is shortened so that the reference made from it passes the same check
    /// when it is read back: the result is short, starts the original, and a short name stays as it is.
    @Test func aShortenedNamePassesTheTextCheck() {
        let found = counterexample(cases: 2_000) { g in
            let text = g.untrustedText()
            let short = ColorReferences.shortened(text)
            guard ColorReferences.isShortText(short), text.hasPrefix(short) || short.isEmpty else {
                return "\(text.count) characters \(text.utf8.count) bytes -> \(short.count) characters \(short.utf8.count) bytes"
            }
            return ColorReferences.isShortText(text) && short != text ? "a short name was cut: \(text.debugDescription)" : nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The colour reference in a photo's XMP is not trusted: any text there (truncated or mutated JSON, huge or odd numbers,
    /// garbage) is read without a crash, a decoded matrix always has nine finite entries, and what the filter accepts is sane.
    @Test func anyXMPTextIsReadSafely() throws {
        let good = try CameraColorReference(matrix: [1.02, -0.01, -0.01, 0, 1, 0, 0.01, 0, 0.99], chartID: "chart", deviceModel: "iPhone",
                                            cameraID: "back", createdAt: Date(timeIntervalSince1970: 1_700_000_000),
                                            appliedToPixels: false).jsonString()
        let found = counterexample(cases: 600) { g in
            let text = g.mutatedJSON(good)
            let metadata = CGImageMetadataCreateMutable()
            _ = CGImageMetadataRegisterNamespaceForPrefix(metadata, CameraColorReference.xmpNamespaceURI as CFString,
                                                          CameraColorReference.xmpPrefix as CFString, nil)
            _ = CGImageMetadataSetValueWithPath(metadata, nil, "\(CameraColorReference.xmpPrefix):\(CameraColorReference.xmpPropertyName)" as CFString,
                                                text as CFString)
            guard let read = CameraColorReference.reference(in: metadata) else { return nil }
            guard read.matrix.count == 9, read.matrix.allSatisfy(\.isFinite) else { return "decoded \(read.matrix) from \(text.debugDescription)" }
            if ColorReferences.isSane(read), !read.matrix.allSatisfy({ abs($0) <= ColorReferences.entryLimit }) { return "accepted \(read.matrix)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Random bytes given as a photo never crash the reader and never give a reference.
    @Test func garbagePhotoDataHasNoReference() {
        let found = counterexample(cases: 300) { g in
            var bytes = (0..<g.int(0...600)).map { _ in UInt8(truncatingIfNeeded: g.next()) }
            if g.bool() { bytes = [0xFF, 0xD8, 0xFF, 0xE1] + bytes }
            return ColorReferences.read(photoData: Data(bytes)) == nil ? nil : "a reference from \(bytes.count) random bytes"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Chart

    /// The chart's colour maths: any L*a*b* gives Display P3 codes that are finite and in 0...1, and a neutral (a = b = 0) is
    /// drawn grey, lighter for a higher L*.
    @Test func chartCodesAreInRangeAndGreysStayGrey() {
        let found = counterexample(cases: 4_000) { g in
            let lab = SIMD3(g.double(0...100), g.double(-128...127), g.double(-128...127))
            let code = ChartReference.displayP3(lab: lab).code
            guard [code.x, code.y, code.z].allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return "lab \(lab) -> \(code)" }
            let l1 = g.within(0...100), l2 = l1 + g.within(0...(100 - l1))
            let a = ChartReference.displayP3(lab: SIMD3(l1, 0, 0)).code, b = ChartReference.displayP3(lab: SIMD3(l2, 0, 0)).code
            guard a.max() - a.min() < 1e-4, b.max() - b.min() < 1e-4 else { return "grey \(l1) -> \(a), \(l2) -> \(b)" }
            return a.y <= b.y + 1e-12 ? nil : "darker: L \(l1) -> \(a.y), L \(l2) -> \(b.y)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The marker check does not depend on which corner the list starts at or which way round it goes, and anything it accepts
    /// is finite, covers at least 5 % of the frame and has no side more than 4 times another.
    @Test func theMarkerCheckIgnoresStartAndDirection() {
        var accepted = 0
        let found = counterexample(cases: 4_000) { g in
            let width = g.within(100...2_000), height = g.within(100...2_000)
            var corners = g.quad(width: width, height: height)
            if g.int(0...20) == 0 { corners[g.int(0...3)].x = g.pick([.nan, .infinity]) }
            let verdict = ChartReference.quadIsSane(corners, width: width, height: height)
            for turn in 1..<4 {
                let turned = (0..<4).map { corners[($0 + turn) % 4] }
                if ChartReference.quadIsSane(turned, width: width, height: height) != verdict { return "turn \(turn) of \(corners)" }
            }
            if ChartReference.quadIsSane(corners.reversed(), width: width, height: height) != verdict { return "reversed \(corners)" }
            guard verdict else { return nil }
            accepted += 1
            var area = 0.0, sides: [Double] = []
            for i in 0..<4 {
                let a = corners[i], b = corners[(i + 1) % 4]
                area += a.x * b.y - b.x * a.y
                sides.append(simd_length(b - a))
            }
            guard corners.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), abs(area) / 2 >= ChartReference.minQuadArea * width * height,
                  sides.max()! / sides.min()! <= ChartReference.maxSideRatio else { return "accepted \(corners) in \(width) x \(height)" }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
        #expect(accepted > 100, "accepted \(accepted)")
    }

    /// Fitting a matrix to any reading of the 24 patches (random, garbage, clipped) never crashes, and a fit that comes back is
    /// finite, used at least 18 patches and has finite, non-negative errors.
    @Test func aChartFitOfAnyReadingIsFinite() throws {
        try #require(ChartReference.patches.count == 24)
        let found = counterexample(cases: 300) { g in
            let measured = (0..<24).map { _ in
                g.int(0...30) == 0 ? SIMD3(g.anyDouble(), g.anyDouble(), g.anyDouble()) : SIMD3(g.within(0...1), g.within(0...1), g.within(0...1))
            }
            guard let solution = ChartReference.solve(measured) else { return nil }
            let m = solution.matrix
            guard (0..<3).allSatisfy({ c in (0..<3).allSatisfy { m[c][$0].isFinite } }), solution.used >= ChartReference.minReliablePatches,
                  [solution.before, solution.after, solution.maxAfter].allSatisfy({ $0.isFinite && $0 >= 0 }) else {
                return "\(measured) -> \(m) \(solution.before) \(solution.after)"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Log conversions

    /// Any S-curve the D-Log conversion is built with (a black point below a white point, mid grey inside, contrast 0.8...3)
    /// rises from near black to near white without turning back, stays finite in 0...1, is flat below the black point, lands
    /// the given mid grey on Rec.709 mid grey (0.409), and its saturation matrix keeps greys grey (each row sums to 1).
    @Test func aLogSCurveRisesFromBlackToWhite() {
        let found = counterexample(cases: 1_000) { g in
            let black = Float(g.within(0...0.3)), white = Float(g.within(Double(black) + 0.3...1))
            let mid = Float(g.within(0.1...0.9)), contrast = Float(g.within(0.8...3)), saturation = Float(g.within(0...2))
            let conversion = DLogConversion(black: black, white: white, midGrey: mid, contrast: contrast, saturation: saturation)
            let describe = "black \(black) white \(white) mid \(mid) contrast \(contrast) saturation \(saturation)"
            if let failure = Self.curveFailure(conversion) { return failure + ": " + describe }
            let curve = conversion.curves[0]
            for index in curve.indices where Float(index) / 64 <= black && curve[index] != curve[0] { return "not flat below black: " + describe }
            // With the black at 0 and the white at 1, a mid grey on a sample point lands there exactly.
            let k = g.int(7...57)
            let exact = DLogConversion(black: 0, white: 1, midGrey: Float(k) / 64, contrast: contrast, saturation: 1).curves[0][k]
            return abs(exact - 0.409) < 1e-4 ? nil : "mid grey \(k)/64 -> \(exact): " + describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The Osmo Action 6 conversion as shipped (tuned by eye, not measured): the same curve rules and grey-keeping matrix.
    @Test func theAction6ConversionRisesAndKeepsGrey() throws {
        let conversion = try #require(DLogConversion.action6)
        #expect(Self.curveFailure(conversion) == nil, "\(Self.curveFailure(conversion) ?? "")")
        #expect(conversion.outputCurves == nil)
    }

    /// Apple Log's published curve decodes and re-encodes to the same signal, both rise, the Rec.709 curves undo each other on
    /// 0...1, our display rendering rises, keeps mid grey, never reaches 1 and meets the straight part at the knee, and the
    /// conversion's sampled curves are finite, rising and in 0...1.
    @Test func appleLogCurvesRiseAndUndoEachOther() throws {
        let found = counterexample(cases: 4_000) { g in
            let p = g.within(0...1), q = p + g.within(0...(1 - p))
            let r = AppleLogCurve.decode(p)
            guard r.isFinite, r <= AppleLogCurve.decode(q) else { return "decode \(p) -> \(r), \(q) -> \(AppleLogCurve.decode(q))" }
            guard abs(AppleLogCurve.encode(r) - p) < 1e-4 else { return "encode(decode(\(p))) = \(AppleLogCurve.encode(r))" }
            guard abs(AppleLogCurve.rec709Decode(AppleLogCurve.rec709Encode(p)) - p) < 1e-3,
                  AppleLogCurve.rec709Encode(p) <= AppleLogCurve.rec709Encode(q) else { return "rec709 at \(p)" }
            let light = g.within(0...20), more = light + g.within(0...5)
            let shown = AppleLogCurve.render(light)
            return shown.isFinite && shown < 1 && shown <= AppleLogCurve.render(more) ? nil : "render \(light) -> \(shown)"
        }
        #expect(found == nil, "\(found ?? "")")
        #expect(abs(AppleLogCurve.render(0.18) - 0.18) < 1e-12)
        #expect(abs(AppleLogCurve.render(0.45 + 1e-9) - AppleLogCurve.render(0.45)) < 1e-6)
        let conversion = try #require(DLogConversion.appleLog)
        for curves in [conversion.curves, conversion.outputCurves ?? []] {
            for curve in curves {
                #expect(curve.allSatisfy { $0.isFinite && (0...1).contains($0) })
                #expect(zip(curve, curve.dropFirst()).allSatisfy { $0 <= $1 + 1e-6 })
            }
        }
    }

    /// Only Apple's own tag strings are taken as Apple Log: any other text (near misses, changed case, spaces) is not, so D-Log
    /// or plain footage is never converted by mistake.
    @Test func onlyAppleLogTagsAreTakenAsLog() {
        let names = ["com.apple.rec2020.apple-log", "com.apple.apple-wide-gamut.apple-log"]
        let found = counterexample(cases: 2_000) { g in
            var text = g.bool() ? g.text() : g.pick(names)
            if g.bool(), !text.isEmpty { text = g.pick([text.uppercased(), text + " ", " " + text, String(text.dropLast()), text + "\u{0}"]) }
            let kind = LogDetection.kind(ofTransferFunction: text)
            switch text {
            case names[0]: return kind == .appleLog ? nil : "\(text) -> \(String(describing: kind))"
            case names[1]: return kind == .appleLog2 ? nil : "\(text) -> \(String(describing: kind))"
            default: return kind == nil ? nil : "\(text.debugDescription) -> \(String(describing: kind))"
            }
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Cut-out style

    /// A cut-out style from a project or the market is put inside its ranges: colours 0...1, outline width 0.005...0.06, angle
    /// 0...360, for any values; cleaning twice changes nothing, and a clean style survives a JSON round trip unchanged.
    @Test func aCutoutStyleIsCleanedIntoItsRanges() throws {
        let found = try counterexample(cases: 2_000) { g in
            var style = CutoutStyle()
            style.backdrop.kind = g.pick(Backdrop.Kind.allCases)
            style.backdrop.colour = PaintColour(red: g.anyDouble(), green: g.double(0...1), blue: g.anyDouble())
            style.outline.style = g.pick(CutoutOutline.Style.allCases)
            style.outline.colour = PaintColour(red: g.double(0...1), green: g.anyDouble(), blue: g.double(0...1))
            style.outline.width = g.bool() ? g.anyDouble() : g.double(CutoutOutline.widthRange)
            style.outline.angle = g.bool() ? g.anyDouble() : g.double(CutoutOutline.angleRange)
            let clean = style.sanitized
            let colours = [clean.backdrop.colour, clean.outline.colour].flatMap { [$0.red, $0.green, $0.blue] }
            guard colours.allSatisfy({ (0...1).contains($0) }), CutoutOutline.widthRange.contains(clean.outline.width),
                  CutoutOutline.angleRange.contains(clean.outline.angle) else { return "\(style) -> \(clean)" }
            guard clean.sanitized == clean else { return "not idempotent: \(clean)" }
            let back = try JSONDecoder().decode(CutoutStyle.self, from: JSONEncoder().encode(clean))
            return back == clean ? nil : "round trip \(clean) -> \(back)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The shadow falls the same distance at every angle (radius × √2, what down-and-right always was), finite for any angle;
    /// the subject's join is never softer than a quarter of the widest Blend nor than a fifth of the outline.
    @Test func theShadowFallsTheSameDistanceAtEveryAngle() {
        let found = counterexample(cases: 4_000) { g in
            let angle = g.anyDouble(), radius = g.within(0...500)
            let offset = CutoutOutline.shadowOffset(angle: angle, radius: radius)
            guard offset.width.isFinite, offset.height.isFinite,
                  abs(hypot(offset.width, offset.height) - radius * 2.0.squareRoot()) <= 1e-9 * max(1, radius) else {
                return "angle \(angle) radius \(radius) -> \(offset)"
            }
            var style = CutoutStyle()
            style.outline.style = g.pick(CutoutOutline.Style.allCases)
            style.outline.width = g.anyDouble()
            let feather = g.anyDouble()
            let join = style.joinFeather(feather)
            guard join.isFinite, join >= 0, join <= Cutout.featherRange.upperBound * CutoutStyle.edgeShare + 1e-15 else { return "feather \(feather) -> \(join)" }
            if style.outline.style != .off, join > CutoutOutline.widthRange.upperBound * CutoutStyle.outlineEdgeShare + 1e-15 {
                return "outline \(style.outline.width) feather \(feather) -> \(join)"
            }
            return nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Watermark

    /// The watermark's ink reads on any background: finite, in 0...1, and at least 0.3 away from the background in luminance
    /// (light on dark, dark on light), NaN and out-of-range backgrounds included.
    @Test func theWatermarkInkReadsOnAnyBackground() {
        let found = counterexample(cases: 4_000) { g in
            let bg = g.bool() ? (g.anyDouble(), g.anyDouble(), g.anyDouble()) : (g.within(0...1), g.within(0...1), g.within(0...1))
            let ink = Watermark.textColor(behind: bg)
            func fit(_ v: Double) -> Double { min(max(v.isFinite ? v : 0, 0), 1) }
            let luma = { (r: Double, g: Double, b: Double) in 0.2126 * r + 0.7152 * g + 0.0722 * b }
            let values = [ink.r, ink.g, ink.b]
            guard values.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return "\(bg) -> \(ink)" }
            return abs(luma(ink.r, ink.g, ink.b) - luma(fit(bg.0), fit(bg.1), fit(bg.2))) >= 0.3 - 1e-12 ? nil : "low contrast \(bg) -> \(ink)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The mark moved above a date stamp keeps its size, only ever moves up, stays inside the picture, and clears the stamp
    /// unless it has reached the picture's top.
    @Test func theWatermarkMovesClearOfTheDateStamp() {
        let found = counterexample(cases: 4_000) { g in
            let extent = CGRect(x: g.within(-500...500), y: g.within(-500...500), width: g.within(50...8_000), height: g.within(50...8_000))
            let w = g.within(1...extent.width), h = g.within(1...extent.height)
            let box = CGRect(x: extent.maxX - w, y: extent.minY + g.within(0...(extent.height - h)), width: w, height: h)
            let avoiding: CGRect? = g.int(0...5) == 0 ? nil : CGRect(x: extent.minX + g.within(0...extent.width), y: extent.minY + g.within(0...extent.height),
                                                           width: g.within(0...extent.width), height: g.within(0...extent.height / 2))
            let gap = g.within(0...50)
            let moved = Watermark.place(box, avoiding: avoiding, gap: gap, extent: extent)
            let describe = "box \(box) avoiding \(String(describing: avoiding)) gap \(gap) extent \(extent) -> \(moved)"
            guard moved.size == box.size, moved.minX == box.minX, moved.minY >= box.minY - 1e-9, moved.maxY <= extent.maxY + 1e-9 else { return describe }
            guard let avoiding, moved != box else { return nil }
            return moved.minY >= avoiding.maxY || abs(moved.maxY - extent.maxY) < 1e-9 ? nil : "still on the stamp: " + describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// Every picture carries the mark (대표 2026-11-21): for any size the layout has a finite positive text size, a margin of at
    /// least 1, and a first line that names the app; a picture with a short side of 120 or more gets the full-size text.
    @Test func everyPictureCarriesTheMark() {
        let found = counterexample(cases: 300) { g in
            let extent = CGRect(x: 0, y: 0, width: g.int(1...8_000), height: g.int(1...8_000))
            let spec = Watermark.Spec(lookName: g.text(maxLength: 20), camera: g.bool() ? g.text(maxLength: 60) : nil)
            let (size, edge, lines) = Watermark.layout(spec, in: extent)
            let describe = "extent \(extent.size) -> size \(size) edge \(edge) lines \(lines.map { $0.0 })"
            guard size.isFinite, size > 0, edge >= 1, let first = lines.first, first.0.hasPrefix("BOKKI Filter") else { return describe }
            let short = min(extent.width, extent.height)
            return short < 120 || size == max(10, short * Watermark.textSize) ? nil : "small text: " + describe
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The camera line is built from a file's EXIF, which is not trusted: any numbers (NaN, infinite, huge, tiny, negative) and
    /// any types are read without a crash, and the line never shows "nan" or "inf".
    @Test func anyEXIFGivesASafeCameraLine() {
        let found = counterexample(cases: 2_000) { g in
            func value() -> Any {
                switch g.int(0...5) {
                case 0: return g.text(maxLength: 10)
                case 1: return [g.anyDouble()]
                default:
                    let any = g.anyDouble(), odd = g.pick([Double.leastNonzeroMagnitude, 1e-300, 1e300, 0.5, 120])
                    return NSNumber(value: g.bool() ? any : odd)
                }
            }
            let tiff: [String: Any] = [kCGImagePropertyTIFFMake as String: g.bool() ? g.text(maxLength: 10) : value(),
                                       kCGImagePropertyTIFFModel as String: g.bool() ? g.text(maxLength: 20) : value()]
            let exif: [String: Any] = [kCGImagePropertyExifFocalLenIn35mmFilm as String: value(), kCGImagePropertyExifFocalLength as String: value(),
                                       kCGImagePropertyExifFNumber as String: value(), kCGImagePropertyExifExposureTime as String: value(),
                                       kCGImagePropertyExifISOSpeedRatings as String: g.bool() ? [value()] : value()]
            let properties: [String: Any] = [kCGImagePropertyTIFFDictionary as String: tiff, kCGImagePropertyExifDictionary as String: exif]
            guard let line = Watermark.cameraLine(from: properties) else { return nil }
            let numbers = line.replacingOccurrences(of: (tiff[kCGImagePropertyTIFFMake as String] as? String) ?? "\u{1}", with: "")
                .replacingOccurrences(of: (tiff[kCGImagePropertyTIFFModel as String] as? String) ?? "\u{1}", with: "")
            return numbers.contains("nan") || numbers.contains("inf") || numbers.count > 120 ? "\(exif) -> \(line)" : nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Finish and tuning

    /// A custom look's finish from a file or the market is put inside its ranges: every value 0...1 and a style the engine
    /// accepts with whole steps and points, for any numbers; cleaning twice changes nothing, and a clean finish survives a JSON
    /// round trip unchanged.
    @Test func aFinishIsCleanedIntoItsRanges() throws {
        let found = try counterexample(cases: 2_000) { g in
            var style: CameraLUTStylize?
            if g.bool() {
                var s = g.pick(CameraLUTStylize.named).preset
                s.lightnessSteps = g.anyDouble(); s.huePoints = g.double(0...24); s.radius = g.anyDouble()
                s.inkLow = g.double(0...1); s.inkHigh = g.anyDouble(); s.grain = g.anyDouble()
                style = s
            }
            let finish = UserFinish(vignette: g.anyDouble(), bloom: g.double(0...1), halation: g.anyDouble(), paper: g.double(-1...2),
                                    localTone: g.anyDouble(), faceGlow: g.anyDouble(), style: style)
            let clean = finish.sanitized
            let values = [clean.vignette, clean.bloom, clean.halation, clean.paper, clean.localTone, clean.faceGlow]
            guard values.allSatisfy({ UserFinish.range.contains($0) }) else { return "\(finish) -> \(values)" }
            if let s = clean.style, !s.isSane || s.lightnessSteps != s.lightnessSteps.rounded() || s.huePoints != s.huePoints.rounded() {
                return "style \(s)"
            }
            guard clean.sanitized == clean else { return "not idempotent: \(clean)" }
            let back = try JSONDecoder().decode(UserFinish.self, from: JSONEncoder().encode(clean))
            return back == clean ? nil : "round trip \(clean) -> \(back)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// A finish decoded from any JSON (numbers of any size, wrong types, unknown or garbage style names) comes out inside its
    /// ranges, or with no style rather than a broken one.
    @Test func aFinishFromAnyJSONIsInsideItsRanges() {
        let keys = ["vignette", "bloom", "halation", "paper", "localTone", "faceGlow"]
        let found = counterexample(cases: 2_000) { g in
            var object: [String: Any] = [:]
            for key in keys where g.int(0...4) > 0 {
                let word = g.text(maxLength: 5), wide = g.within(-1e6...1e6), near = g.within(-2...2)
                let number = g.pick([wide, near, 1e300, -0.0])
                object[key] = g.int(0...5) == 0 ? word as Any : number as Any
            }
            switch g.int(0...3) {
            case 0: object["style"] = g.pick(CameraLUTStylize.named).id
            case 1: object["style"] = g.text(maxLength: 12)
            case 2: object["style"] = ["radius": g.within(-1...1), "lightnessSteps": g.within(-50...50), "inkHigh": g.within(-5...5)]
            default: break
            }
            guard let data = try? JSONSerialization.data(withJSONObject: object) else { return nil }
            guard let finish = try? JSONDecoder().decode(UserFinish.self, from: data) else { return "refused \(object)" }
            let values = [finish.vignette, finish.bloom, finish.halation, finish.paper, finish.localTone, finish.faceGlow]
            guard values.allSatisfy({ UserFinish.range.contains($0) }) else { return "\(object) -> \(values)" }
            return finish.style.map { $0.isSane ? nil : "style \($0)" } ?? nil
        }
        #expect(found == nil, "\(found ?? "")")
    }

    /// The colour editor's picture takes about two fifths of a tall screen and never less than 180 points, in whole points, and
    /// never shrinks on a taller screen.
    @Test func theEditorPictureIsNeverTooSmall() {
        let found = counterexample { g in
            let a = g.double(0...3_000), b = a + g.within(0...1_000)
            let h = LookTuning.previewHeight(total: CGFloat(a)), k = LookTuning.previewHeight(total: CGFloat(b))
            return h >= 180 && h == h.rounded() && h <= k ? nil : "total \(a) -> \(h), \(b) -> \(k)"
        }
        #expect(found == nil, "\(found ?? "")")
    }

    // MARK: Helpers

    /// Nil when every curve rises from near black to near white without turning back, finite and in 0...1, and each matrix row
    /// sums to 1 (greys stay grey); otherwise what is wrong.
    private static func curveFailure(_ conversion: DLogConversion) -> String? {
        guard conversion.curves.count == 3, conversion.matrix.count == 9 else { return "shape" }
        for curve in conversion.curves {
            guard curve.allSatisfy({ $0.isFinite && (0...1).contains($0) }) else { return "outside 0...1" }
            guard zip(curve, curve.dropFirst()).allSatisfy({ $0 <= $1 + 1e-6 }) else { return "turns back" }
            guard let first = curve.first, let last = curve.last, first < 0.01, last > 0.99 else { return "ends \(curve.first ?? -1) \(curve.last ?? -1)" }
        }
        let m = conversion.matrix
        for row in 0..<3 where abs(m[row * 3] + m[row * 3 + 1] + m[row * 3 + 2] - 1) > 1e-5 { return "row \(row) sums to \(m[row * 3] + m[row * 3 + 1] + m[row * 3 + 2])" }
        return nil
    }
}

private extension Gen {
    /// Uniform in `range`, never outside it.
    mutating func within(_ range: ClosedRange<Double>) -> Double {
        range.lowerBound == range.upperBound ? range.lowerBound : Double.random(in: range, using: &self)
    }

    /// Any double but NaN.
    mutating func noNaN() -> Double {
        let value = anyDouble()
        return value.isNaN ? within(-100...100) : value
    }

    /// An ordinary size side, zero, negative or NaN.
    mutating func finiteOrNaN() -> Double {
        switch int(0...9) {
        case 0: return .nan
        case 1: return 0
        case 2: return -within(0...100)
        default: return within(0...4_000)
        }
    }

    /// Match colors stats as a measurement makes them, or (`garbage`) with any values.
    mutating func stats(garbage: Bool) -> ToneMatch.Stats {
        if garbage {
            return ToneMatch.Stats(logLuminance: anyDouble(), neutral: SIMD3(anyDouble(), anyDouble(), anyDouble()), reliable: bool(),
                                   highlight: anyDouble(), neutralConfidence: anyDouble())
        }
        let neutral = SIMD3(within(0.3...3), within(0.3...3), within(0.3...3))
        return ToneMatch.Stats(logLuminance: within(-12...3), neutral: neutral / simd_dot(neutral, SIMD3(0.2126, 0.7152, 0.0722)),
                               reliable: int(0...5) > 0, highlight: int(0...4) == 0 ? 0 : within(0.01...4), neutralConfidence: within(0...1))
    }

    /// A linear pixel: mostly ordinary, sometimes clipped, black, negative, huge or not a number.
    mutating func pixel() -> SIMD3<Float> {
        switch int(0...9) {
        case 0: return SIMD3(.nan, 0.5, 0.5)
        case 1: return SIMD3(Float(within(0.98...4)), Float(within(0...1)), Float(within(0...1)))
        case 2: return SIMD3(.infinity, -.infinity, 1e30)
        case 3: return SIMD3(-1, 0.0001, Float.greatestFiniteMagnitude)
        case 4: return SIMD3(repeating: 0)
        default:
            let grey = Float(within(0.01...0.9))
            return SIMD3(grey * Float(within(0.7...1.3)), grey, grey * Float(within(0.7...1.3)))
        }
    }

    /// A colour matrix: near identity, random, singular, scaled, or with garbage entries.
    mutating func matrix() -> [Double] {
        switch int(0...5) {
        case 0, 1: return [1, 0, 0, 0, 1, 0, 0, 0, 1].map { $0 + within(-0.3...0.3) }
        case 2: return (0..<9).map { _ in within(-5...5) }
        case 3:
            let row = (0..<3).map { _ in within(-1...2) }
            return row + row + [within(-1...1), within(-1...1), within(-1...1)]
        case 4: return [1, 0, 0, 0, 1, 0, 0, 0, 1].map { $0 * within(0.5...2) + within(-0.05...0.05) }
        default:
            var m = [1.0, 0, 0, 0, 1, 0, 0, 0, 1]
            m[int(0...8)] = anyDouble()
            return int(0...4) == 0 ? Array(m.prefix(int(0...12))) : m
        }
    }

    /// Text a file could carry: ordinary, long, or one character carrying thousands of combining marks.
    mutating func untrustedText() -> String {
        switch int(0...5) {
        case 0: return "e" + String(repeating: "\u{301}", count: int(1...20_000))
        case 1: return String(repeating: "x", count: int(100...200))
        case 2: return String(repeating: "한", count: int(100...200))
        case 3: return String(repeating: pick(["😀", "👨‍👩‍👧", "🇰🇷", "e\u{301}\u{302}"]), count: int(1...160))
        default: return text(maxLength: 140)
        }
    }

    /// Four marker centres: a jittered screen-like quadrilateral, or four random points round the frame.
    mutating func quad(width: Double, height: Double) -> [SIMD2<Double>] {
        if bool() {
            let w = within(0.1...0.9) * width, h = within(0.1...0.9) * height
            let x = within(0...(width - w)), y = within(0...(height - h))
            let jitter = within(0...0.3)
            func j(_ v: Double, _ s: Double) -> Double { v + within(-jitter...jitter) * s }
            return [SIMD2(j(x, w), j(y, h)), SIMD2(j(x + w, w), j(y, h)), SIMD2(j(x + w, w), j(y + h, h)), SIMD2(j(x, w), j(y + h, h))]
        }
        return (0..<4).map { _ in SIMD2(within(-0.2...1.2) * width, within(-0.2...1.2) * height) }
    }

    /// A colour reference's JSON, mutated: a number swapped for an odd one, a field's type changed, a cut, or garbage.
    mutating func mutatedJSON(_ good: String) -> String {
        let odd = pick(["1e400", "-1e400", "NaN", "Infinity", "1e300", "-0", "4.0000001", "\"1\"", "null", "[]", "{}", "true",
                        "123456789012345678901234567890", "0x10", "1.5e-400"])
        switch int(0...5) {
        case 0:
            guard let range = good.range(of: #"-?\d+(\.\d+)?(e-?\d+)?"#, options: .regularExpression,
                                         range: good.index(good.startIndex, offsetBy: int(0...(good.count - 1)))..<good.endIndex) else { return good }
            return good.replacingCharacters(in: range, with: odd)
        case 1: return String(good.prefix(int(0...good.count)))
        case 2:
            let key = pick(["\"version\":1", "\"appliedToPixels\":false"])
            return good.replacingOccurrences(of: key, with: key.split(separator: ":")[0] + ":" + odd)
        case 3: return good.replacingOccurrences(of: "\"matrix\":[", with: "\"matrix\":[" + odd + ",")
        case 4: return good.replacingOccurrences(of: "\"deviceModel\":\"iPhone\"", with: "\"deviceModel\":\(String(reflecting: text(maxLength: 30)))")
        default: return text(maxLength: 200)
        }
    }
}
