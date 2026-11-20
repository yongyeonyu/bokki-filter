import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

/// One-off: the three official Filter Market looks, rendered by the app's own engine. Runs only with
/// TEST_RUNNER_BOKKI_SEED_OUT=<folder>; writes <name>-after.jpg, <name>-before.jpg and <name>.json (the market recipe).
@MainActor
struct MarketSeedTests {
    static var seeds: [(name: String, recipe: CameraLUTRecipe)] {
        var busan = CameraLUTRecipe()
        busan.shadowWarmth = -0.08; busan.shadowTint = -0.06
        busan.highlightWarmth = 0.07; busan.highlightTint = 0.05
        busan.contrast = 0.18; busan.baseChroma = 1.15; busan.shadows = 0.04
        var incheon = CameraLUTRecipe()
        incheon.warmth = -0.045; incheon.contrast = 0.28; incheon.baseChroma = 0.62
        incheon.highlightTint = 0.02; incheon.exposure = -0.12; incheon.shadows = -0.04
        var daegu = CameraLUTRecipe()
        daegu.shadows = 0.13; daegu.highlights = -0.09; daegu.contrast = -0.18
        daegu.baseChroma = 0.78; daegu.tint = -0.025; daegu.warmth = 0.02
        return [("Busan", busan), ("Incheon", incheon), ("Daegu", daegu)]
    }

    @Test func renderTheOfficialSeeds() async throws {
        guard let out = ProcessInfo.processInfo.environment["BOKKI_SEED_OUT"] else { return }
        let folder = URL(fileURLWithPath: out, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.seed.\(UUID().uuidString)"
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
        let url = try #require(EditorModel.sampleURLs().first { $0.lastPathComponent.hasPrefix("sample-photo") })
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try Data(contentsOf: url)))
        let before = try #require(await engine.preview(photo, look: plainLook))
        let beforeJPEG = try #require(MarketPhoto.jpeg(from: before))
        for seed in Self.seeds {
            let look = try #require(UserLooks.createCustom(name: seed.name, recipe: seed.recipe, base: nil))
            UserLooks.installSavedRecipes()
            let after = try #require(await engine.preview(photo, look: look))
            try #require(MarketPhoto.jpeg(from: after)).write(to: folder.appendingPathComponent("\(seed.name)-after.jpg"))
            try beforeJPEG.write(to: folder.appendingPathComponent("\(seed.name)-before.jpg"))
            try EditorModel.marketRecipe(seed.recipe, finish: nil).write(to: folder.appendingPathComponent("\(seed.name).json"))
        }
    }
}
