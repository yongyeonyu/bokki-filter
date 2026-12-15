@preconcurrency import AVFoundation
import BokkiEncoderCore
import CameraContracts
import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// RAWRECIPE in this app: BOKKI CAM's develop recipe (`RawDevelopRecipe`, in a result's Exif user comment or a `.bokki.json`
/// side file) read, checked and turned into this app's `RawDevelopParams`, and written back on what the app saves from a RAW.
/// A recipe is trusted for nothing: its version, engine, stack mode and every number are checked before any of it is used.
enum RawRecipes {
    /// Why a recipe was not used. `text` is what the person reads.
    enum Rejection: Error, Equatable {
        case tooLarge
        case unreadable
        case newerVersion(Int)
        case badVersion
        case unknownEngine(String)
        case unknownStack(String)
        case outOfRange(String)

        var text: String {
            switch self {
            case .newerVersion: "A RAW develop recipe from a newer BOKKI app was not used. Update BOKKI Filter to use it."
            default: "A RAW develop recipe could not be read and was not used."
            }
        }
    }

    /// The largest recipe read (BOKKI CAM's own limit).
    static let maximumBytes = 16_384

    /// The checked recipe in `data` (the JSON of a side file or of a comment after its prefix).
    static func validated(_ data: Data) -> Result<RawDevelopRecipe, Rejection> {
        guard data.count <= maximumBytes else { return .failure(.tooLarge) }
        guard let object = try? JSONSerialization.jsonObject(with: data), let fields = object as? [String: Any] else {
            return .failure(.unreadable)
        }
        if let rejection = check(fields) { return .failure(rejection) }
        guard var recipe = RawDevelopHandover.decoded(data) else { return .failure(.unreadable) }
        // Decoder defaults are safe for development, but must not invent a full-strength camera look.
        if fields["by"] == nil || fields["v"] == nil || fields["lutAmount"] == nil {
            recipe.lutIdentifier = nil
        }
        if let rejection = check(recipe) { return .failure(rejection) }
        return .success(recipe)
    }

    /// Nil for a comment that is not a recipe (any picture from another camera); otherwise the checked recipe or why it was refused.
    static func validated(comment: String?) -> Result<RawDevelopRecipe, Rejection>? {
        guard let comment, comment.hasPrefix(RawDevelopHandover.commentPrefix) else { return nil }
        guard let data = comment.dropFirst(RawDevelopHandover.commentPrefix.count).data(using: .utf8) else { return .failure(.unreadable) }
        return validated(data)
    }

    /// The raw fields, before the decoder clamps them: a number outside its range means the file is not what it says.
    static func check(_ fields: [String: Any]) -> Rejection? {
        func number(_ key: String) -> Double?? {
            guard let value = fields[key] else { return .some(nil) }
            guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
            return .some(n.doubleValue)
        }
        if let version = fields["v"] {
            guard let n = version as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue == n.doubleValue.rounded() else {
                return .badVersion
            }
            if n.intValue > RawDevelopRecipe.currentVersion { return .newerVersion(n.intValue) }
            if n.intValue < 1 { return .badVersion }
        }
        guard let engine = fields["engine"] as? String else { return .unreadable }
        guard RawDevelopEngine(rawValue: engine) != nil else { return .unknownEngine(engine) }
        let ranges: [(String, ClosedRange<Double>)] = [("ev", -8...8), ("rolloff", 0...1), ("grain", 0...1), ("lutAmount", 0...1),
                                                       ("frames", 1...16)]
        for (key, range) in ranges {
            guard let value = number(key) else { return .outOfRange(key) }
            if let value, !(value.isFinite && range.contains(value)) { return .outOfRange(key) }
        }
        if let frames = fields["frames"] as? NSNumber, frames.doubleValue != frames.doubleValue.rounded() { return .outOfRange("frames") }
        if let stack = fields["stack"] {
            guard let stack = stack as? String else { return .unknownStack("?") }
            if !stack.isEmpty, RawBurstStackMode(rawValue: stack) == nil { return .unknownStack(stack) }
        }
        if let by = fields["by"], (by as? String).flatMap(RawDevelopRecipe.Author.init(rawValue:)) == nil { return .unreadable }
        if let key = fields["key"], !((key as? String).map { $0.count <= 64 } ?? false) { return .outOfRange("key") }
        if let lut = fields["lut"], !(lut is NSNull), !((lut as? String).map { $0.count <= 200 } ?? false) { return .outOfRange("lut") }
        return nil
    }

    /// A decoded recipe (a project's, or one just read): what the decoder lets through but this app cannot use.
    static func check(_ recipe: RawDevelopRecipe) -> Rejection? {
        if recipe.version > RawDevelopRecipe.currentVersion { return .newerVersion(recipe.version) }
        if recipe.version < 1 { return .badVersion }
        guard RawDevelopEngine(rawValue: recipe.engine) != nil else { return .unknownEngine(recipe.engine) }
        guard RawBurstStackMode(rawValue: recipe.stackMode) != nil else { return .unknownStack(recipe.stackMode) }
        guard recipe.captureKey.count <= 64, (recipe.lutIdentifier?.count ?? 0) <= 200 else { return .outOfRange("key") }
        return nil
    }

    // MARK: Recipe ↔ develop values

    /// How to develop the RAW a recipe describes. The recipe's exposure is the whole develop exposure, so it replaces the
    /// matching to the file's preview (`baseEV`). The highlight shoulder is the own engine's: Apple's path keeps the app's boost.
    static func params(from recipe: RawDevelopRecipe, base: RawDevelopParams = .standard) -> RawDevelopParams {
        var params = base
        let engine = RawDevelopEngine(rawValue: recipe.engine) ?? base.engine
        params.engine = engine
        params.baseEV = Float(recipe.exposureEV)
        params.exposure = nil
        if engine == .bokkiMetalZero {
            params.boostAmount = Float(recipe.highlightRolloff) * RawDevelopParams.boostRange.upperBound
        }
        return params.clamped
    }

    /// The recipe of what this app developed: the path it took, the exposure it used, the RAW slider as the shoulder, the stack,
    /// and the look (bundled looks only: another app knows no custom look's id).
    static func recipe(engine: RawDevelopEngine?, params: RawDevelopParams, exposureEV: Float?, captureKey: String,
                       stack: (mode: RawBurstStackMode, frames: Int)? = nil, lookID: String? = nil, lookAmount: Double = 1) -> RawDevelopRecipe {
        let used = engine ?? params.engine
        return RawDevelopRecipe(
            author: .filter, captureKey: captureKey, engine: used.rawValue, exposureEV: Double(exposureEV ?? params.baseEV ?? 0),
            highlightRolloff: used == .bokkiMetalZero ? Double(params.rolloffStrength) : 0, grain: 0,
            stackMode: (stack?.mode ?? .off).rawValue, stackedFrameCount: stack?.frames ?? 1, lutIdentifier: lookID,
            lutIntensity: lookAmount)
    }

    // MARK: Reading files

    /// What a picture says about itself for the handover: its kind, the capture key of its exposure, and its recipe if it has one.
    struct Facts: Sendable {
        var kind: RawDevelopHandover.Kind
        var captureKey: String
        /// nil: no recipe in the file. A failure: there is one, but it was refused.
        var recipe: Result<RawDevelopRecipe, Rejection>?
        var width = 0
        var height = 0
        /// When the exposure was taken (camera clock), for telling a burst apart.
        var captured: Date?
        /// Exposure time × ISO ÷ f-number², for how much brighter one frame of a bracket was than another.
        var exposure: Double?
    }

    static func facts(of data: Data, filename: String = "") -> Facts {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return Facts(kind: RawDevelopHandover.kind(uniformTypeIdentifier: nil, filename: filename), captureKey: "")
        }
        return facts(of: source, filename: filename)
    }

    /// Only the header is read: a file at `url` is not decoded.
    static func facts(at url: URL) -> Facts {
        if url.lastPathComponent.lowercased().hasSuffix(RawDevelopHandover.sidecarSuffix) {
            return Facts(kind: .recipe, captureKey: "")
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return Facts(kind: RawDevelopHandover.kind(uniformTypeIdentifier: nil, filename: url.lastPathComponent), captureKey: "")
        }
        return facts(of: source, filename: url.lastPathComponent)
    }

    private static func facts(of source: CGImageSource, filename: String) -> Facts {
        let type = CGImageSourceGetType(source) as String?
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] ?? [:]
        return facts(type: type, filename: filename, properties: properties)
    }

    /// The same from properties already read (pure, for tests).
    static func facts(type: String?, filename: String, properties: [String: Any]) -> Facts {
        var kind = RawDevelopHandover.kind(uniformTypeIdentifier: type, filename: filename)
        // Any other RAW (not DNG) is an original too.
        if kind == .other, let type, UTType(type)?.conforms(to: .rawImage) == true { kind = .original }
        let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let original = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String
        let subsecond = exif[kCGImagePropertyExifSubsecTimeOriginal as String].map { "\($0)" }
        var facts = Facts(kind: kind, captureKey: RawDevelopHandover.captureKey(dateTimeOriginal: original, subsecond: subsecond))
        // The recipe only travels on a developed result; a comment on a RAW is someone else's.
        if kind == .result { facts.recipe = validated(comment: exif[kCGImagePropertyExifUserComment as String] as? String) }
        facts.width = (properties[kCGImagePropertyPixelWidth as String] as? NSNumber)?.intValue ?? 0
        facts.height = (properties[kCGImagePropertyPixelHeight as String] as? NSNumber)?.intValue ?? 0
        facts.captured = captureDate(dateTimeOriginal: original, subsecond: subsecond)
        let time = (exif[kCGImagePropertyExifExposureTime as String] as? NSNumber)?.doubleValue
        let iso = (exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber])?.first?.doubleValue
        let aperture = (exif[kCGImagePropertyExifFNumber as String] as? NSNumber)?.doubleValue
        if let time, time > 0, time.isFinite {
            let gain = (iso.flatMap { $0 > 0 ? $0 : nil } ?? 100) / 100
            let f = aperture.flatMap { $0 > 0 ? $0 : nil } ?? 1
            facts.exposure = time * gain / (f * f)
        }
        return facts
    }

    /// Exif capture time read as GMT: only differences between frames of one camera matter.
    static func captureDate(dateTimeOriginal: String?, subsecond: String?) -> Date? {
        guard let text = dateTimeOriginal else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        guard let date = formatter.date(from: text) else { return nil }
        let digits = (subsecond ?? "").filter(\.isNumber)
        guard !digits.isEmpty, let fraction = Double("0." + digits) else { return date }
        return date.addingTimeInterval(fraction)
    }

    // MARK: Opening several things at once

    /// One item of an import, as far as the handover is concerned.
    struct ImportEntry: Equatable, Sendable {
        var id: String
        var kind: RawDevelopHandover.Kind
        var captureKey: String
        var recipe: RawDevelopRecipe?
    }

    /// Which results to leave out of an import and which recipes to keep. A result whose recipe pairs with a RAW original in
    /// the same import is the same exposure developed already (대표 2026-12-02: only the RAW opens, with that recipe), so it is
    /// left out; a result with no original in the import stays, and its recipe is kept for when its RAW is opened later.
    static func plan(_ entries: [ImportEntry]) -> (leftOut: Set<String>, recipes: [RawDevelopRecipe], ambiguous: Set<String>) {
        let originals = entries.filter { $0.kind == .original && !$0.captureKey.isEmpty }.map { (id: $0.id, captureKey: $0.captureKey) }
        let counts = Dictionary(grouping: originals, by: { $0.captureKey }).mapValues(\.count)
        let grouped = Dictionary(grouping: entries.compactMap(\.recipe), by: \.captureKey)
        let conflicts = grouped.filter { _, group in
            guard let first = group.first else { return false }
            return group.contains { $0 != first }
        }
        var leftOut: Set<String> = []
        var ambiguous: Set<String> = []
        var recipes: [RawDevelopRecipe] = []
        for entry in entries {
            guard let recipe = entry.recipe else { continue }
            let matches = counts[recipe.captureKey, default: 0]
            guard matches <= 1, conflicts[recipe.captureKey] == nil else {
                if !recipe.captureKey.isEmpty { ambiguous.insert(recipe.captureKey) }
                continue
            }
            recipes.append(recipe)
            if entry.kind == .result, matches == 1 { leftOut.insert(entry.id) }
        }
        return (leftOut, recipes, ambiguous)
    }

    static func leftOutText(_ count: Int) -> String {
        count == 1
            ? "1 developed copy was left out; its RAW opens with the same develop settings."
            : "\(count) developed copies were left out; their RAWs open with the same develop settings."
    }
}

/// Recipes known in this run, by capture key, so a RAW opens with the development BOKKI CAM (or this app) gave it. Shared by
/// the open picture, the batch save and projects; thread-safe, since the engine reads it off the main actor.
final class RawRecipeBook: @unchecked Sendable {
    private let lock = NSLock()
    private var byKey: [String: RawDevelopRecipe] = [:]
    private var ambiguousLooks = Set<String>()
    /// The most recipes kept; the oldest goes first.
    static let limit = 500
    private var order: [String] = []

    func remember(_ recipe: RawDevelopRecipe) {
        guard !recipe.captureKey.isEmpty, RawRecipes.check(recipe) == nil else { return }
        lock.lock()
        defer { lock.unlock() }
        let key = recipe.captureKey
        if let previous = byKey[key] {
            if previous.author != recipe.author || previous.lutIdentifier != recipe.lutIdentifier ||
                previous.lutIntensity != recipe.lutIntensity { ambiguousLooks.insert(key) }
        } else { order.append(key) }
        var stored = recipe
        if ambiguousLooks.contains(key) { stored.lutIdentifier = nil }
        byKey[key] = stored
        while order.count > Self.limit {
            let evicted = order.removeFirst()
            byKey.removeValue(forKey: evicted)
            ambiguousLooks.remove(evicted)
        }
    }

    func invalidate(_ keys: Set<String>) {
        guard !keys.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        for key in keys { byKey.removeValue(forKey: key) }
        order.removeAll { keys.contains($0) }
        ambiguousLooks.subtract(keys)
    }

    func recipe(forKey key: String) -> RawDevelopRecipe? {
        guard !key.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return byKey[key]
    }

    var all: [RawDevelopRecipe] {
        lock.lock()
        defer { lock.unlock() }
        return order.compactMap { byKey[$0] }
    }
}

/// A capture setting is not proof that its look is already in the pixels.
struct CaptureLook: Sendable, Equatable {
    enum State: Sendable { case selection, original, rendered, regions, background }
    let id: String
    let amount: Double
    let state: State
    static let key = VideoEncoding.captureIdentifier

    init?(fields: [String: String]) {
        guard let raw = fields["lutIdentifier"], raw.utf8.count <= 200,
              let text = fields["lutIntensity"], text.utf8.count <= 32,
              let value = Double(text), value.isFinite, (0...1).contains(value) else { return nil }
        id = CameraLUTPresets.currentIdentifier(raw)
        guard CameraLUTPresets.group(forIdentifier: id) != nil else { return nil }
        amount = value
        if let version = fields["lutRecipeVersion"] {
            guard version == "1", fields["lutScope"] == "full_frame" else { return nil }
            switch fields["lutApplied"] {
            case "0" where fields["outputRole"] == nil || fields["outputRole"] == "original": state = .original
            case "1" where fields["outputRole"] != "original": state = .rendered
            default: return nil
            }
        } else {
            guard fields["lutApplied"] == nil else { return nil }
            switch fields["lutScope"] {
            case nil, "full_frame": state = .selection
            case "regions": state = .regions
            case "depth_background": state = .background
            default: return nil
            }
        }
    }

    static func fields(_ comment: String) -> [String: String]? {
        guard comment.hasPrefix("BOKKI CAM;"), comment.utf8.count <= RawRecipes.maximumBytes else { return nil }
        var result = [String: String]()
        // The original may have no OS field when CAM adds a recipe to a previously empty comment.
        for field in comment.split(separator: ";").dropFirst() {
            let pair = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { continue }
            guard result.updateValue(String(pair[1]), forKey: String(pair[0])) == nil else { return nil }
        }
        return result
    }

    static func photo(_ properties: [String: Any]) -> CaptureLook? {
        guard let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any],
              let comment = exif[kCGImagePropertyExifUserComment as String] as? String,
              let fields = fields(comment) else { return nil }
        return CaptureLook(fields: fields)
    }

    static func raw(_ recipe: RawDevelopRecipe, rendered: Bool = false) -> CaptureLook? {
        guard recipe.author == .cam, !recipe.captureKey.isEmpty, RawRecipes.check(recipe) == nil,
              let id = recipe.lutIdentifier else { return nil }
        return CaptureLook(fields: ["lutIdentifier": id, "lutIntensity": String(recipe.lutIntensity),
                                    "lutRecipeVersion": "1", "lutScope": "full_frame", "lutApplied": rendered ? "1" : "0"])
    }

    static func movieFields(_ item: AVMetadataItem) async -> [String: String]? {
        guard let text = try? await item.load(.stringValue), text.utf8.count <= RawRecipes.maximumBytes else { return nil }
        return decodedFields(text)
    }

    static func decodedFields(_ text: String) -> [String: String]? {
        VideoEncoding.captureFields(text, maximumBytes: RawRecipes.maximumBytes)
    }

    static func movie(_ url: URL) async -> CaptureLook? {
        guard let items = try? await AVURLAsset(url: url).load(.metadata) else { return nil }
        let records = items.filter { $0.identifier == key }
        guard records.count == 1, let fields = await movieFields(records[0]) else { return nil }
        if fields["lutApplied"] == "0", items.contains(where: { $0.identifier == VideoEncoding.lookIdentifier }) {
            return nil
        }
        return CaptureLook(fields: fields)
    }

    /// A new render may use a different look. Keep capture history without claiming the camera look was baked.
    static func outputComment(_ comment: String) -> String {
        guard let capture = fields(comment) else { return comment }
        return comment.components(separatedBy: ";").filter { field in
            if field == "outputRole=original" || field.hasPrefix("nativeOriginalPreserved=") { return false }
            if capture["outputRole"] == "original" || capture["lutApplied"] == "0" {
                return !field.hasPrefix("lutRecipeVersion=") && !field.hasPrefix("lutApplied=")
            }
            return true
        }.joined(separator: ";")
    }

    static func outputItems(_ items: [AVMetadataItem]) async -> [AVMetadataItem] {
        await VideoEncoding.renderedCameraMetadata(items, maximumBytes: RawRecipes.maximumBytes)
    }
}

// MARK: - Stacking (RAWSTACK)

/// A photo made of several RAW frames: the merged flat light it is developed from, and what went into it.
struct RawStack: Sendable {
    let flat: CIImage
    /// Frames handed in.
    let frames: Int
    /// Frames in the merge, the reference included (1: the reference alone).
    let merged: Int
    let mode: RawBurstStackMode
}

/// Several Bayer DNGs of one burst merged into one picture by the engine (`stackBayerBurst`). The merged frames travel as one
/// file (`Bundle`), so a batch, its save and a project treat the stack like any other item.
enum RawStacking {
    /// Frames further apart than this are not one burst.
    static let window: TimeInterval = 2
    static var maximumFrames: Int { RawBurstStackMode.maximumFrameCount }

    struct Frame: Equatable, Sendable {
        var id: String
        var width: Int
        var height: Int
        var captured: Date?
        var exposure: Double?

        init(id: String, facts: RawRecipes.Facts) {
            self.init(id: id, width: facts.width, height: facts.height, captured: facts.captured, exposure: facts.exposure)
        }

        init(id: String, width: Int, height: Int, captured: Date?, exposure: Double?) {
            self.id = id
            self.width = width
            self.height = height
            self.captured = captured
            self.exposure = exposure
        }
    }

    /// The frames that stack with `reference`, the reference first: the same size, taken within `window` of it, the nearest in
    /// time first, at most `maximumFrames` in all. Empty when fewer than two would go in.
    static func selection(reference: Frame, others: [Frame]) -> [Frame] {
        guard reference.width > 0, reference.height > 0, let at = reference.captured else { return [] }
        let fitting = others.filter {
            $0.id != reference.id && $0.width == reference.width && $0.height == reference.height
                && $0.captured.map { abs($0.timeIntervalSince(at)) <= window } == true
        }
        .sorted { abs($0.captured!.timeIntervalSince(at)) < abs($1.captured!.timeIntervalSince(at)) }
        let chosen = [reference] + fitting.prefix(maximumFrames - 1)
        return chosen.count >= 2 ? chosen : []
    }

    /// How each frame was exposed against the first, in stops (0 when it cannot be told).
    static func exposureStops(_ frames: [Frame]) -> [Float] {
        guard let base = frames.first?.exposure, base > 0 else { return frames.map { _ in 0 } }
        return frames.map { frame in
            guard let value = frame.exposure, value > 0 else { return 0 }
            let stops = Float(log2(value / base))
            return stops.isFinite ? min(max(stops, -8), 8) : 0
        }
    }

    /// The mode a stack is written down as: the same exposure throughout, or a bracket.
    static func mode(for stops: [Float]) -> RawBurstStackMode {
        stops.allSatisfy { abs($0) < 0.25 } ? .uniform3 : .hdrBracket3
    }

    /// The frames merged by the engine into flat scene light (no exposure, shoulder or grain yet: those are the develop's, so
    /// the RAW slider can redo them). nil when the first frame is not a Bayer RAW.
    static func merge(_ frames: [Data]) -> RawStack? {
        let facts = frames.enumerated().map { Frame(id: String($0.offset), facts: RawRecipes.facts(of: $0.element)) }
        let stops = exposureStops(facts)
        guard let output = try? MultiPhotoCompositionProcessor().stackBayerBurst(
            dngFrames: frames, exposureStops: stops, settings: BayerDevelopSettings(exposureEV: 0, highlightRolloff: 0), grain: 0)
        else { return nil }
        return RawStack(flat: output.image, frames: frames.count, merged: output.mergedFrameCount, mode: mode(for: stops))
    }

    /// "Stack 3 RAW photos".
    static func buttonTitle(_ count: Int) -> String { "Stack \(count) RAW photos" }

    static func mergedText(merged: Int, of count: Int) -> String? {
        guard merged < count else { return nil }
        return merged <= 1
            ? "These RAW photos could not be merged; the first one is shown alone."
            : "Only \(merged) of \(count) RAW photos could be merged."
    }

    /// The frames of a stack in one file: "BOKKISTK", version, count, each frame's length (64-bit), then the frames. The first
    /// frame is the reference. Anything that does not add up exactly is not a stack.
    enum Bundle {
        static let magic = Data("BOKKISTK".utf8)
        static let version: UInt32 = 1
        static let fileExtension = "bokkistack"
        /// One DNG of a 48 MP Bayer frame is about 100 MB; anything far above is not a frame.
        static let maximumFrameBytes = 400_000_000

        static func isBundle(_ data: Data) -> Bool { data.count > magic.count && data.prefix(magic.count) == magic }

        static func encode(_ frames: [Data]) -> Data? {
            guard (2...RawStacking.maximumFrames).contains(frames.count),
                  frames.allSatisfy({ !$0.isEmpty && $0.count <= maximumFrameBytes }) else { return nil }
            var out = magic
            func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { out.append(contentsOf: $0) } }
            append(version)
            append(UInt32(frames.count))
            frames.forEach { append(UInt64($0.count)) }
            frames.forEach { out.append($0) }
            return out
        }

        static func frames(in data: Data) -> [Data]? {
            guard isBundle(data) else { return nil }
            var offset = data.startIndex + magic.count
            func read<T: FixedWidthInteger>(_: T.Type) -> T? {
                let size = MemoryLayout<T>.size
                guard data.endIndex - offset >= size else { return nil }
                var value: T = 0
                withUnsafeMutableBytes(of: &value) { $0.copyBytes(from: data[offset..<offset + size]) }
                offset += size
                return T(littleEndian: value)
            }
            guard read(UInt32.self) == version, let count = read(UInt32.self).map(Int.init),
                  (2...RawStacking.maximumFrames).contains(count) else { return nil }
            var lengths: [Int] = []
            for _ in 0..<count {
                guard let length = read(UInt64.self), length > 0, length <= UInt64(maximumFrameBytes) else { return nil }
                lengths.append(Int(length))
            }
            guard lengths.reduce(0, +) == data.endIndex - offset else { return nil }
            return lengths.map { length in
                defer { offset += length }
                return Data(data[offset..<offset + length])
            }
        }
    }
}
