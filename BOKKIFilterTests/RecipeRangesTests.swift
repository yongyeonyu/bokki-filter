import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// The app keeps a recipe inside the same bounds the server clamps to (Shared/recipe-ranges.json), so a look shared on the
/// Filter Market comes back as it was made.
struct RecipeRangesTests {
    private struct Ranges: Decodable {
        let maxBands: Int
        let fields: [String: [Double]]
        let integers: [String]
        let band: [String: [Double]]
        let toneCurve: Curve
        struct Curve: Decodable { let points: Int; let range: [Double] }
    }

    private func ranges() throws -> Ranges {
        let url = try #require(Bundle(for: RangesToken.self).url(forResource: "recipe-ranges", withExtension: "json"))
        return try JSONDecoder().decode(Ranges.self, from: Data(contentsOf: url))
    }

    /// The recipe with one field (or one field of its one band) set to `value`, through `CustomRecipe.sanitized`, as JSON.
    private func cleaned(_ key: String, _ value: Double, inBand: Bool = false) throws -> [String: Any] {
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(CameraLUTRecipe(bands: [.init(hue: 30, full: 20, fade: 40)]))) as? [String: Any])
        if inBand {
            var bands = try #require(object["bands"] as? [[String: Any]])
            bands[0][key] = value
            object["bands"] = bands
        } else {
            object[key] = value
        }
        let recipe = try JSONDecoder().decode(CameraLUTRecipe.self, from: JSONSerialization.data(withJSONObject: object))
        let out = try JSONEncoder().encode(CustomRecipe.sanitized(recipe))
        return try #require(JSONSerialization.jsonObject(with: out) as? [String: Any])
    }

    @Test func everyFieldIsHeldInsideTheSharedBounds() throws {
        let r = try ranges()
        for (key, bound) in r.fields {
            let high = try #require(try cleaned(key, 1e9)[key] as? Double, "\(key) is kept")
            let low = try #require(try cleaned(key, -1e9)[key] as? Double)
            #expect(high == bound[1], "\(key) high: \(high)")
            #expect(low == bound[0], "\(key) low: \(low)")
        }
    }

    @Test func everyBandFieldIsHeldInsideTheSharedBounds() throws {
        for (key, bound) in try ranges().band {
            let bands = try #require(try cleaned(key, 1e9, inBand: true)["bands"] as? [[String: Any]])
            #expect(bands.first?[key] as? Double == bound[1], "\(key)")
        }
    }

    @Test func stepCountsAreWholeAndTheBandCountMatches() throws {
        let r = try ranges()
        #expect(try cleaned("hueSteps", 3.6)["hueSteps"] as? Double == 4)
        #expect(try cleaned("toneSteps", 2.2)["toneSteps"] as? Double == 2)
        #expect(r.maxBands == CameraLUTRecipe.maximumBands)
        #expect(Set(r.integers).isSuperset(of: ["hueSteps", "toneSteps", "attractors"]))
    }

    @Test func theCurveIsHeldInsideTheSharedBounds() throws {
        let r = try ranges()
        #expect(r.toneCurve.points == CameraLUTRecipe.curvePoints)
        #expect(r.toneCurve.range[1] == CustomRecipe.curveLimit && r.toneCurve.range[0] == -CustomRecipe.curveLimit)
        var recipe = CameraLUTRecipe()
        recipe.toneCurve = [0.1, 9, -9]
        #expect(CustomRecipe.sanitized(recipe).toneCurve == [0.1, 0.3, -0.3, 0, 0, 0, 0])
        recipe.toneCurve = [0, 0]
        #expect(CustomRecipe.sanitized(recipe).toneCurve.isEmpty)
    }
}

private final class RangesToken {}

struct StepMaskTests {
    @Test func zeroKeepsEveryStepAndSwitchingOneLeavesTheRest() {
        #expect((0..<6).allSatisfy { AdvancedColor.keeps($0, mask: 0) })
        let one = AdvancedColor.toggled(2, mask: 0, count: 6)
        #expect(one == 0b111011)
        #expect(!AdvancedColor.keeps(2, mask: one) && AdvancedColor.keeps(3, mask: one))
        #expect(AdvancedColor.toggled(2, mask: one, count: 6) == 0, "every step kept again is 0")
    }

    @Test func rangesAreNamedByTheNearestChartColour() {
        #expect(AdvancedColor.rangeName(hue: 30) == "Red")
        #expect(AdvancedColor.rangeName(hue: 350) == "Red" || AdvancedColor.rangeName(hue: 350) == "Magenta")
        #expect(AdvancedColor.rangeName(hue: 260) == "Blue")
    }
}

/// Shared/base-looks.json is what the server checks a share and a points unlock against: which bundled looks there are, and
/// which of them are PRO (the only ones 200 points open). It is made from the engine's list and the app's PRO rule; this test
/// fails when either has moved, and with `TEST_RUNNER_BOKKI_BASE_PRO_OUT=<file>` it writes the PRO ids for
/// `Scripts/make_base_looks.py --pro <file>`.
struct BaseLooksFileTests {
    private struct File: Decodable {
        struct Look: Decodable { let id: String; let pro: Bool? }
        let looks: [Look]
    }

    private func file() throws -> File {
        let url = try #require(Bundle(for: BaseLooksToken.self).url(forResource: "base-looks", withExtension: "json"))
        return try JSONDecoder().decode(File.self, from: Data(contentsOf: url))
    }

    @Test func theProFlagsAreTheAppsOwnRule() throws {
        let proIDs = try file().looks.map(\.id).filter { ProLooks.isPro(identifier: $0) }
        if let out = ProcessInfo.processInfo.environment["BOKKI_BASE_PRO_OUT"] {
            try JSONEncoder().encode(proIDs).write(to: URL(fileURLWithPath: out))
        }
        for look in try file().looks {
            #expect(look.pro == proIDs.contains(look.id), "\(look.id): run Scripts/make_base_looks.py --pro again")
        }
    }

    /// Every look the app shows is in the file. The file also lists the engine's formula-only looks (no cube file, high
    /// performance), which this app does not load: a share can't be made on them from here, and nothing else reads them.
    @Test func everyLookTheAppShowsIsInTheFile() throws {
        let ids = Set(try file().looks.map(\.id))
        let bundled = Set(FilterEngine.loadLooks().map(\.id).filter { $0.hasPrefix("shotguide-") })
        #expect(bundled.isSubset(of: ids), "missing from the file: \(bundled.subtracting(ids).sorted())")
    }
}

private final class BaseLooksToken {}
