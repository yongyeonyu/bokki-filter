import CameraLUTRender
import CoreMedia
import CoreVideo
import Foundation
import Testing
@testable import BOKKIFilter

/// Looks and conversions fed with what a file or the device may hold: `.cube` files and saved recipes are not trusted, and
/// the Log curves are checked where they could go wrong.
@Suite(.serialized)
struct PhotoReviewLooksTests {
    // MARK: Harness

    /// Runs `body` with the user looks pointed at an empty folder and their own defaults.
    private func isolated<T>(_ body: (URL, UserDefaults) throws -> T) throws -> T {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        defer {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        return try body(root, defaults)
    }

    /// What importing `contents` does: the error, or nil when it was taken.
    private func importing(_ contents: Data) throws -> UserLooks.ImportError? {
        try isolated { root, _ in
            let file = root.appendingPathComponent("test.cube")
            try contents.write(to: file)
            do {
                _ = try UserLooks.importCube(from: file)
                return nil
            } catch let error as UserLooks.ImportError {
                return error
            }
        }
    }

    private static func cube(size: Int = 2, newline: String = "\n", header: String = "", value: (Int, Int, Int) -> String = { "\($0) \($1) \($2)" }) -> String {
        var rows: [String] = []
        for b in 0..<size { for g in 0..<size { for r in 0..<size { rows.append(value(r, g, b)) } } }
        return header + "LUT_3D_SIZE \(size)" + newline + rows.joined(separator: newline) + newline
    }

    private static func identityRow(size: Int) -> (Int, Int, Int) -> String {
        { r, g, b in
            let top = Double(size - 1)
            return "\(Double(r) / top) \(Double(g) / top) \(Double(b) / top)"
        }
    }

    // MARK: .cube files

    @Test(arguments: ["\n", "\r\n", "\r"])
    func everyLineEndingImports(newline: String) throws {
        let text = Self.cube(size: 2, newline: newline, header: "TITLE \"Ends\"" + newline, value: Self.identityRow(size: 2))
        #expect(try importing(Data(text.utf8)) == nil)
    }

    @Test func aByteOrderMarkAndTabsAndTrailingBlankLinesImport() throws {
        var text = "\u{FEFF}" + Self.cube(size: 2, value: { r, g, b in "\(r)\t\(g)\t\(b)" }) + "\n\n   \n"
        #expect(try importing(Data(text.utf8)) == nil)
        text = Self.cube(size: 2, value: { r, g, b in "  \(r)   \(g) \(b)  " })
        #expect(try importing(Data(text.utf8)) == nil)
    }

    @Test(arguments: ["nan", "NaN", "inf", "-inf", "infinity", "1e999", "1e-999x", "0x10"])
    func aNumberThatIsNotAFiniteValueIsRefused(token: String) throws {
        let text = Self.cube(size: 2, value: { r, g, b in r == 1 && g == 1 && b == 1 ? "\(token) 0.5 0.5" : "\(r) \(g) \(b)" })
        let error = try importing(Data(text.utf8))
        #expect(error != nil, "a cube holding \(token) must not be taken")
    }

    @Test func valuesFarOutsideZeroToOneAreRefused() throws {
        let text = Self.cube(size: 2, value: { r, g, b in r == 1 ? "50 0 0" : "\(r) \(g) \(b)" })
        #expect(try importing(Data(text.utf8)) == .unsupportedRange)
    }

    @Test func aDomainOtherThanZeroToOneIsRefused() throws {
        let text = Self.cube(size: 2, header: "DOMAIN_MIN 0 0 0\nDOMAIN_MAX 2 2 2\n", value: Self.identityRow(size: 2))
        #expect(try importing(Data(text.utf8)) == .unsupportedRange)
    }

    @Test func aCubeWithTooFewRowsOrJunkIsNotACube() throws {
        #expect(try importing(Data("LUT_3D_SIZE 2\n0 0 0\n1 1 1\n".utf8)) == .notACube)
        #expect(try importing(Data("hello".utf8)) == .notACube)
        #expect(try importing(Data()) == .notACube)
        #expect(try importing(Data([0xFF, 0xFE, 0x00, 0x01, 0x80, 0x81])) == .notACube)
    }

    @Test func aFileOverTheLimitIsRefusedWithoutBeingRead() throws {
        // 33 MB of comment lines: the size alone decides.
        let big = Data(repeating: UInt8(ascii: "#"), count: 33 * 1024 * 1024)
        #expect(try importing(big) == .tooLarge)
    }

    @Test func theLargestAllowedCubeStillImports() throws {
        let text = Self.cube(size: 65, value: Self.identityRow(size: 65))
        #expect(text.utf8.count < 32 * 1024 * 1024)
        #expect(try importing(Data(text.utf8)) == nil)
    }

    // MARK: Saved looks and recipes

    @Test func aStoredLookWithAFileNameThatLeavesTheFolderIsIgnored() throws {
        try isolated { root, defaults in
            // A real imported look, then a stored list that also names a path out of the folder and a file beside it.
            let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).cube")
            try Self.cube(size: 2, value: Self.identityRow(size: 2)).write(to: outside, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: outside) }
            let name = outside.deletingPathExtension().lastPathComponent
            let entries = #"[{"id":"../\#(name)","name":"Escaped"},{"id":"user-good/../../\#(name)","name":"Escaped 2"}]"#
            defaults.set(Data(entries.utf8), forKey: "bokki.filter.imported.v1")
            #expect(UserLooks.loadImported().isEmpty)
        }
    }

    @Test func aStoredRecipeIsBroughtBackInsideWhatTheSlidersCanSet() throws {
        var wild = CameraLUTRecipe()
        wild.baseChroma = 1e300
        wild.contrast = -50
        wild.warmth = .nan
        wild.tint = .infinity
        wild.shadows = 3
        wild.highlights = -3
        wild.exposure = 40
        wild.hueSteps = 5000
        wild.toneSteps = 100
        let clean = UserLooks.sanitized(wild)
        #expect(clean.baseChroma == UserLooks.Tuning.saturation.upperBound)
        #expect(clean.contrast == UserLooks.Tuning.contrast.lowerBound)
        #expect(clean.warmth == 0 && clean.tint == 0)
        #expect(clean.shadows == UserLooks.Tuning.shadows.upperBound)
        #expect(clean.highlights == UserLooks.Tuning.highlights.lowerBound)
        // Nothing the sliders cannot reach is kept.
        #expect(clean.exposure == 0 && clean.hueSteps == 0 && clean.toneSteps == 0 && clean.bands.isEmpty)
        // A recipe made with the sliders is unchanged.
        var made = CameraLUTRecipe()
        made.baseChroma = 1.4; made.contrast = 0.2; made.warmth = -0.02; made.tint = 0.01; made.shadows = 0.05; made.highlights = -0.05
        #expect(UserLooks.sanitized(made) == made)
    }

    @Test func savedRecipesAreSanitisedOnTheWayIn() throws {
        try isolated { _, defaults in
            let custom = CameraLUTRecipe.customIdentifier
            let json = #"{"\#(custom)":{"baseChroma":1e300,"exposure":30,"contrast":0.1}}"#
            defaults.set(Data(json.utf8), forKey: "bokki.filter.recipes.v1")
            defer { CameraLUTRecipe.setUserRecipe(nil, forIdentifier: custom) }
            UserLooks.installSavedRecipes()
            let installed = try #require(CameraLUTRecipe.recipe(forIdentifier: custom))
            // The custom slot is the colour editor's: every field is kept, inside the editor's own ranges.
            #expect(installed.baseChroma == 2.5)
            #expect(installed.exposure == 1.5)
            #expect(installed.contrast == 0.1)
        }
    }

    // MARK: Log curves and detection

    @Test func theAppleLogCurvesAreSmoothInRangeAndKeepTheirWholeSize() throws {
        let conversion = try #require(DLogConversion.appleLog)
        let curves = conversion.curves, output = try #require(conversion.outputCurves)
        #expect(curves.count == 3 && output.count == 3)
        for curve in curves + output {
            #expect(curve.count == 513)
            #expect(curve.allSatisfy { $0.isFinite && $0 >= 0 && $0 <= 1 })
            #expect(zip(curve, curve.dropFirst()).allSatisfy { $1 >= $0 })
        }
        // The decode curve reaches black only with the signal's black, and the output never reaches white (the shoulder).
        #expect(curves[0][0] == 0 && curves[0][1] == 0)
        #expect(output[0].last! <= 1)
        #expect(conversion.matrix.count == 9)
        for row in 0..<3 { #expect(abs(conversion.matrix[row * 3] + conversion.matrix[row * 3 + 1] + conversion.matrix[row * 3 + 2] - 1) < 2e-3) }
    }

    @Test func theEncodeAndDecodeAreInversesAboveBlackAndContinuousThroughTheJoin() {
        for p in stride(from: AppleLogCurve.pt + 0.01, through: 1.0, by: 0.01) {
            #expect(abs(AppleLogCurve.encode(AppleLogCurve.decode(p)) - p) < 1e-6)
        }
        let join = AppleLogCurve.pt
        #expect(abs(AppleLogCurve.decode(join - 1e-9) - AppleLogCurve.decode(join + 1e-9)) < 1e-6)
        // Mid grey 0.18 sits where Apple's paper has it (about 0.488), and full signal is far above white.
        #expect(abs(AppleLogCurve.encode(0.18) - 0.488) < 0.005)
        #expect(AppleLogCurve.decode(1) > 11 && AppleLogCurve.decode(1) < 13)
    }

    @Test func appleLog2GetsTheSameConversionAsAppleLogForNow() throws {
        let one = try #require(LogDetection.conversion(for: .appleLog))
        let two = try #require(LogDetection.conversion(for: .appleLog2))
        #expect(one.curves == two.curves && one.matrix == two.matrix)
    }

    @Test func aTrackWithSeveralFormatsIsFoundWhicheverCarriesTheTag() throws {
        func description(_ extensions: [String: Any]) throws -> CMFormatDescription {
            var made: CMFormatDescription?
            CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_HEVC, width: 64, height: 64,
                                           extensions: extensions as CFDictionary, formatDescriptionOut: &made)
            return try #require(made)
        }
        let plain = try description([:])
        let log = try description([kCMFormatDescriptionExtension_LogTransferFunction as String: kCMFormatDescriptionLogTransferFunction_AppleLog as String])
        #expect(LogDetection.kind(ofFormatDescriptions: [plain, log]) == .appleLog)
        #expect(LogDetection.kind(ofFormatDescriptions: [log, plain]) == .appleLog)
        #expect(LogDetection.kind(ofFormatDescriptions: [plain]) == nil)
        #expect(LogDetection.kind(ofFormatDescriptions: []) == nil)
    }
}
