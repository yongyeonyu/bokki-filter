import CameraContracts
import CameraLUTRender
import Foundation
import ImageIO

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
        /// A batch photo with its own look, effects and layers; nil when it shares the project's.
        var edit: ProjectEdit?
        var creatorReference: Bool?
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
    /// The part of the photo that was chosen (Cut out): where it is and how much look each part takes. Photos only.
    var cutout: ProjectCutout?
    /// The RAW slider's boost when the open photo was a DNG / RAW; nil otherwise and in older projects.
    var rawBoost: Float?
    /// The one project the app keeps by itself; nil for a project the person saved.
    var auto: Bool?
    /// How many items past `itemLimit` were not kept when it was written; nil when none were, and in older projects.
    var leftOut: Int?
    /// Words, stickers, a drawing and a frame on a single photo; nil when there are none, and in older projects.
    var decor: Decoration?
    /// The RAW develop recipes known when it was written (BOKKI CAM's, and the RAW slider's own), so its RAWs open developed the
    /// same way in a later run. nil in older projects.
    var rawRecipes: [RawDevelopRecipe]?
    /// Single movie only. Never store the LUT itself or rescan the project's source.
    struct Movie: Codable, Equatable, Sendable {
        var slate: String?
        var convertsLog: Bool
        var trim: MovieTrim?
        var card: OsmoSlate? { slate.flatMap(OsmoSlate.init) }
    }
    var movie: Movie?
    /// Absent in projects created before scene-adaptive Seoul.
    var adaptiveSeoul: Bool?
    var sceneVersion: Int?
    var sceneEdition: FilterLook.SceneEdition {
        if let movie, movie.slate != nil {
            guard movie.card?.adaptive == true, !movie.convertsLog,
                  sceneVersion == FilterLook.SceneEdition.fiveCities.rawValue else { return .legacy }
            return .fiveCities
        }
        if let sceneVersion { return FilterLook.SceneEdition(rawValue: sceneVersion) ?? .legacy }
        return adaptiveSeoul == true ? .seoul : .legacy
    }
    /// The most recipes a project keeps.
    static let recipeLimit = 200
}

/// One batch photo's own choice. Its mask is a picture in the project's folder.
struct ProjectEdit: Codable, Equatable, Sendable {
    var lookID: String
    var strength: Double
    var usesFaces: Bool
    var light: LightEffects
    var cutout: ProjectCutout?
    var mask: String?

    var sanitized: ProjectEdit {
        ProjectEdit(lookID: lookID.count > 80 ? plainLook.id : lookID,
                    strength: strength.isFinite ? min(max(strength, 0), 10) : 10, usesFaces: usesFaces, light: light.sanitized,
                    cutout: cutout?.sanitized, mask: mask.flatMap { Projects.isMaskFile($0) ? $0 : nil })
    }
}

/// A project's cut-out: the mask is a picture kept in the project's folder, the rest is numbers and look names.
struct ProjectCutout: Codable, Equatable, Sendable {
    /// The one name the mask is kept under.
    static let maskFile = "cutout.png"

    var feather: Double
    var inside: Double
    var outside: Double
    /// The looks of the two parts when they differ from the project's look (the Selected part's look is the project's look).
    var insideLookID: String?
    var outsideLookID: String?
    /// The backdrop and the outline; nil in older projects and when there are none.
    var style: CutoutStyle?

    /// Every number inside the ranges the sheet allows, a look name no longer than a look id.
    var sanitized: ProjectCutout {
        func unit(_ v: Double, _ neutral: Double) -> Double { v.isFinite ? min(max(v, 0), 1) : neutral }
        func name(_ id: String?) -> String? { id.flatMap { $0.isEmpty || $0.count > 80 ? nil : $0 } }
        let range = Cutout.featherRange
        return ProjectCutout(feather: feather.isFinite ? min(max(feather, range.lowerBound), range.upperBound) : 0.02,
                             inside: unit(inside, 1), outside: unit(outside, 0),
                             insideLookID: name(insideLookID), outsideLookID: name(outsideLookID), style: style?.sanitized)
    }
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
        var isAuto = false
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

    /// The name of a batch photo's mask, by its place in the project.
    static func maskFile(_ index: Int) -> String { "cutout-\(index).png" }

    static func isMaskFile(_ name: String) -> Bool {
        guard name.hasPrefix("cutout-"), name.hasSuffix(".png") else { return false }
        let number = name.dropFirst(7).dropLast(4)
        return !number.isEmpty && number.count <= 3 && number.allSatisfy { $0.isASCII && $0.isNumber }
    }

    /// The name of the project the app keeps by itself.
    static let autoName = "Autosave"

    static func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    /// What a project file read from disk is allowed to say: it is not trusted.
    static func sanitized(_ file: ProjectFile) -> ProjectFile? { checked(file)?.file }

    /// `sanitized`, and how many of the file's items were left out (past `itemLimit`, or naming something this app does not
    /// write), so that opening can say so. The open item stays the same item, or the nearest one that is left.
    static func checked(_ file: ProjectFile) -> (file: ProjectFile, dropped: Int)? {
        guard file.version == ProjectFile.currentVersion, !file.items.isEmpty else { return nil }
        var clean = file
        clean.name = cleanName(file.name)
        let kept = file.items.enumerated().map { index, item in
            guard index < ProjectFile.itemLimit else { return false }
            switch item.kind {
            case .file: return item.file.map(isItemFile) ?? false
            case .library: return !(item.libraryID ?? "").isEmpty && (item.libraryID?.utf8.count ?? 0) <= (item.creatorReference == true ? 512 : 256)
            }
        }
        clean.items = zip(file.items, kept).filter(\.1).map(\.0).map {
            var item = $0
            item.edit = item.edit?.sanitized
            return item
        }
        guard !clean.items.isEmpty, let position = mappedPosition(file.position, kept: kept) else { return nil }
        clean.position = position
        if file.items.count != 1 || !clean.items[0].isMovie { clean.movie = nil }
        if let movie = clean.movie, movie.slate != nil {
            guard let card = movie.card, !card.adaptive || clean.sceneEdition == .fiveCities else { return nil }
        }
        // CAM can supply fractional strengths under 1; a saved edit can also explicitly turn a look off.
        clean.strength = file.strength.isFinite ? min(max(file.strength, 0), 10) : 10
        clean.light = file.light.sanitized
        clean.recipe = file.recipe.map(CustomRecipe.sanitized)
        clean.cutout = file.cutout?.sanitized
        clean.rawBoost = file.rawBoost.map(sanitizedBoost)
        let recipes = (file.rawRecipes ?? []).filter { RawRecipes.check($0) == nil && !$0.captureKey.isEmpty }.suffix(ProjectFile.recipeLimit)
        clean.rawRecipes = recipes.isEmpty ? nil : Array(recipes)
        clean.leftOut = file.leftOut.flatMap { $0 > 0 ? min($0, 1_000_000) : nil }
        if clean.lookID.count > 80 { clean.lookID = plainLook.id }
        return (clean, kept.filter { !$0 }.count)
    }

    /// A RAW boost read from a file, inside the slider's range.
    static func sanitizedBoost(_ boost: Float) -> Float {
        let range = RawDevelopParams.boostRange
        return boost.isFinite ? min(max(boost, range.lowerBound), range.upperBound) : RawDevelopParams.defaultBoost
    }

    /// Where item `position` of a list is once only the `kept` ones are left: the same item, or when it was left out the next
    /// one that is kept, or else the last kept one before it. Nil when nothing is kept.
    static func mappedPosition(_ position: Int, kept: [Bool]) -> Int? {
        guard kept.contains(true) else { return nil }
        let target = min(max(position, 0), kept.count - 1)
        let index = kept[target...].firstIndex(of: true) ?? kept[..<target].lastIndex(of: true)!
        return kept[..<index].filter { $0 }.count
    }

    /// What a project that could not be opened whole says: how many of its items are missing.
    static func missingText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 item of the project could not be found." : "\(count) items of the project could not be found."
    }

    /// What a save that met more than `ProjectFile.itemLimit` items says.
    static let cappedText = "Only the first \(ProjectFile.itemLimit) items were kept in the project."

    static func write(_ file: ProjectFile, id: String) throws { try write(file, toFolder: folder(id)) }

    /// `write` into a folder named when the write began (the automatic project is finished in the background).
    static func write(_ file: ProjectFile, toFolder folder: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(file).write(to: folder.appendingPathComponent(fileName), options: .atomic)
    }

    static func read(_ id: String) -> ProjectFile? { readChecked(id)?.file }

    /// `read`, with the number of items the file named that were left out.
    static func readChecked(_ id: String) -> (file: ProjectFile, dropped: Int)? {
        guard isProjectID(id), let data = try? Data(contentsOf: folder(id).appendingPathComponent(fileName)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let file = try? decoder.decode(ProjectFile.self, from: data) else { return nil }
        return checked(file)
    }

    /// Newest first. A folder that does not read is left out.
    static func list() -> [Summary] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let summaries = names.compactMap { id in
            read(id).map { Summary(id: id, name: $0.name, savedAt: $0.savedAt, count: $0.items.count, isAuto: $0.auto == true) }
        }
        // The saved time is kept to the second: two written in the same second are told apart by when their file was written.
        let written = Dictionary(summaries.map { ($0.id, writtenAt($0.id)) }, uniquingKeysWith: { first, _ in first })
        return summaries.sorted {
            $0.savedAt != $1.savedAt ? $0.savedAt > $1.savedAt : (written[$0.id] ?? .distantPast) > (written[$1.id] ?? .distantPast)
        }
    }

    private static func writtenAt(_ id: String) -> Date {
        let url = folder(id).appendingPathComponent(fileName)
        return ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date) ?? .distantPast
    }

    /// The mask of the project's cut-out, if it is there and is a picture.
    static func maskImage(in id: String, file: String = ProjectCutout.maskFile) -> CGImage? {
        guard isProjectID(id), file == ProjectCutout.maskFile || isMaskFile(file) else { return nil }
        let url = folder(id).appendingPathComponent(file)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) == 1,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width > 0, image.height > 0,
              image.width <= 4096, image.height <= 4096 else { return nil }
        return image
    }

    /// Folders an earlier run began and never finished (the app ended while the automatic project was being written): a project
    /// folder with no project file in it. Only at launch, when nothing is being written. A file that is there but does not read
    /// (a newer version) is left alone. Returns how many went.
    @discardableResult
    static func removeUnfinished() -> Int {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        var removed = 0
        for id in names where isProjectID(id) {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: folder(id).path, isDirectory: &isFolder), isFolder.boolValue,
                  !FileManager.default.fileExists(atPath: folder(id).appendingPathComponent(fileName).path) else { continue }
            if (try? FileManager.default.removeItem(at: folder(id))) != nil { removed += 1 }
        }
        return removed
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
