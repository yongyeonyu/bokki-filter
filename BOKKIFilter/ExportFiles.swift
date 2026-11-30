import Foundation

/// Where saved photos and movies are made. Each export gets a folder of its own and a short unique name,
/// so one export never overwrites or collides with another.
enum ExportFiles {
    static let folderPrefix = "export-"

    /// A new, empty folder inside it, and the file's URL: `BOKKI-<look>-<short id>.<extension>`.
    static func makeURL(look: String, extension fileExtension: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(folderPrefix)\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(fileName(look: look, id: UUID().uuidString)).appendingPathExtension(fileExtension)
    }

    static func fileName(look: String, id: String) -> String {
        "BOKKI-\(safeName(look))-\(id.prefix(8))"
    }

    static let nameLimit = 80
    private static let unsafeCharacters = CharacterSet.controlCharacters
        .union(.newlines).union(.illegalCharacters)
        .union(CharacterSet(charactersIn: "/\\:*?\"<>|\u{FEFF}\u{200B}\u{200E}\u{200F}\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}"))

    /// Text that is safe in a file name: control and path characters become "-", spaces are tidied, a leading dot is dropped,
    /// the length is capped, and it is never empty.
    static func safeName(_ text: String, fallback: String = "Look") -> String {
        var cleaned = ""
        for scalar in text.unicodeScalars { cleaned.unicodeScalars.append(unsafeCharacters.contains(scalar) ? "-" : scalar) }
        cleaned = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let edge = CharacterSet(charactersIn: ". ")
        func trimmed(_ value: String) -> String { value.trimmingCharacters(in: edge) }
        cleaned = trimmed(String(trimmed(cleaned).prefix(nameLimit)))
        return cleaned.isEmpty ? fallback : cleaned
    }

    /// `name` in `folder`, or "name 2", "name 3"… when that file is already there. The extension stays on the end.
    static func uniqueURL(in folder: URL, stem: String, extension fileExtension: String) -> URL {
        func url(_ base: String) -> URL {
            let file = folder.appendingPathComponent(base)
            return fileExtension.isEmpty ? file : file.appendingPathExtension(fileExtension)
        }
        var target = url(stem)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = url("\(stem) \(number)")
            number += 1
        }
        return target
    }

    /// The same for a whole file name, split at its last dot.
    static func uniqueURL(in folder: URL, name: String) -> URL {
        let file = name as NSString
        return uniqueURL(in: folder, stem: file.deletingPathExtension, extension: file.pathExtension)
    }

    // MARK: Cleaning up

    private final class Busy: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        var isBusy: Bool { lock.withLock { count > 0 } }
        func change(_ by: Int) { lock.withLock { count = max(0, count + by) } }
    }

    private static let busy = Busy()

    /// An export is running: `removeAll` leaves every folder alone until it is over.
    static func beginExport() { busy.change(1) }
    static func endExport() { busy.change(-1) }

    /// Removes a file made by `makeURL` together with its folder.
    static func discard(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        if folder.lastPathComponent.hasPrefix(folderPrefix) {
            try? FileManager.default.removeItem(at: folder)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Earlier exports; run at launch. Does nothing while an export is running, so it never takes away a folder in use.
    /// A Shortcuts run's results are kept for their lifetime: Shortcuts may still be taking them when the app is opened.
    static func removeAll(in temporary: URL = FileManager.default.temporaryDirectory, now: Date = Date()) {
        guard !busy.isBusy else { return }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? []
        where name.hasPrefix(folderPrefix) && !name.hasPrefix(intentFolderPrefix) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
        removeIntentOutputs(in: temporary, olderThan: intentOutputLifetime, now: now)
    }

    /// The start of a Shortcuts run's output folder (`export-intent-<UUID>`).
    static let intentFolderPrefix = "\(folderPrefix)intent-"

    /// How long a Shortcuts run's results are kept for Shortcuts to take them.
    static let intentOutputLifetime: TimeInterval = 60 * 60

    /// Removes the Shortcuts output folders in `folder` that were made more than `lifetime` before `now`. Newer ones stay:
    /// another run's results may still be on their way to Shortcuts.
    static func removeIntentOutputs(in folder: URL, olderThan lifetime: TimeInterval, now: Date) {
        let fileManager = FileManager.default
        for name in (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(intentFolderPrefix) {
            let url = folder.appendingPathComponent(name, isDirectory: true)
            guard let made = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate,
                  now.timeIntervalSince(made) > lifetime else { continue }
            try? fileManager.removeItem(at: url)
        }
    }

    /// What a new file of about `bytes` needs free: a fifth more, and room to work.
    /// Saturates at `Int64.max`: a movie's estimate can be `Int64.max` itself (`VideoFilter.Plan.estimatedBytes`).
    static func roomNeeded(forBytes bytes: Int64) -> Int64 {
        let scaled = Double(max(bytes, 0)) * 1.2
        guard scaled < Double(Int64.max) else { return .max }
        let (room, overflow) = Int64(scaled).addingReportingOverflow(100_000_000)
        return overflow ? .max : room
    }

    /// The bytes a photo's re-encoded file may take, judged by its source: twice the source. A re-encode can come out larger
    /// (a small compressed JPEG or HEIC saved at full quality, a PNG with more pixels), and it is not known before it is made.
    static let photoOutputFactor: Int64 = 2
    static func photoBytesToReserve(sourceBytes: Int) -> Int64 {
        let (bytes, overflow) = Int64(max(sourceBytes, 0)).multipliedReportingOverflow(by: photoOutputFactor)
        return overflow ? .max : bytes
    }

    /// Throws `fileWriteOutOfSpace` when the temporary folder's volume cannot hold a file of about `bytes`.
    /// One check for a single export and for a batch.
    static func requireRoom(forBytes bytes: Int64) throws {
        let values = try FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let room = values.volumeAvailableCapacityForImportantUsage else { return }
        if room < roomNeeded(forBytes: bytes) { throw CocoaError(.fileWriteOutOfSpace) }
    }
}
