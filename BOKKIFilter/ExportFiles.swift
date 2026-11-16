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
        let cleaned = look.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return "BOKKI-\(cleaned)-\(id.prefix(8))"
    }

    /// Removes a file made by `makeURL` together with its folder.
    static func discard(_ url: URL) {
        let folder = url.deletingLastPathComponent()
        if folder.lastPathComponent.hasPrefix(folderPrefix) {
            try? FileManager.default.removeItem(at: folder)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Earlier exports; run at launch and before a new single export.
    static func removeAll() {
        let temporary = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? [] where name.hasPrefix(folderPrefix) {
            try? FileManager.default.removeItem(at: temporary.appendingPathComponent(name))
        }
    }

    /// What a new file of about `bytes` needs free: a fifth more, and room to work.
    static func roomNeeded(forBytes bytes: Int64) -> Int64 { Int64(Double(max(bytes, 0)) * 1.2) + 100_000_000 }

    /// Throws `fileWriteOutOfSpace` when the temporary folder's volume cannot hold a file of about `bytes`.
    /// One check for a single export and for a batch.
    static func requireRoom(forBytes bytes: Int64) throws {
        let values = try FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let room = values.volumeAvailableCapacityForImportantUsage else { return }
        if room < roomNeeded(forBytes: bytes) { throw CocoaError(.fileWriteOutOfSpace) }
    }
}
