import Foundation
import Testing
@testable import BOKKIFilter

struct ExportGateTests {
    @Test func beginRefusesWhileHeldAndWorksAgainAfterEnd() async {
        let gate = ExportGate()
        #expect(await gate.isBusy == false)
        #expect(await gate.begin())
        #expect(await gate.isBusy)
        #expect(await gate.begin() == false)
        await gate.end()
        #expect(await gate.isBusy == false)
        #expect(await gate.begin())
    }

    @Test func concurrentCallersGetExactlyOneYes() async {
        let gate = ExportGate()
        let yes = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<20 { group.addTask { await gate.begin() } }
            var count = 0
            for await granted in group where granted { count += 1 }
            return count
        }
        #expect(yes == 1)
    }
}

struct ApplyLookIntentTests {
    @Test func strengthFractionClampsAndMatchesTheSlider() {
        #expect(ApplyLookIntent.strengthFraction(100) == 1)
        #expect(ApplyLookIntent.strengthFraction(0) == 0)
        #expect(ApplyLookIntent.strengthFraction(50) == 0.5)
        #expect(ApplyLookIntent.strengthFraction(-20) == 0)
        #expect(ApplyLookIntent.strengthFraction(250) == 1)
        #expect(ApplyLookIntent.strengthFraction(.nan) == 0)
        // The app's slider at 7 of 10 is intensity 0.7: 70 % is the same.
        #expect(abs(ApplyLookIntent.strengthFraction(70) - EditorModel.intensity(forStrength: 7)) < 1e-9)
    }

    @Test func outputNameIsSafeAndKeepsLookAndInput() {
        #expect(ApplyLookIntent.outputName(for: "IMG_0001.HEIC", look: "Paris") == "BOKKI-IMG_0001-Paris")
        #expect(ApplyLookIntent.outputName(for: "a/b:c.mov", look: "Gold Hour") == "BOKKI-a-b-c-Gold Hour")
        #expect(ApplyLookIntent.outputName(for: "", look: "") == "BOKKI-Item-Look")
    }

    @Test func lookQueryFindsOriginalAndRealLooksAndNothingElse() async throws {
        let query = LookQuery()
        let all = try await query.suggestedEntities()
        #expect(all.first?.id == "original")
        #expect(all.count > 1)
        #expect(try await query.entities(for: ["original"]).map(\.id) == ["original"])
        let real = try #require(all.dropFirst().first)
        let found = try await query.entities(for: [real.id])
        #expect(found.map(\.id) == [real.id])
        #expect(found.first?.name == real.name)
        #expect(try await query.entities(for: ["no-such-look", ""]).isEmpty)
    }

    @Test func failureNoteIsSilentOnlyWhenEverythingWorked() {
        #expect(ApplyLookIntent.failureNote(failed: 0, total: 3, reason: nil) == nil)
        #expect(ApplyLookIntent.failureNote(failed: 1, total: 3, reason: nil) == "1 of 3 files could not be filtered and is left out.")
        #expect(ApplyLookIntent.failureNote(failed: 2, total: 5, reason: "Not enough space.")
                == "2 of 5 files could not be filtered and are left out. Not enough space.")
    }

    @Test func refusesWhenAccessHasExpiredAndReleasesTheGate() async {
        let gate = ExportGate()
        var ran = false
        do {
            _ = try await ApplyLookIntent.guarded(gate: gate, allowsExport: { false }) { ran = true }
            Issue.record("should have thrown")
        } catch ApplyLookError.notAllowed {
        } catch {
            Issue.record("wrong error \(error)")
        }
        #expect(!ran)
        #expect(await gate.isBusy == false)
    }

    @Test func refusesWhileTheAppIsSaving() async {
        let gate = ExportGate()
        #expect(await gate.begin())
        var ran = false
        do {
            _ = try await ApplyLookIntent.guarded(gate: gate, allowsExport: { true }) { ran = true }
            Issue.record("should have thrown")
        } catch ApplyLookError.busy {
        } catch {
            Issue.record("wrong error \(error)")
        }
        #expect(!ran)
        // The other holder still has it.
        #expect(await gate.isBusy)
    }

    @Test func runsAndReleasesTheGateWhenAllowed() async throws {
        let gate = ExportGate()
        let value = try await ApplyLookIntent.guarded(gate: gate, allowsExport: { true }) { 42 }
        #expect(value == 42)
        #expect(await gate.isBusy == false)
    }

    @Test func bodyFailureReleasesTheGate() async {
        struct Boom: Error {}
        let gate = ExportGate()
        _ = try? await ApplyLookIntent.guarded(gate: gate, allowsExport: { true }) { throw Boom() }
        #expect(await gate.isBusy == false)
    }
}

struct IntentCleanupTests {
    @Test func aLookIsCheckedByNameBeforeAnyCubeIsRead() {
        let catalog = [LookEntity(id: "original", name: "Original"), LookEntity(id: "a", name: "A")]
        #expect(ApplyLookIntent.isKnown("a", in: catalog))
        #expect(!ApplyLookIntent.isKnown("gone", in: catalog))
    }

    @Test func onlyShortcutResultsOlderThanTheLifetimeAreRemoved() throws {
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory.appendingPathComponent("intent-clean-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: folder) }
        let old = folder.appendingPathComponent("\(ExportFiles.intentFolderPrefix)old")
        let fresh = folder.appendingPathComponent("\(ExportFiles.intentFolderPrefix)fresh")
        let editor = folder.appendingPathComponent("\(ExportFiles.folderPrefix)editor")
        for url in [old, fresh, editor] { try fileManager.createDirectory(at: url, withIntermediateDirectories: true) }
        let now = Date()
        try fileManager.setAttributes([.creationDate: now.addingTimeInterval(-7200)], ofItemAtPath: old.path)
        try fileManager.setAttributes([.creationDate: now.addingTimeInterval(-7200)], ofItemAtPath: editor.path)

        ExportFiles.removeIntentOutputs(in: folder, olderThan: ExportFiles.intentOutputLifetime, now: now)

        #expect(!fileManager.fileExists(atPath: old.path))
        #expect(fileManager.fileExists(atPath: fresh.path))
        // The editor's own exports are left to the launch cleanup.
        #expect(fileManager.fileExists(atPath: editor.path))
    }
}
