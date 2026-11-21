import AppIntents
import Foundation
import UniformTypeIdentifiers

// MARK: Look entity

/// A built-in look as Shortcuts shows it: the identifier the engine knows (`original`, `shotguide-pirate_gold` ...) and its name.
struct LookEntity: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Look")
    static let defaultQuery = LookQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(id: String, name: String) {
        self.id = id
        self.name = name
    }

    init(_ look: FilterLook) { self.init(id: look.id, name: look.name) }
}

/// Every built-in look, photo-only ones included (a movie given one of those fails with the app's own message).
struct LookQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LookEntity] {
        let wanted = Set(identifiers)
        return Self.catalog.filter { wanted.contains($0.id) }
    }

    func suggestedEntities() async throws -> [LookEntity] {
        Self.catalog
    }

    /// The names Shortcuts lists, read once per process: the cube files behind them are large, and the editor of an action asks
    /// for the list every time it opens.
    static let catalog: [LookEntity] = FilterEngine.loadLooks().map(LookEntity.init)

    /// The looks with their cubes, for a run that applies one.
    static func allLooks() -> [FilterLook] { FilterEngine.loadLooks() }
}

// MARK: Errors

enum ApplyLookError: Error, CustomLocalizedStringResourceConvertible {
    case busy
    case notAllowed
    case noFiles
    case unknownLook
    case failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .busy: "BOKKI Filter is busy saving. Try again in a moment."
        case .notAllowed: "Saving is locked. Open BOKKI Filter to unlock it, then run this again."
        case .noFiles: "There is nothing to filter. Add a photo or a movie."
        case .unknownLook: "This look is not available any more. Choose a look again."
        case .failed(let reason): "\(reason)"
        }
    }
}

// MARK: Intent

/// "Apply Look" in Shortcuts: photos and movies in, filtered photos and movies out, at the source's own quality.
///
/// It runs in the app's process with no UI, so it makes its own `FilterEngine` and uses one process-wide `Store` (`IntentStore`)
/// instead of reaching into the editor's state.
struct ApplyLookIntent: AppIntent {
    static let title: LocalizedStringResource = "Apply Look"
    static let description = IntentDescription(
        "Puts a BOKKI Filter look on photos and movies and gives back the new files, at the original quality.",
        categoryName: "Filters")

    /// Photos are made in the background. A movie takes long, so `perform()` asks to continue in the app when one is given.
    static var supportedModes: IntentModes { [.background, .foreground(.dynamic)] }

    @Parameter(title: "Files", description: "Photos and movies.", supportedContentTypes: [.image, .movie])
    var files: [IntentFile]

    @Parameter(title: "Look")
    var look: LookEntity

    @Parameter(title: "Strength", default: 100, inclusiveRange: (0, 100))
    var strength: Double

    @Parameter(title: "Protect Faces", default: true)
    var protectFaces: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Apply \(\.$look) to \(\.$files)") {
            \.$strength
            \.$protectFaces
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<[IntentFile]> & ProvidesDialog {
        guard !files.isEmpty else { throw ApplyLookError.noFiles }
        // The names are read once per process; the cubes are read only after the gate and the purchase check pass.
        guard Self.isKnown(look.id, in: LookQuery.catalog) else { throw ApplyLookError.unknownLook }
        let wanted = look.id
        let inputs = files
        let intensity = Self.strengthFraction(strength)
        let faces = protectFaces
        let hasMovie = inputs.contains { Self.isMovie($0) }

        let made = try await Self.guarded(
            gate: .shared,
            allowsExport: { await IntentStore.allowsExport() }
        ) {
            if hasMovie, systemContext.currentMode.canContinueInForeground {
                try await continueInForeground(IntentDialog("Applying the look to your movie. BOKKI Filter stays open until it is done."),
                                               alwaysConfirm: false)
            }
            guard let chosen = LookQuery.allLooks().first(where: { $0.id == wanted }) else { throw ApplyLookError.unknownLook }
            return try await Self.process(inputs, look: chosen, intensity: intensity, usesFaces: faces)
        }
        let note = Self.failureNote(failed: made.failedCount, total: inputs.count, reason: made.firstFailure)
        return .result(value: made.files, dialog: IntentDialog(stringLiteral: note ?? ""))
    }

    // MARK: Pure helpers

    /// Whether Shortcuts' saved look is still one the app has.
    static func isKnown(_ id: String, in catalog: [LookEntity]) -> Bool { catalog.contains { $0.id == id } }

    /// The strength slider as the app has it: 1...10 steps, `intensity = strength / 10`. A percent is the same scale ×10,
    /// so 100 % is intensity 1 (the slider's far end) and the result is clamped to 0...1.
    static func strengthFraction(_ percent: Double) -> Double {
        guard percent.isFinite else { return percent > 0 ? 1 : 0 }
        return EditorModel.intensity(forStrength: min(max(percent, 0), 100) / 10)
    }

    /// The name of an output without its extension: `BOKKI-<input name>-<look name>`, like a batch export in the app.
    static func outputName(for input: String, look: String) -> String {
        let stem = ExportFiles.safeName((input as NSString).deletingPathExtension, fallback: "Item")
        return "BOKKI-\(stem)-\(ExportFiles.safeName(look))"
    }

    /// What a run says when some files did not come out. Nil when every file worked (nothing to add to the result).
    static func failureNote(failed: Int, total: Int, reason: String?) -> String? {
        guard failed > 0 else { return nil }
        let head = failed == 1 ? "1 of \(total) files could not be filtered and is left out." : "\(failed) of \(total) files could not be filtered and are left out."
        guard let reason, !reason.isEmpty else { return head }
        return "\(head) \(reason)"
    }

    /// The new files, and what went wrong for the ones that are missing.
    struct Outcome {
        var files: [IntentFile]
        var failedCount: Int
        var firstFailure: String?
    }

    // MARK: Gate and access

    /// Takes the export gate, checks the trial or unlock, and runs `body`. The gate is given back on every path.
    static func guarded<T>(gate: ExportGate, allowsExport: () async -> Bool, body: () async throws -> T) async throws -> T {
        guard await gate.begin() else { throw ApplyLookError.busy }
        do {
            guard await allowsExport() else { throw ApplyLookError.notAllowed }
            let value = try await body()
            await gate.end()
            return value
        } catch {
            await gate.end()
            throw error
        }
    }

    // MARK: Work

    private static func isMovie(_ file: IntentFile) -> Bool {
        if let type = file.type { return type.conforms(to: .movie) }
        return UTType(filenameExtension: (file.filename as NSString).pathExtension)?.conforms(to: .movie) == true
    }

    /// Each file on its own through `BatchExport.run` (the app's path for one item), so each result is known by its input.
    /// The inputs' copies go when this returns; the outputs sit in an `export-intent-` folder that the next run (after an
    /// hour) or the launch cleanup removes.
    private static func process(_ inputs: [IntentFile], look: FilterLook, intensity: Double, usesFaces: Bool) async throws -> Outcome {
        ExportFiles.beginExport()
        defer { ExportFiles.endExport() }
        let fileManager = FileManager.default
        let temporary = fileManager.temporaryDirectory
        // Earlier runs' results: Shortcuts has long taken them, so they go now instead of waiting for the next launch.
        ExportFiles.removeIntentOutputs(in: temporary, olderThan: ExportFiles.intentOutputLifetime, now: Date())
        let inputFolder = temporary.appendingPathComponent("intent-in-\(UUID().uuidString)", isDirectory: true)
        let outputFolder = temporary.appendingPathComponent("\(ExportFiles.intentFolderPrefix)\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: inputFolder, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: outputFolder, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: inputFolder) }

        let engine = FilterEngine()
        var results: [IntentFile] = []
        var firstFailure: String?
        var failedCount = 0
        for (index, input) in inputs.enumerated() {
            do {
                try Task.checkCancellation()
                let source = try write(input, number: index, in: inputFolder)
                try ExportFiles.requireRoom(forBytes: Int64((try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
                let batch = try await BatchExport.run([source], look: look, intensity: intensity, usesFaces: usesFaces,
                                                      engine: engine, progress: { _ in })
                guard let made = batch.saved.first else {
                    throw ApplyLookError.failed(batch.failures.first?.reason ?? "This file could not be read.")
                }
                let name = outputName(for: input.filename, look: look.name)
                let target = uniqueURL(name: name, extension: made.pathExtension, in: outputFolder)
                // The batch folder is cleared when the next item starts, so the result moves out now.
                try fileManager.moveItem(at: made, to: target)
                let type = UTType(filenameExtension: target.pathExtension)
                results.append(IntentFile(fileURL: target, filename: target.lastPathComponent, type: type))
            } catch {
                if error is CancellationError || Task.isCancelled {
                    try? fileManager.removeItem(at: outputFolder)
                    throw CancellationError()
                }
                failedCount += 1
                if firstFailure == nil {
                    if case ApplyLookError.failed(let reason) = error { firstFailure = reason } else { firstFailure = ExportMessage.text(for: error) }
                }
            }
        }
        guard !results.isEmpty else {
            try? fileManager.removeItem(at: outputFolder)
            throw ApplyLookError.failed(firstFailure ?? "This file could not be read.")
        }
        return Outcome(files: results, failedCount: failedCount, firstFailure: firstFailure)
    }

    /// The input as a local file with a name and an extension the app's code recognises.
    private static func write(_ input: IntentFile, number: Int, in folder: URL) throws -> URL {
        var extensionName = (input.filename as NSString).pathExtension
        if extensionName.isEmpty { extensionName = input.type?.preferredFilenameExtension ?? "" }
        let stem = ExportFiles.safeName((input.filename as NSString).deletingPathExtension, fallback: "Item")
        var target = folder.appendingPathComponent("\(number)-\(stem)")
        if !extensionName.isEmpty { target.appendPathExtension(extensionName) }
        if let url = input.fileURL {
            try FileManager.default.copyItem(at: url, to: target)
        } else {
            try input.data.write(to: target, options: .atomic)
        }
        return target
    }

    private static func uniqueURL(name: String, extension fileExtension: String, in folder: URL) -> URL {
        var target = folder.appendingPathComponent(name).appendingPathExtension(fileExtension)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = folder.appendingPathComponent("\(name) \(number)").appendingPathExtension(fileExtension)
            number += 1
        }
        return target
    }
}

/// The store for runs with no window: one per process, asked again from the App Store at every run so that a purchase
/// or a refund made since the last run counts. Same rule as the editor's save: `Store.allowsExport()`.
@MainActor
enum IntentStore {
    private static let store = Store()

    static func allowsExport() async -> Bool {
        await store.refreshEntitlements()
        return await store.allowsExport()
    }
}

// MARK: Shortcuts

struct BokkiShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ApplyLookIntent(),
            phrases: [
                "Apply a look with \(.applicationName)",
                "Filter with \(.applicationName)",
            ],
            shortTitle: "Apply Look",
            systemImageName: "camera.filters")
    }
}
