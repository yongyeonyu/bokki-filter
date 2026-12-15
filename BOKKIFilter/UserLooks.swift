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
        case tooLarge, oneDimensional, unsupportedRange, notACube, couldNotKeep, backgroundTable

        var errorDescription: String? {
            switch self {
            case .tooLarge: "This LUT is too large. BOKKI Filter takes cubes up to 65×65×65 and 32 MB."
            case .oneDimensional: "This is a 1D LUT. BOKKI Filter takes 3D LUTs only."
            case .unsupportedRange: "This LUT uses a range of values BOKKI Filter can't apply."
            case .notACube: "This file isn't a valid .cube LUT."
            case .couldNotKeep: "BOKKI Filter couldn't keep a copy of this LUT. Free up some storage and try again."
            case .backgroundTable: "This LUT's table for the background is incomplete or out of range, so it was not added."
            }
        }
    }

    private struct Entry: Codable {
        let id: String
        let name: String
        /// A look made in the colour editor: no file, the recipe is the look.
        var custom: Bool?
        /// The bundled look a custom look was made from: its cube runs under the recipe. `slotBase` for a look kept from the
        /// custom slot (PRO, no cube under it); nil for one made from Original.
        var base: String?
        /// A look brought from the Filter Market: who made it. Such a look is used as it is.
        var creator: String?
        /// The Filter Market filter it came from, so it is not brought twice.
        var market: String?
        /// The country of the person who made a brought look (two letters), for its flag; nil in looks brought before.
        var creatorCountry: String?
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
        CameraLUTRecipe.baseIdentifier(id) == CameraLUTRecipe.customIdentifier || isNamedCustom(id) || CommunityLooks.isCommunity(id)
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
    nonisolated(unsafe) static var baseDirectory: URL? = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    nonisolated(unsafe) static var defaults = UserDefaults.standard

    private static var folder: URL? {
        guard let support = baseDirectory else { return nil }
        let folder = support.appendingPathComponent("ImportedLooks", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private static var entries: [Entry] {
        get { storedList(entriesKey) }
        set { store(newValue, entriesKey) }
    }

    /// The lists kept in the defaults, decoded once and kept until they are written again: every look shown (its name row, the
    /// city choices, the PRO check) used to decode the JSON again.
    private static let decoded = DecodedDefaults()

    /// One element that may not decode: a damaged entry is left out, not the whole list with it (the next write would
    /// otherwise wipe every look).
    private struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    private static func storedList<Element: Codable>(_ key: String) -> [Element] {
        decoded.value(key, in: defaults) {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([Lossy<Element>].self, from: $0) }?.compactMap(\.value) ?? []
        }
    }

    private static func storedMap<Value: Codable>(_ key: String) -> [String: Value] {
        decoded.value(key, in: defaults) {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode([String: Lossy<Value>].self, from: $0) }?
                .compactMapValues(\.value) ?? [:]
        }
    }

    private static func store<T: Codable>(_ value: T, _ key: String) {
        let data = try? JSONEncoder().encode(value)
        defaults.set(data, forKey: key)
        decoded.set(data == nil ? nil : value, key, in: defaults)
    }

    static var customLook: FilterLook {
        let cube = LUTCatalog.identity3D(size: 2, identifier: CameraLUTRecipe.customIdentifier, name: "Custom")
        return FilterLook(id: cube.descriptor.identifier, name: cube.descriptor.name, group: groupName, cube: cube)
    }

    /// The imported looks, in the order they came. A file that no longer reads is left out, not fatal.
    static func loadImported(bases: [FilterLook] = []) -> [FilterLook] { loadImportedCounting(bases: bases).looks }

    /// `loadImported`, and how many of the stored looks could not be read (a missing or damaged cube, an id this app did not
    /// make), so the app can say so (`unreadableText`). Their entries stay: the person's data is not deleted behind their back,
    /// and a file that comes back (an iCloud restore) reads again.
    static func loadImportedCounting(bases: [FilterLook] = []) -> (looks: [FilterLook], unreadable: Int) {
        let all = entries
        guard let folder else { return ([], all.count) }
        let looks: [FilterLook] = all.compactMap { entry in
            if entry.custom == true, isOurID(entry.id) {
                return customFilterLook(id: entry.id, name: entry.name,
                                        base: entry.base.flatMap { id in id == slotBase ? nil : bases.first { $0.id == id } })
            }
            guard isOurID(entry.id), let data = try? Data(contentsOf: folder.appendingPathComponent(entry.id).appendingPathExtension("cube")),
                  let cube = try? parse(data, id: entry.id, name: entry.name) else { return nil }
            return FilterLook(id: entry.id, name: entry.name, group: groupName, cube: cube, back: backTable(data, id: entry.id, name: entry.name))
        }
        return (looks, all.count - looks.count)
    }

    /// One line for looks of the person's own that did not load at launch; nil when all of them did.
    static func unreadableText(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        return count == 1 ? "1 of your looks could not be read." : "\(count) of your looks could not be read."
    }

    // Reserved filenames identify user-supplied input transforms. Never treat a cube's TITLE as a camera.
    static func installInput(_ url: URL, for camera: OsmoSlate.Camera) throws -> DLogConversion {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let (data, conversion) = try readInput(url, for: camera)
        guard let folder else { throw ImportError.couldNotKeep }
        try data.write(to: folder.appendingPathComponent(camera.file), options: .atomic)
        return conversion
    }

    private static func readInput(_ url: URL, for camera: OsmoSlate.Camera) throws -> (Data, DLogConversion) {
        guard camera.accepts(url.lastPathComponent) else { throw ImportError.notACube }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        var data = Data()
        while let chunk = try file.read(upToCount: min(1_048_576, largestFile + 1 - data.count)), !chunk.isEmpty {
            data.append(chunk)
            guard data.count <= largestFile else { throw ImportError.tooLarge }
        }
        let cube = try parse(data, id: camera.rawValue, name: camera.name)
        guard !SplitLook.claimsBack(String(decoding: data, as: UTF8.self)) else { throw ImportError.backgroundTable }
        return (data, DLogConversion(inputCube: cube))
    }

    static func input(for camera: OsmoSlate.Camera) -> DLogConversion? {
        guard let folder else { return nil }
        return try? readInput(folder.appendingPathComponent(camera.file), for: camera).1
    }

    /// Reads a picked file, keeps a copy and returns the new look. Slow on a large cube: call it off the main thread.
    static func importCube(from url: URL) throws -> FilterLook {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        // A size that cannot be read is an error, not an empty file.
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { throw ImportError.notACube }
        guard size <= largestFile else { throw ImportError.tooLarge }
        guard let data = try? Data(contentsOf: url) else { throw ImportError.notACube }
        guard let folder else { throw ImportError.couldNotKeep }
        let id = "user-\(UUID().uuidString)"
        let cube = try parse(data, id: id, name: url.deletingPathExtension().lastPathComponent)
        let name = displayName(cube.title ?? url.deletingPathExtension().lastPathComponent)
        // A file that means to carry a table for the background and whose table does not pass is refused with the reason:
        // added as a plain cube it would flatten the background without a word.
        let back = backTable(data, id: id, name: name)
        if back == nil, let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1), SplitLook.claimsBack(text) {
            throw ImportError.backgroundTable
        }
        guard (try? data.write(to: folder.appendingPathComponent(id).appendingPathExtension("cube"), options: .atomic)) != nil else {
            throw ImportError.couldNotKeep
        }
        entries.append(Entry(id: id, name: name))
        return FilterLook(id: id, name: name, group: groupName, cube: cube, back: back)
    }

    /// The file's table for the background (`SplitLook`), held to the same limits as the first; nil when there is none or
    /// it does not pass, and the look is then an ordinary cube.
    static func backTable(_ data: Data, id: String, name: String) -> CubeLUT? {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let back = SplitLook.backText(in: text), let cube = try? parse(Data(back.utf8), id: id, name: name) else { return nil }
        return cube
    }

    static func remove(_ id: String) {
        if let folder, isOurID(id) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(id).appendingPathExtension("cube")) }
        entries.removeAll { $0.id == id }
        saveRecipe(nil, forIdentifier: id)
        saveLight(nil, forIdentifier: id)
        saveFinish(nil, forIdentifier: id)
    }

    // MARK: Custom looks (colour editor, PRO)

    static let customPrefix = "user-custom-"

    /// Custom looks the person made, and ones brought from the Filter Market (CustomAllowance counts both).
    static var madeCount: Int { entries.filter { $0.custom == true && $0.creator == nil }.count }
    static var downloadedCount: Int { entries.filter { $0.custom == true && $0.creator != nil }.count }
    /// Every custom look, made or brought.
    static var customCount: Int { entries.filter { $0.custom == true }.count }

    /// The custom looks the free version keeps (CustomAllowance): the oldest one brought from the Filter Market,
    /// whatever it stands on (none made here). Entries are kept in the order they were made. Empty when there is none.
    static var keptFreeIDs: Set<String> {
        let named = entries.filter { $0.custom == true && isNamedCustom($0.id) }
        return Set([named.first { $0.creator != nil }?.id].compactMap { $0 })
    }

    /// A look brought from the Filter Market.
    static func isDownloaded(_ id: String) -> Bool { entries.contains { $0.id == id && $0.creator != nil } }

    static func isNamedCustom(_ id: String) -> Bool { id.hasPrefix(customPrefix) && isOurID(id) }

    /// A custom look: the base look's cube under the custom look's own name (the engine finds the recipe by that name), or
    /// no cube at all when there is no base or the base is a formula whose cube only names it.
    static func customFilterLook(id: String, name: String, base: FilterLook? = nil) -> FilterLook {
        let identity = LUTCatalog.identity3D(size: 2, identifier: id, name: name)
        // Under the custom look's name, so the engine applies the custom look's recipe to it.
        func renamed(_ cube: CubeLUT) -> CubeLUT? {
            try? CubeLUT(descriptor: LUTDescriptor(identifier: id, name: name, source: cube.descriptor.source,
                                                   dimension: cube.descriptor.dimension, size: cube.descriptor.size),
                         title: cube.title, domainMinimum: cube.domainMinimum, domainMaximum: cube.domainMaximum, values: cube.values)
        }
        guard let base, let cube = base.cube, CameraLUTRecipe.recipe(forIdentifier: base.id)?.replacesCube != true,
              let front = renamed(cube) else {
            return FilterLook(id: id, name: name, group: groupName, cube: identity)
        }
        // A base with a second table (Sokcho) keeps it: the custom look divides the photo as its base does.
        return FilterLook(id: id, name: name, group: groupName, cube: front, back: base.back.flatMap(renamed))
    }

    /// What a look kept from the custom slot stores as its base: it stands on no bundled look, yet it is PRO like the slot.
    static let slotBase = CameraLUTRecipe.customIdentifier

    /// The bundled look a custom look was made from (nil for one made from Original or from the custom slot).
    static func base(of id: String) -> String? {
        let base = entries.first { $0.id == id }?.base
        return base == slotBase ? nil : base
    }

    /// A custom look kept from the custom slot (or from such a look): PRO, like the slot.
    static func isFromCustomSlot(_ id: String) -> Bool { entries.first { $0.id == id }?.base == slotBase }

    /// Where editing a bundled look starts: its own recipe (or none), always run over its cube.
    static func startingRecipe(for look: FilterLook) -> CameraLUTRecipe {
        var recipe = CameraLUTRecipe.recipe(forIdentifier: look.id) ?? CameraLUTRecipe()
        if recipe.replacesCube { recipe.replacesCube = false }
        return CustomRecipe.sanitized(recipe)
    }

    /// The longest name a custom look keeps: as long as a city name may be (CityNames.parse), so a city's name is kept whole.
    static let longestCustomName = 40

    /// The name the person typed: trimmed, at most `longestCustomName` characters, never empty.
    static func customName(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Trimmed again after the cut: the 40th character may be a space.
        return trimmed.isEmpty ? "Custom" : String(trimmed.prefix(longestCustomName)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Keeps `recipe` (and the light effects) under a name as a look of its own. How many a person may keep is the model's
    /// to say (CustomAllowance).
    static func createCustom(name: String, recipe: CameraLUTRecipe, light: LightEffects = .off, finish: UserFinish? = nil,
                             base: FilterLook? = nil) -> FilterLook? {
        let id = customPrefix + UUID().uuidString
        let name = customName(name)
        // The base is a bundled look (the caller gives a custom look's own base, not the custom look). The custom slot, or a
        // look kept from it, leaves the slot's mark instead, so the new look stays PRO.
        let root = base.flatMap { isNamedCustom($0.id) || $0.id == CameraLUTRecipe.customIdentifier ? nil : $0 }
        let fromSlot = base.map { $0.id == CameraLUTRecipe.customIdentifier || isFromCustomSlot($0.id) } ?? false
        entries.append(Entry(id: id, name: name, custom: true, base: fromSlot ? slotBase : root?.id))
        saveRecipe(recipe, forIdentifier: id)
        saveLight(light.isEmpty ? nil : light, forIdentifier: id)
        saveFinish(finish, forIdentifier: id)
        return customFilterLook(id: id, name: name, base: root)
    }

    /// A look brought from the Filter Market, named "U_MO_C · Daegu" (the watermark carries that name too). Nil when it is
    /// here already.
    static func createDownloaded(marketID: String, name: String, creator: String, creatorCountry: String? = nil, recipe: CameraLUTRecipe,
                                 finish: UserFinish? = nil, light: LightEffects? = nil, base: FilterLook?) -> FilterLook? {
        guard !entries.contains(where: { $0.market == marketID }) else { return nil }
        let id = customPrefix + UUID().uuidString
        let shown = String("\(creator) · \(name)".prefix(40))
        let root = base.flatMap { isNamedCustom($0.id) || $0.id == CameraLUTRecipe.customIdentifier ? nil : $0 }
        var clean = CustomRecipe.sanitized(recipe)
        clean.replacesCube = false
        let country = creatorCountry.map { $0.uppercased() }.flatMap { CityNames.flag(for: $0).isEmpty ? nil : $0 }
        entries.append(Entry(id: id, name: shown, custom: true, base: root?.id, creator: creator, market: marketID, creatorCountry: country))
        saveRecipe(clean, forIdentifier: id)
        saveFinish(finish, forIdentifier: id)
        saveLight(light.flatMap { $0.isEmpty ? nil : $0 }, forIdentifier: id)
        return customFilterLook(id: id, name: shown, base: root)
    }

    /// The flag shown beside a look's name: for a look brought from the Filter Market, its maker's country (nil when that was
    /// not kept); for the others, the flag of the look's city.
    static func flag(forLook id: String) -> String? {
        if CommunityLooks.isCommunity(id) { return CommunityLooks.flag(forLook: id) }
        if let entry = entries.first(where: { $0.id == id && $0.creator != nil }) {
            return entry.creatorCountry.map(CityNames.flag(for:)).flatMap { $0.isEmpty ? nil : $0 }
        }
        return CameraLUTPresets.flag(forIdentifier: id)
    }

    /// The look brought from this Filter Market filter, if it is here.
    static func downloaded(marketID: String) -> String? { entries.first { $0.market == marketID }?.id }

    // MARK: Light effects kept with a custom look

    private static let lightsKey = "bokki.filter.customLights.v1"

    private static var lights: [String: LightEffects] {
        get { storedMap(lightsKey) }
        set { store(newValue, lightsKey) }
    }

    static func light(forIdentifier id: String) -> LightEffects? {
        isNamedCustom(id) ? lights[id]?.sanitized.withoutPicture : nil
    }

    static func saveLight(_ light: LightEffects?, forIdentifier id: String) {
        guard isNamedCustom(id) else { return }
        // A look never keeps a photo's framing or adjustments.
        lights[id] = light?.sanitized.withoutPicture
    }

    // MARK: Finish kept with a custom look (UserFinish)

    private static let finishesKey = "bokki.filter.customFinishes.v1"

    private static var finishes: [String: UserFinish] {
        get { storedMap(finishesKey) }
        set { store(newValue, finishesKey) }
    }

    /// The custom slot and named custom looks carry a finish of their own; other looks keep the engine's.
    static func takesFinish(_ id: String) -> Bool { id == CameraLUTRecipe.customIdentifier || isNamedCustom(id) }

    static func finish(forIdentifier id: String) -> UserFinish? {
        takesFinish(id) ? UserFinishes.finish(for: id) : nil
    }

    /// The picture follows at once; `persisting` also writes it down. `nil` or an empty finish takes it away.
    static func saveFinish(_ finish: UserFinish?, forIdentifier id: String, persisting: Bool = true) {
        guard takesFinish(id) else { return }
        let clean = finish.map(\.sanitized).flatMap { $0.isEmpty ? nil : $0 }
        UserFinishes.set(clean, for: id)
        if persisting { finishes[id] = clean }
    }

    private static func installSavedFinishes() {
        for (id, finish) in finishes where takesFinish(id) { UserFinishes.set(finish, for: id) }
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
        get { storedMap(recipesKey) }
        set { store(newValue, recipesKey) }
    }

    /// At launch, before anything is rendered.
    static func installSavedRecipes() {
        for (id, recipe) in recipes { CameraLUTRecipe.setUserRecipe(sanitized(recipe, for: id), forIdentifier: id) }
        installSavedFinishes()
    }

    /// The look follows at once; `nil` returns it to untouched. Only the Custom look and imported looks can be changed.
    static func saveRecipe(_ recipe: CameraLUTRecipe?, forIdentifier id: String, persisting: Bool = true) {
        // A User filter shipped with the app is never changed: the colour editor works on a copy of it.
        guard CameraLUTRecipe.isUserEditable(id), !CommunityLooks.isCommunity(id) else { return }
        let clean = recipe.map { sanitized($0, for: id) }
        CameraLUTRecipe.setUserRecipe(clean, forIdentifier: id)
        if persisting { recipes[id] = clean }
    }
}

/// Values decoded from a defaults store, kept per key. The store they came from is held and compared by identity, so another
/// store (a test's own) never gets them; writing through `set` keeps them current.
final class DecodedDefaults: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: (owner: UserDefaults, value: Any)] = [:]

    func value<T>(_ key: String, in defaults: UserDefaults, make: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        if let kept = values[key], kept.owner === defaults, let value = kept.value as? T { return value }
        let made = make()
        values[key] = (defaults, made)
        return made
    }

    /// nil forgets the key, so the next read decodes it again.
    func set<T>(_ value: T?, _ key: String, in defaults: UserDefaults) {
        lock.withLock { values[key] = value.map { (defaults, $0 as Any) } }
    }
}
