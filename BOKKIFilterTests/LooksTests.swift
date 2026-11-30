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
