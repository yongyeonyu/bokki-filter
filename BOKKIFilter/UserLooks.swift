import CameraLUTCore
import CameraLUTRender
import Foundation

/// The looks that belong to this device: the one Custom look, and `.cube` files brought in from elsewhere.
/// Cube files are kept as they came and read again at launch; their tuned values live with the Custom look's.
enum UserLooks {
    static let groupName = "Yours"
    /// A larger cube adds nothing a phone screen can show, and a file this size takes seconds to read.
    private static let largestCube = 65
    private static let largestFile = 32 * 1024 * 1024
    /// Real cubes stay close to 0...1; values far outside it are a broken file, not a bold look.
    private static let valueLimits = -1.0...4.0

    enum ImportError: LocalizedError {
        case tooLarge, oneDimensional, unsupportedRange, notACube

        var errorDescription: String? {
            switch self {
            case .tooLarge: "This LUT is too large. BOKKI Filter takes cubes up to 65×65×65 and 32 MB."
            case .oneDimensional: "This is a 1D LUT. BOKKI Filter takes 3D LUTs only."
            case .unsupportedRange: "This LUT uses a range of values BOKKI Filter can't apply."
            case .notACube: "This file isn't a valid .cube LUT."
            }
        }
    }

    private struct Entry: Codable {
        let id: String
        let name: String
        /// A look made in the colour editor: no file, the recipe is the look.
        var custom: Bool?
    }

    /// What the six sliders of the tuning sheet can set. A stored recipe is brought back inside these.
    enum Tuning {
        static let saturation = 0.0...2.0
        static let contrast = -0.4...0.4
        static let warmth = -0.04...0.04
        static let tint = -0.04...0.04
        static let shadows = -0.1...0.1
        static let highlights = -0.1...0.1
    }

    /// The colour editor's looks (the custom slot and the named ones) may use every field; an imported cube only the six sliders.
    static func sanitized(_ recipe: CameraLUTRecipe, for id: String) -> CameraLUTRecipe {
        CameraLUTRecipe.baseIdentifier(id) == CameraLUTRecipe.customIdentifier || isNamedCustom(id)
            ? CustomRecipe.sanitized(recipe) : sanitized(recipe)
    }

    /// The recipe as the sliders could have made it: the six values inside their ranges (anything that is not a number, or
    /// not there, back to untouched), every other field of the recipe at its default. What a device stores is not trusted
    /// to be what the sliders wrote: a hand-edited or damaged value must not reach the renderer.
    static func sanitized(_ recipe: CameraLUTRecipe) -> CameraLUTRecipe {
        func fit(_ value: Double, _ range: ClosedRange<Double>, _ neutral: Double) -> Double {
            value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : neutral
        }
        var clean = CameraLUTRecipe()
        clean.baseChroma = fit(recipe.baseChroma, Tuning.saturation, 1)
        clean.contrast = fit(recipe.contrast, Tuning.contrast, 0)
        clean.warmth = fit(recipe.warmth, Tuning.warmth, 0)
        clean.tint = fit(recipe.tint, Tuning.tint, 0)
        clean.shadows = fit(recipe.shadows, Tuning.shadows, 0)
        clean.highlights = fit(recipe.highlights, Tuning.highlights, 0)
        return clean
    }

    /// An id this app made ("user-" and a UUID). A stored list is not trusted to name only files inside the folder.
    private static func isOurID(_ id: String) -> Bool {
        id.hasPrefix("user-") && id.count <= 64 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
    }

    private static let entriesKey = "bokki.filter.imported.v1"
    private static let recipesKey = "bokki.filter.recipes.v1"

    /// Where the app keeps its data. Tests point these at a temporary folder and their own defaults.
    static var baseDirectory: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    static var defaults = UserDefaults.standard

    private static var folder: URL? {
        guard let support = baseDirectory else { return nil }
        let folder = support.appendingPathComponent("ImportedLooks", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var entries: [Entry] {
        get {
            defaults.data(forKey: entriesKey).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: entriesKey)
        }
    }

    static var customLook: FilterLook {
        let cube = LUTCatalog.identity3D(size: 2, identifier: CameraLUTRecipe.customIdentifier, name: "Custom")
        return FilterLook(id: cube.descriptor.identifier, name: cube.descriptor.name, group: groupName, cube: cube)
    }

    /// The imported looks, in the order they came. A file that no longer reads is left out, not fatal.
    static func loadImported() -> [FilterLook] {
        guard let folder else { return [] }
        return entries.compactMap { entry in
            if entry.custom == true, isOurID(entry.id) { return customFilterLook(id: entry.id, name: entry.name) }
            guard isOurID(entry.id), let data = try? Data(contentsOf: folder.appendingPathComponent(entry.id).appendingPathExtension("cube")),
                  let cube = try? parse(data, id: entry.id, name: entry.name) else { return nil }
            return FilterLook(id: entry.id, name: entry.name, group: groupName, cube: cube)
        }
    }

    /// Reads a picked file, keeps a copy and returns the new look. Slow on a large cube: call it off the main thread.
    static func importCube(from url: URL) throws -> FilterLook {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A size that cannot be read is an error, not an empty file.
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { throw ImportError.notACube }
        guard size <= largestFile else { throw ImportError.tooLarge }
        guard let data = try? Data(contentsOf: url), let folder else { throw ImportError.notACube }
        let id = "user-\(UUID().uuidString)"
        let cube = try parse(data, id: id, name: url.deletingPathExtension().lastPathComponent)
        let name = displayName(cube.title ?? url.deletingPathExtension().lastPathComponent)
        guard (try? data.write(to: folder.appendingPathComponent(id).appendingPathExtension("cube"), options: .atomic)) != nil else {
            throw ImportError.notACube
        }
        entries.append(Entry(id: id, name: name))
        return FilterLook(id: id, name: name, group: groupName, cube: cube)
    }

    static func remove(_ id: String) {
        if let folder, isOurID(id) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(id).appendingPathExtension("cube")) }
        entries.removeAll { $0.id == id }
        saveRecipe(nil, forIdentifier: id)
        saveLight(nil, forIdentifier: id)
    }

    // MARK: Custom looks (colour editor, PRO)

    static let customPrefix = "user-custom-"
    static let customLimit = 50

    static func isNamedCustom(_ id: String) -> Bool { id.hasPrefix(customPrefix) && isOurID(id) }

    private static func customFilterLook(id: String, name: String) -> FilterLook {
        let cube = LUTCatalog.identity3D(size: 2, identifier: id, name: name)
        return FilterLook(id: id, name: name, group: groupName, cube: cube)
    }

    /// The name the person typed: trimmed, at most 24 characters, never empty.
    static func customName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Custom" : String(trimmed.prefix(24))
    }

    /// Keeps `recipe` (and the light effects) under a name as a look of its own. Nil when the list is full.
    static func createCustom(name: String, recipe: CameraLUTRecipe, light: LightEffects = .off) -> FilterLook? {
        guard entries.filter({ $0.custom == true }).count < customLimit else { return nil }
        let id = customPrefix + UUID().uuidString
        let name = customName(name)
        entries.append(Entry(id: id, name: name, custom: true))
        saveRecipe(recipe, forIdentifier: id)
        saveLight(light.isEmpty ? nil : light, forIdentifier: id)
        return customFilterLook(id: id, name: name)
    }

    // MARK: Light effects kept with a custom look

    private static let lightsKey = "bokki.filter.customLights.v1"

    private static var lights: [String: LightEffects] {
        get { defaults.data(forKey: lightsKey).flatMap { try? JSONDecoder().decode([String: LightEffects].self, from: $0) } ?? [:] }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: lightsKey) }
    }

    static func light(forIdentifier id: String) -> LightEffects? {
        isNamedCustom(id) ? lights[id]?.sanitized : nil
    }

    static func saveLight(_ light: LightEffects?, forIdentifier id: String) {
        guard isNamedCustom(id) else { return }
        lights[id] = light?.sanitized
    }

    private static func displayName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Imported" : String(trimmed.prefix(24))
    }

    private static func parse(_ data: Data, id: String, name: String) throws -> CubeLUT {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw ImportError.notACube }
        // Answered from the header (every line up to the first row of numbers, however long the comments are),
        // before a too-large file costs any time.
        var early: ImportError?
        text.enumerateLines { line, stop in
            let parts = line.split(whereSeparator: \.isWhitespace)
            guard let first = parts.first else { return }
            if first == "LUT_1D_SIZE" { early = .oneDimensional; stop = true }
            if first == "LUT_3D_SIZE", parts.count == 2, let size = Int(parts[1]), size > largestCube { early = .tooLarge; stop = true }
            if first.first.map({ $0.isNumber || $0 == "-" || $0 == "+" || $0 == "." }) == true { stop = true }
        }
        if let early { throw early }
        let cube: CubeLUT
        do {
            cube = try CubeLUTParser().parse(text, identifier: id, name: name)
        } catch CubeLUTError.cubeTooLarge {
            throw ImportError.tooLarge
        } catch CubeLUTError.unsupportedDomain {
            throw ImportError.unsupportedRange
        } catch {
            throw ImportError.notACube
        }
        guard cube.descriptor.dimension == .threeD else { throw ImportError.oneDimensional }
        guard cube.descriptor.size <= largestCube else { throw ImportError.tooLarge }
        guard cube.domainMinimum == (try? LUTRGB(red: 0, green: 0, blue: 0)), cube.domainMaximum == (try? LUTRGB(red: 1, green: 1, blue: 1)),
              cube.values.allSatisfy({ valueLimits.contains(Double($0.red)) && valueLimits.contains(Double($0.green)) && valueLimits.contains(Double($0.blue)) }) else {
            throw ImportError.unsupportedRange
        }
        return cube
    }

    // MARK: Tuned values

    private static var recipes: [String: CameraLUTRecipe] {
        get {
            defaults.data(forKey: recipesKey).flatMap { try? JSONDecoder().decode([String: CameraLUTRecipe].self, from: $0) } ?? [:]
        }
        set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: recipesKey)
        }
    }

    /// At launch, before anything is rendered.
    static func installSavedRecipes() {
        for (id, recipe) in recipes { CameraLUTRecipe.setUserRecipe(sanitized(recipe, for: id), forIdentifier: id) }
    }

    /// The look follows at once; `nil` returns it to untouched. Only the Custom look and imported looks can be changed.
    static func saveRecipe(_ recipe: CameraLUTRecipe?, forIdentifier id: String, persisting: Bool = true) {
        guard CameraLUTRecipe.isUserEditable(id) else { return }
        let clean = recipe.map { sanitized($0, for: id) }
        CameraLUTRecipe.setUserRecipe(clean, forIdentifier: id)
        if persisting { recipes[id] = clean }
    }
}
