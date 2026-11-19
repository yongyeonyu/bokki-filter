import CameraLUTRender
import Foundation

/// A project: what the person has worked on, kept in the app's own folder (PRO). Photos and videos from Files are copied in; a
/// video from the Photos library is only named (its library identifier), so a project does not hold a second copy of it.
struct ProjectFile: Codable, Equatable, Sendable {
    struct Item: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case file, library }
        var kind: Kind
        /// For a copied item: its name inside the project's folder.
        var file: String?
        /// For a library item: `PHAsset.localIdentifier`.
        var libraryID: String?
        var isMovie: Bool
    }

    static let currentVersion = 1
    static let itemLimit = 200

    var version = ProjectFile.currentVersion
    var name: String
    var savedAt: Date
    var items: [Item]
    /// Which item was open.
    var position: Int
    var lookID: String
    var strength: Double
    var usesFaces: Bool
    var light: LightEffects
    /// The recipe of the open look when the person can change it (the custom slot or a named custom look).
    var recipe: CameraLUTRecipe?
}

enum Projects {
    /// Where the projects are. Tests point this at a temporary folder.
    nonisolated(unsafe) static var root: URL = {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Projects", isDirectory: true)
    }()

    static let fileName = "project.json"

    struct Summary: Identifiable, Equatable, Sendable {
        let id: String
        let name: String
        let savedAt: Date
        let count: Int
    }

    /// The name the person typed: trimmed, at most 40 characters, never empty.
    static func cleanName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Project" : String(trimmed.prefix(40))
    }

    /// A folder name this app made: a UUID. Nothing else is read as a project.
    static func isProjectID(_ id: String) -> Bool { UUID(uuidString: id) != nil }

    /// A name inside the project's folder, as this app writes them ("item-3.heic"): no path, no hidden file.
    static func isItemFile(_ name: String) -> Bool {
        guard name.hasPrefix("item-"), name.count <= 24 else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == ".") } && !name.contains("..")
    }

    static func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    /// What a project file read from disk is allowed to say: it is not trusted.
    static func sanitized(_ file: ProjectFile) -> ProjectFile? {
        guard file.version == ProjectFile.currentVersion, !file.items.isEmpty else { return nil }
        var clean = file
        clean.name = cleanName(file.name)
        clean.items = file.items.prefix(ProjectFile.itemLimit).filter { item in
            switch item.kind {
            case .file: item.file.map(isItemFile) ?? false
            case .library: !(item.libraryID ?? "").isEmpty && (item.libraryID?.count ?? 0) <= 256
            }
        }
        guard !clean.items.isEmpty else { return nil }
        clean.position = min(max(file.position, 0), clean.items.count - 1)
        clean.strength = file.strength.isFinite ? min(max(file.strength, 1), 10) : 10
        clean.light = file.light.sanitized
        clean.recipe = file.recipe.map(CustomRecipe.sanitized)
        if clean.lookID.count > 80 { clean.lookID = plainLook.id }
        return clean
    }

    static func write(_ file: ProjectFile, id: String) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        try encoder.encode(file).write(to: folder(id).appendingPathComponent(fileName), options: .atomic)
    }

    static func read(_ id: String) -> ProjectFile? {
        guard isProjectID(id), let data = try? Data(contentsOf: folder(id).appendingPathComponent(fileName)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(ProjectFile.self, from: data) else { return nil }
        return sanitized(file)
    }

    /// Newest first. A folder that does not read is left out.
    static func list() -> [Summary] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.compactMap { id in
            read(id).map { Summary(id: id, name: $0.name, savedAt: $0.savedAt, count: $0.items.count) }
        }.sorted { $0.savedAt > $1.savedAt }
    }

    static func delete(_ id: String) {
        guard isProjectID(id) else { return }
        try? FileManager.default.removeItem(at: folder(id))
    }

    /// The file of a copied item, if it is there.
    static func url(of item: ProjectFile.Item, in id: String) -> URL? {
        guard item.kind == .file, let name = item.file, isItemFile(name) else { return nil }
        let url = folder(id).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}
