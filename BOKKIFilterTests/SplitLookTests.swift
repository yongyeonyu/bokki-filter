import CameraLUTCore
import CameraLUTRender
import CoreImage
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// A look with a second table for the background (`SplitLook`): reading the table from the file, dividing the photo and
/// joining the two parts.
struct SplitLookTests {
    private static func cube(size: Int = 2, back: Bool, rows: Int? = nil) -> String {
        var text = "TITLE \"Two\"\nLUT_3D_SIZE \(size)\n"
        var table: [String] = []
        for b in 0..<size { for g in 0..<size { for r in 0..<size {
            table.append("\(Double(r) / Double(size - 1)) \(Double(g) / Double(size - 1)) \(Double(b) / Double(size - 1))")
        } } }
        text += table.joined(separator: "\n") + "\n"
        if back { text += table.prefix(rows ?? table.count).map { "\(SplitLook.marker) \($0)" }.joined(separator: "\n") + "\n" }
        return text
    }

    @Test func aFileWithoutASecondTableHasNone() {
        #expect(SplitLook.backText(in: Self.cube(back: false)) == nil)
        #expect(SplitLook.backText(in: "") == nil)
    }

    @Test func theSecondTableIsReadWhole() throws {
        for size in [2, 3, 5] {
            let text = try #require(SplitLook.backText(in: Self.cube(size: size, back: true)))
            let lines = text.split(separator: "\n")
            #expect(lines.first == "LUT_3D_SIZE \(size)")
            #expect(lines.count == size * size * size + 1)
            let parsed = try CubeLUTParser().parse(text, identifier: "t", name: "t")
            #expect(parsed.descriptor.size == size)
        }
    }

    /// Any number of rows but the whole table is no table: never a part of one.
    @Test func aSecondTableThatIsNotWholeIsIgnored() {
        let failure = counterexample(cases: 300) { gen in
            let size = gen.int(2...4), whole = size * size * size
            let rows = gen.int(0...(whole + 3))
            let text = Self.cube(size: size, back: true, rows: min(rows, whole)) + (rows > whole ? String(repeating: "\(SplitLook.marker) 0 0 0\n", count: rows - whole) : "")
            let read = SplitLook.backText(in: text)
            if rows == whole { return read == nil ? "size \(size): whole table not read" : nil }
            return read == nil ? nil : "size \(size): \(rows) rows read as a table"
        }
        #expect(failure == nil, "\(failure ?? "")")
    }

    /// Read as the cube's own rows are: indented lines and a byte-order mark do not matter, and another comment that only
    /// begins with the marker is not a row.
    @Test func leadingSpaceAndOtherCommentsDoNotBreakTheSecondTable() throws {
        let plain = Self.cube(back: true)
        let indented = plain.split(separator: "\n").map { "  \t" + $0 }.joined(separator: "\n")
        #expect(SplitLook.backText(in: indented) == SplitLook.backText(in: plain))
        #expect(SplitLook.backText(in: "\u{FEFF}" + plain) == SplitLook.backText(in: plain))
        let marked = "\u{FEFF}\(SplitLook.marker) 0 0 0\n" + Self.cube(back: true, rows: 7)
        #expect(SplitLook.backText(in: marked) != nil, "a marker row on the first line, after the byte-order mark")
        let noted = "\(SplitLook.marker)_VERSION 1\n\(SplitLook.marker)GROUND note\n" + plain
        #expect(SplitLook.backText(in: noted) == SplitLook.backText(in: plain))
    }

    @Test func aFileClaimsASecondTableOnlyWithAMarkerRow() {
        #expect(!SplitLook.claimsBack(Self.cube(back: false)))
        #expect(!SplitLook.claimsBack("# see \(SplitLook.marker)_VERSION\n" + Self.cube(back: false)))
        #expect(SplitLook.claimsBack(Self.cube(back: true, rows: 1)))
        #expect(SplitLook.claimsBack("  \(SplitLook.marker)\t0 0 0\n"))
    }

    @Test func theOtherAppsStillReadTheFileAsOneCube() throws {
        let parsed = try CubeLUTParser().parse(Self.cube(size: 3, back: true), identifier: "t", name: "t")
        #expect(parsed.descriptor.size == 3)
        #expect(parsed.values.count == 27)
    }

    // MARK: Dividing

    /// A dark, flat half belongs to the subject's table and a bright, flat half to the background's.
    @Test func aDarkSideIsTheSubjectAndABrightFlatSideTheBackground() {
        let w = 120, h = 80
        var luma = [Float](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w { luma[y * w + x] = x < w / 2 ? 0.05 : 0.85 } }
        let mask = SplitLook.autoMask(luma: luma, width: w, height: h)
        #expect(mask.count == w * h)
        #expect(mask[40 * w + 10] == 255)
        #expect(mask[40 * w + 110] == 0)
    }

    /// Fine detail in a bright place is in focus: it goes with the subject, and the smooth bright place next to it does not.
    @Test func aSharpBrightPatchIsTheSubjectAndASmoothOneIsNot() {
        let w = 160, h = 80
        var luma = [Float](repeating: 0.7, count: w * h)
        for y in 0..<h { for x in 0..<(w / 2) { luma[y * w + x] = (x + y) % 2 == 0 ? 0.5 : 0.9 } }
        let mask = SplitLook.autoMask(luma: luma, width: w, height: h)
        #expect(mask[40 * w + 20] > 200)
        #expect(mask[40 * w + 140] < 50)
    }

    /// Whatever the picture, the mask has its size, and bad values never crash or leave the 0...255 range.
    @Test func theMaskIsAlwaysThePicturesSize() {
        let failure = counterexample(cases: 150) { gen in
            let w = gen.int(1...40), h = gen.int(1...40)
            let luma = (0..<(w * h)).map { _ in Float(gen.bool() ? gen.anyDouble() : gen.double(0...1)) }
            let mask = SplitLook.autoMask(luma: luma, width: w, height: h)
            return mask.count == w * h ? nil : "\(w)x\(h): \(mask.count) bytes"
        }
        #expect(failure == nil, "\(failure ?? "")")
        #expect(SplitLook.autoMask(luma: [0, 1], width: 3, height: 3).isEmpty)
    }

    @Test func coverageIsTheWhiteShare() {
        #expect(SplitLook.coverage([]) == 0)
        #expect(SplitLook.coverage([255, 255, 0, 0]) == 0.5)
        #expect(SplitLook.radius(sigma: 0) == 0)
        #expect(SplitLook.radius(sigma: .nan) == 0)
        #expect(SplitLook.radius(sigma: 10) >= 9)
    }

    private func grey(_ fill: (Int, Int) -> UInt8, width: Int = 64, height: Int = 64) throws -> CGImage {
        var bytes = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height { for x in 0..<width { bytes[y * width + x] = fill(x, y) } }
        return try #require(SplitLook.image(grey: bytes, width: width, height: height))
    }

    /// A subject Vision found is used as it is; one that is nothing or everything gives way to the photo's own light.
    @Test func aFoundSubjectIsUsedUnlessItIsNothingOrEverything() throws {
        let context = CIContext()
        let picture = CIImage(color: CIColor(red: 0.8, green: 0.8, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 100))
        let half = try grey { x, _ in x < 32 ? 255 : 0 }
        let used = try #require(SplitLook.mask(for: picture, context: context, subject: { _ in half }))
        #expect(used === half)
        for extreme: UInt8 in [0, 255] {
            let all = try grey { _, _ in extreme }
            let own = try #require(SplitLook.mask(for: picture, context: context, subject: { _ in all }))
            #expect(own !== all)
            #expect(own.width == 200 && own.height == 100)
            // A bright, flat picture: all of it is background.
            #expect(SplitLook.coverage(try #require(SplitLook.grey(own))) < 0.01)
        }
        let none = try #require(SplitLook.mask(for: picture, context: context, subject: { _ in throw VisionCutout.Failure.nothingFound }))
        #expect(none.width == 200)
        #expect(SplitLook.mask(for: CIImage(color: .red), context: context, subject: { _ in half }) == nil, "a picture without bounds")
    }

    /// A read-back of nothing (a drawing that failed) is no picture: no division is made from it.
    @Test func nothingDrawnIsNotAPicture() {
        #expect(!SplitLook.isDrawn(rgba: [UInt8](repeating: 0, count: 64)))
        #expect(SplitLook.isDrawn(rgba: [0, 0, 0, 255]))
        #expect(!SplitLook.isDrawn(rgba: []))
        let clear = CIImage(color: .clear).cropped(to: CGRect(x: 0, y: 0, width: 40, height: 40))
        #expect(SplitLook.mask(for: clear, context: CIContext(), subject: nil) == nil)
    }

    /// Top and bottom, through the whole path: a picture dark above and bright below is divided so, and the subject's table
    /// lands on the dark top. A mask turned upside down anywhere on the way would put it at the bottom.
    @Test func theDivisionIsNotUpsideDown() throws {
        let extent = CGRect(x: 0, y: 0, width: 120, height: 200)
        let bright = CIImage(color: CIColor(red: 0.85, green: 0.85, blue: 0.85)).cropped(to: extent)
        let dark = CIImage(color: CIColor(red: 0.04, green: 0.04, blue: 0.04)).cropped(to: CGRect(x: 0, y: 100, width: 120, height: 100))
        let picture = dark.composited(over: bright) // Core Image counts up from the bottom: the dark half is the top
        let context = CIContext()
        let seen = try #require(LookScopes.pixels(picture, context: context))
        #expect(seen.bytes[(20 * seen.width + 60) * 4] < 40 && seen.bytes[(180 * seen.width + 60) * 4] > 180, "rows are read top first")
        let mask = try #require(SplitLook.mask(for: picture, context: context, subject: nil))
        let front = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent)
        let back = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: extent)
        let joined = try #require(LookScopes.pixels(SplitLook.blend(front: front, back: back, mask: mask, extent: extent), context: context))
        let top = (20 * joined.width + 60) * 4, bottom = (180 * joined.width + 60) * 4
        #expect(joined.bytes[top] > 230 && joined.bytes[top + 2] < 25, "the dark top takes the subject's table")
        #expect(joined.bytes[bottom + 2] > 230 && joined.bytes[bottom] < 25, "the bright bottom takes the background's")
        // And a subject mask given as a picture (Vision's way) keeps its rows too.
        let upper = try grey({ _, y in y < 32 ? 255 : 0 })
        let viaSubject = try #require(LookScopes.pixels(SplitLook.blend(front: front, back: back, mask: upper, extent: extent), context: context))
        #expect(viaSubject.bytes[top] > 230 && viaSubject.bytes[bottom + 2] > 230)
    }

    @Test func aLargePictureIsDividedAtTheWorkingSize() throws {
        let picture = CIImage(color: CIColor(red: 0.1, green: 0.1, blue: 0.1)).cropped(to: CGRect(x: 10, y: 20, width: 4000, height: 2000))
        let mask = try #require(SplitLook.mask(for: picture, context: CIContext(), subject: { _ in throw VisionCutout.Failure.nothingFound }))
        #expect(mask.width == Int(SplitLook.workSide) && mask.height == Int(SplitLook.workSide) / 2)
        #expect(SplitLook.coverage(try #require(SplitLook.grey(mask))) > 0.99, "a dark picture is all subject")
    }

    @Test func theTwoPartsAreJoinedByTheMask() throws {
        let extent = CGRect(x: 0, y: 0, width: 200, height: 100)
        let front = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent)
        let back = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: extent)
        let mask = try grey { x, _ in x < 32 ? 255 : 0 }
        let joined = SplitLook.blend(front: front, back: back, mask: mask, extent: extent)
        #expect(joined.extent == extent)
        let pixels = try #require(LookScopes.pixels(joined, context: CIContext()))
        func at(_ x: Int, _ y: Int) -> [UInt8] { Array(pixels.bytes[(y * pixels.width + x) * 4..<(y * pixels.width + x) * 4 + 3]) }
        #expect(at(20, 50)[0] > 240 && at(20, 50)[2] < 15)
        #expect(at(180, 50)[2] > 240 && at(180, 50)[0] < 15)
    }

    /// Through the engine: a look whose two tables differ draws neither table alone on a real photo, and the same look
    /// without the second table draws the first.
    @Test func theEngineDrawsBothTablesOnAPhoto() async throws {
        let engine = FilterEngine()
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let photo = try #require(await engine.load(try Data(contentsOf: url)))
        let id = "user-split-test"
        let front = try CubeLUTParser().parse(Self.cube(back: false), identifier: id, name: "Two")
        let inverted = "LUT_3D_SIZE 2\n1 1 1\n0 1 1\n1 0 1\n0 0 1\n1 1 0\n0 1 0\n1 0 0\n0 0 0\n"
        let back = try CubeLUTParser().parse(inverted, identifier: id, name: "Two")
        func bytes(_ look: FilterLook) async throws -> [UInt8] {
            let image = try #require(await engine.preview(photo, look: look, side: 300)?.cgImage)
            return try #require(LookScopes.pixels(CIImage(cgImage: image), context: CIContext())).bytes
        }
        let one = try await bytes(FilterLook(id: id, name: "Two", group: nil, cube: front))
        let other = try await bytes(FilterLook(id: id + "-b", name: "Two", group: nil, cube: back))
        let both = try await bytes(FilterLook(id: id + "-c", name: "Two", group: nil, cube: front, back: back))
        #expect(one.count == both.count && other.count == both.count)
        func share(_ a: [UInt8], _ b: [UInt8]) -> Double {
            var same = 0
            for k in stride(from: 0, to: a.count, by: 4) {
                var gap = 0
                for c in 0..<3 { gap += abs(Int(a[k + c]) - Int(b[k + c])) }
                if gap < 24 { same += 1 }
            }
            return Double(same) / Double(a.count / 4)
        }
        // A movie's still is not divided: the movie itself takes the subject's table alone.
        var poster = photo
        poster.isPoster = true
        let image = try #require(await engine.preview(poster, look: FilterLook(id: id + "-c", name: "Two", group: nil, cube: front, back: back), side: 300)?.cgImage)
        let still = try #require(LookScopes.pixels(CIImage(cgImage: image), context: CIContext())).bytes
        #expect(share(still, one) > 0.99, "a poster is drawn with the first table only")
        let asFront = share(both, one), asBack = share(both, other)
        #expect(asFront > 0.02, "some of the photo takes the subject's table (\(asFront))")
        #expect(asBack > 0.02, "some of the photo takes the background's table (\(asBack))")
    }

    /// A photo whose division cannot be made is not saved with one table: the save says so (AGENTS.md: failures are reported).
    @Test func aSaveThatCannotDivideFailsAndSaysSo() async throws {
        let engine = FilterEngine()
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let loaded = try #require(await engine.load(try Data(contentsOf: url)))
        // Nothing to divide from: the preview the division is made on is empty.
        let photo = FilterEngine.Photo(source: loaded.source, preview: CIImage.empty(), thumbnail: loaded.thumbnail, faces: loaded.faces,
                                       previewColors: loaded.previewColors, info: loaded.info)
        let id = "user-split-fail"
        let front = try CubeLUTParser().parse(Self.cube(back: false), identifier: id, name: "Two")
        let look = FilterLook(id: id, name: "Two", group: nil, cube: front, back: front)
        await #expect(throws: FilterEngine.PhotoError.notDivided) { _ = try await engine.export(photo, look: look) }
        // An ordinary look saves as before.
        let saved = try await engine.export(photo, look: FilterLook(id: id + "-one", name: "One", group: nil, cube: front))
        ExportFiles.discard(saved)
    }
}
