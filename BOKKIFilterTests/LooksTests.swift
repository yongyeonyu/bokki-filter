import CameraLUTRender
import Foundation
import Testing
@testable import BOKKIFilter

struct LoadLooksTests {
    @Test func originalComesFirstAndCitiesHaveGroups() {
        let looks = FilterEngine.loadLooks()
        #expect(looks.first?.id == "original")
        #expect(looks.first?.cube == nil)
        #expect(looks.count > 1)
        #expect(looks.dropFirst().allSatisfy { $0.group != nil && $0.cube != nil })
        #expect(Set(looks.map(\.id)).count == looks.count)
    }

    @Test func everyGroupHasLooks() {
        let looks = FilterEngine.loadLooks()
        for name in CameraLUTPresets.groupNames {
            #expect(looks.contains { $0.group == name }, "no looks in \(name)")
        }
    }
}

@Suite(.serialized)
struct UserLooksTests {
    private static let cube = """
    TITLE "Round Trip"
    LUT_3D_SIZE 2
    0 0 0
    1 0 0
    0 1 0
    1 1 0
    0 0 1
    1 0 1
    0 1 1
    1 1 1
    """

    @Test func importedLookSurvivesARestart() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-test-\(UUID().uuidString)", isDirectory: true)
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
        let file = root.appendingPathComponent("round.cube")
        try Self.cube.write(to: file, atomically: true, encoding: .utf8)

        let look = try UserLooks.importCube(from: file)
        #expect(look.name == "Round Trip")
        #expect(look.group == UserLooks.groupName)

        let reloaded = UserLooks.loadImported()
        #expect(reloaded.map(\.id) == [look.id])
        #expect(reloaded.first?.name == "Round Trip")

        UserLooks.remove(look.id)
        #expect(UserLooks.loadImported().isEmpty)
    }

    /// A cube file with a table for the background keeps it through import and the next launch; a broken one is an ordinary cube.
    @Test func aSecondTableSurvivesImportAndReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-test-\(UUID().uuidString)", isDirectory: true)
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
        let rows = ["0 0 0", "1 0 0", "0 1 0", "1 1 0", "0 0 1", "1 0 1", "0 1 1", "1 1 1"]
        let whole = Self.cube + "\n" + rows.reversed().map { "\(SplitLook.marker) \($0)" }.joined(separator: "\n") + "\n"
        let file = root.appendingPathComponent("two.cube")
        try whole.write(to: file, atomically: true, encoding: .utf8)
        let look = try UserLooks.importCube(from: file)
        #expect(look.name == "Round Trip")
        #expect(look.back?.values.count == 8)
        #expect(look.back?.values.first?.red == 1 && look.cube?.values.first?.red == 0)
        #expect(UserLooks.loadImported().first?.back?.values.count == 8)

        // A file that means to carry the table and whose table does not pass is refused with the reason, and nothing is kept.
        let outOfRange = Self.cube + "\n" + rows.map { _ in "\(SplitLook.marker) 9 9 9" }.joined(separator: "\n") + "\n"
        let short = Self.cube + "\n\(SplitLook.marker) 0 0 0\n"
        let kept = UserLooks.loadImported().count
        for (name, text) in [("range.cube", outOfRange), ("short.cube", short)] {
            let broken = root.appendingPathComponent(name)
            try text.write(to: broken, atomically: true, encoding: .utf8)
            #expect(throws: UserLooks.ImportError.backgroundTable, "\(name)") { try UserLooks.importCube(from: broken) }
        }
        #expect(UserLooks.loadImported().count == kept)
        #expect(UserLooks.ImportError.backgroundTable.errorDescription?.contains("background") == true)
    }

    @Test func notACubeIsRejected() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-test-\(UUID().uuidString)", isDirectory: true)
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
        let file = root.appendingPathComponent("bad.cube")
        try "LUT_1D_SIZE 4\n0 0 0".write(to: file, atomically: true, encoding: .utf8)
        #expect(throws: UserLooks.ImportError.self) { try UserLooks.importCube(from: file) }
    }

    @Test func aCubeThatCannotBeWrittenSaysSoNotThatItIsBroken() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("looks-test-\(UUID().uuidString)", isDirectory: true)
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
        // A file where the looks folder should be: the copy cannot be written.
        try Data().write(to: root.appendingPathComponent("ImportedLooks"))
        let file = root.appendingPathComponent("round.cube")
        try Self.cube.write(to: file, atomically: true, encoding: .utf8)
        #expect(throws: UserLooks.ImportError.couldNotKeep) { try UserLooks.importCube(from: file) }
        #expect(UserLooks.ImportError.couldNotKeep.errorDescription?.contains("storage") == true)
        #expect(UserLooks.loadImported().isEmpty)
    }

    /// Chart 34 exports 33³ sRGB `.cube` files with the same TITLE ("BOKKI Photo Look v1"). Both must survive a restart with
    /// distinct IDs and their own tables, and removing one must leave the other intact.
    @Test func chartStyleDuplicateTitlesSurviveRestartWithDistinctIDs() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chart-looks-test-\(UUID().uuidString)", isDirectory: true)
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
        func makeChartCube(size: Int = 33, redShift: Double, blueShift: Double) -> String {
            var lines: [String] = []
            lines.reserveCapacity(size * size * size + 12)
            lines.append("# BOKKI Photo Look v1")
            lines.append("# Input: sRGB · BOKKI Filter / normalized full-range code values")
            lines.append("# Output: sRGB / normalized full range")
            lines.append("# Grid: \(size) / RGB red fastest")
            lines.append("TITLE \"BOKKI Photo Look v1\"")
            lines.append("LUT_3D_SIZE \(size)")
            lines.append("DOMAIN_MIN 0 0 0")
            lines.append("DOMAIN_MAX 1 1 1")
            let denom = Double(size - 1)
            for b in 0..<size {
                let bv = min(max(Double(b) / denom + blueShift, 0), 1)
                for g in 0..<size {
                    let gv = Double(g) / denom
                    for r in 0..<size {
                        let rv = min(max(Double(r) / denom + redShift, 0), 1)
                        lines.append(String(format: "%.6f %.6f %.6f", rv, gv, bv))
                    }
                }
            }
            return lines.joined(separator: "\n") + "\n"
        }

        let sunsetURL = root.appendingPathComponent("sunset.cube")
        let portraitURL = root.appendingPathComponent("portrait.cube")
        try makeChartCube(redShift: 0.18, blueShift: -0.15).write(to: sunsetURL, atomically: true, encoding: .utf8)
        try makeChartCube(redShift: -0.12, blueShift: 0.16).write(to: portraitURL, atomically: true, encoding: .utf8)

        let first = try UserLooks.importCube(from: sunsetURL)
        let second = try UserLooks.importCube(from: portraitURL)
        #expect(first.id != second.id)
        #expect(first.id.hasPrefix("user-") && second.id.hasPrefix("user-"))
        #expect(first.group == UserLooks.groupName && second.group == UserLooks.groupName)
        // Current policy uses TITLE for display name, so both show the same name in Yours.
        #expect(first.name == "BOKKI Photo Look v1" && second.name == "BOKKI Photo Look v1")

        let reloaded = UserLooks.loadImported()
        #expect(reloaded.count == 2)
        let reloadedFirst = try #require(reloaded.first { $0.id == first.id })
        let reloadedSecond = try #require(reloaded.first { $0.id == second.id })
        #expect(reloadedFirst.cube?.descriptor.size == 33 && reloadedSecond.cube?.descriptor.size == 33)
        #expect(reloadedFirst.cube?.values.first?.red != reloadedSecond.cube?.values.first?.red)
        #expect(reloadedFirst.cube?.values == first.cube?.values)
        #expect(reloadedSecond.cube?.values == second.cube?.values)

        UserLooks.remove(first.id)
        let afterRemovingFirst = UserLooks.loadImported()
        #expect(afterRemovingFirst.map(\.id) == [second.id])
        UserLooks.remove(second.id)
        #expect(UserLooks.loadImported().isEmpty)
    }
}

struct DecodedDefaultsTests {
    @Test func aValueIsDecodedOnceAndFollowsWrites() throws {
        let store = DecodedDefaults()
        let one = try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        let two = try #require(UserDefaults(suiteName: "test-\(UUID().uuidString)"))
        var made = 0
        #expect(store.value("k", in: one) { made += 1; return 1 } == 1)
        #expect(store.value("k", in: one) { made += 1; return 9 } == 1, "kept")
        #expect(made == 1)
        store.set(5, "k", in: one)
        #expect(store.value("k", in: one) { 0 } == 5, "a write is what is read next")
        #expect(store.value("k", in: two) { 7 } == 7, "another store is decoded on its own")
        store.set(Int?.none, "k", in: two)
        #expect(store.value("k", in: two) { 8 } == 8, "a forgotten key is decoded again")
    }
}
