import CameraContracts
import CameraLUTCore
import CameraLUTRender
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// A look the app offers: a shared preset, or the untouched picture when `cube` is nil.
struct FilterLook: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let group: String?
    let cube: CubeLUT?
    /// A second table for what is behind the subject (`SplitLook`); nil for an ordinary look.
    var back: CubeLUT? = nil
    // Per-edit opt-in. A stored project, shortcut or imported cube must not silently inherit a new recipe.
    static let seoulID = "shotguide-summer_platform"
    enum SceneEdition: Int, Sendable {
        case legacy = 0, seoul = 1, fiveCities = 2

        func includes(_ id: String) -> Bool {
            switch self {
            case .legacy: return false
            case .seoul: return id == FilterLook.seoulID
            case .fiveCities:
                return OsmoSlate.adaptiveCities.contains(id)
            }
        }
    }
    var sceneEdition: SceneEdition = .legacy

    func adaptsScene(intensity: Double, isHDR: Bool) -> Bool {
        guard sceneEdition.includes(id), intensity > 0, !isHDR, let cube else { return false }
        return CameraAdaptiveLook.supports(cube)
    }

    func adaptsPhoto(_ photo: FilterEngine.Photo, intensity: Double, cutout: Cutout?) -> Bool {
        cutout == nil && !photo.isPoster &&
            adaptsScene(intensity: intensity, isHDR: photo.info.isHDR || photo.info.gainMap != nil)
    }

    /// Not for movies: a look the engine keeps for photos, and every look with a second table (대표 2026-11-30): a movie
    /// cannot be divided frame by frame, and the subject's table alone would flatten its background.
    var isPhotoOnly: Bool { back != nil || CameraLUTPresets.isPhotoOnly(id) }

    /// Follow the identifier used by the renderer, including frozen recipes.
    var usesColorFormula: Bool {
        guard let cube, let recipe = CameraLUTRecipe.recipe(forIdentifier: cube.descriptor.identifier) else { return false }
        return recipe.replacesCube && !recipe.isIdentity
    }

    static func == (a: FilterLook, b: FilterLook) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// The photo being edited: what the shared engine needs, kept off the main thread.
actor FilterEngine {
    typealias PreCorrection = @Sendable (CIImage) -> CIImage

    /// What a photo file is, kept from loading so an export can keep its nature.
    enum PhotoFormat: String, Sendable {
        case heic, jpeg, png, tiff, dng, raw, other

        /// The name shown in the photo's facts.
        var label: String {
            switch self {
            case .heic: "HEIC"
            case .jpeg: "JPG"
            case .png: "PNG"
            case .tiff: "TIFF"
            case .dng: "DNG"
            case .raw: "RAW"
            case .other: "Photo"
            }
        }
    }

    /// Facts about the source file. Not `Sendable` by type (ImageIO dictionaries), but never mutated after loading.
    struct SourceInfo: @unchecked Sendable {
        /// The file exactly as read; "Original" with nothing else to do returns these bytes.
        let data: Data
        let uti: String
        let format: PhotoFormat
        /// Bits per colour component of the file (8, 10, 16 ...); RAW counts as deeper than 8.
        let bitDepth: Int
        let colorSpaceName: String?
        let isWideGamut: Bool
        /// PQ or HLG transfer.
        let isHDR: Bool
        /// The Apple or ISO HDR gain map, if the file has one.
        let gainMap: CameraLUTAuxiliaryImage?
        /// EXIF orientation of the stored pixels (1 when none); `Photo.source` is already upright.
        let orientation: Int
        /// The whole ImageIO properties dictionary of the first image (EXIF, TIFF, GPS, maker data ...). Var only so a save can
        /// add the RAW develop recipe to the copy it writes (`withRawRecipe`).
        var properties: [String: Any]
        /// The file's XMP and other tags.
        let metadata: CGImageMetadata?
        let colorReference: CameraColorReference?
        /// The file's own date (Files, a batch item), when it came as a file; the date stamp's fallback.
        var fileDate: Date?

        /// The day a date stamp prints: when the camera took it, else the file's date, else today.
        var stampDate: StampDate {
            StampDate.captured(properties) ?? StampDate(date: fileDate ?? Date(), timeZone: .current)
        }

        var hasGainMap: Bool { gainMap != nil }
        /// The file has an alpha channel (PNG, some HEIC and TIFF). Such a picture is laid on white, here and in a saved file.
        var hasAlpha: Bool { properties[kCGImagePropertyHasAlpha as String] as? Bool == true }
        var isDeep: Bool { bitDepth > 8 || format == .raw || format == .dng }
    }

    struct Photo: Sendable {
        let source: CIImage
        let preview: CIImage
        let thumbnail: CIImage
        let faces: [CGRect]
        let previewColors: CameraLUTFaceColors?
        let info: SourceInfo
        /// How a DNG / RAW was developed (nil for every other file); `FilterEngine.redeveloped` makes the photo again with new values.
        var rawDevelop: RawDevelopParams?
        /// Which develop path made the preview (and makes the export): nil for a file that is not RAW.
        var rawEngine: RawDevelopEngine?
        /// The develop exposure the RAW took (matched or from a recipe), written into the recipe of what is saved from it.
        var rawExposureEV: Float?
        /// Several RAW frames merged into this one (`RawStacking`); `info` is then the reference frame's. nil for one frame.
        var rawStack: RawStack?
        /// A movie's still, shown while the movie is edited. What a movie cannot have (a two-table look's division) is not drawn on it.
        var isPoster = false

        /// The same photo drawn smaller (long edge `side`), for the picture while a slider is dragged: only the preview and thumbnail
        /// shrink; the face boxes stay as they are, because they are normalised (0…1) and so do not depend on the picture's size.
        func reduced(to side: CGFloat) -> Photo {
            let long = max(preview.extent.width, preview.extent.height)
            guard long > 0, side > 0, side < long * 0.95 else { return self }
            let k = side / long
            let scale = CGAffineTransform(scaleX: k, y: k)
            var small = Photo(source: source, preview: preview.transformed(by: scale), thumbnail: thumbnail, faces: faces,
                              previewColors: previewColors, info: info, rawDevelop: rawDevelop, rawEngine: rawEngine,
                              rawExposureEV: rawExposureEV, rawStack: rawStack)
            small.isPoster = isPoster
            return small
        }

        var formatLabel: String { info.format.label }
        /// The colour reference BOKKI CAM wrote into the file, if any.
        var colorReference: CameraColorReference? { info.colorReference }
    }

    /// What an export refuses to do, in words the person can act on.
    enum PhotoError: Error, LocalizedError, Equatable {
        case tooLarge
        /// A two-table look whose division could not be made: saved with one table, the background would be flattened.
        case notDivided

        var errorDescription: String? {
            switch self {
            case .tooLarge: "This photo is too large to filter on this device."
            case .notDivided: "This look could not separate the subject from the background, so the photo was not saved. Try again."
            }
        }
    }

    /// The most pixels a photo may have to be filtered: 8-bit pictures up to about 120 MP, deeper ones (10-bit, RAW)
    /// up to about 60 MP, because those render in 16-bit float.
    static let maxPixels8Bit = 120_000_000.0
    static let maxPixelsDeep = 60_000_000.0

    static func isTooLarge(extent: CGRect, deep: Bool) -> Bool {
        guard !extent.isInfinite, !extent.isNull, extent.width.isFinite, extent.height.isFinite else { return true }
        return extent.width * extent.height > (deep ? maxPixelsDeep : maxPixels8Bit)
    }

    /// JPEG output quality. ImageIO's 1.0 is the only setting that keeps full-resolution chroma and the
    /// finest quantisation (anything below it drops to 4:2:0: mean error 0.7 against 5.9 levels in a
    /// chroma-heavy test); it costs about 4x the bytes of 0.98, which is the price of "no quality loss".
    static let jpegQuality = 1.0
    static let heicQuality = 1.0

    private let renderer = CameraLUTRenderer()
    private let readback = CIContext(options: [.cacheIntermediates: false])
    private var prepared: [String: CameraPreparedLUTCube] = [:]
    /// How the last photo that met a two-table look was divided (`SplitLook.mask`); the same photo at any size reuses it.
    /// The photo is not kept alive by it, and a division that could not be made is not kept: the next drawing tries again.
    private final class Division {
        weak var source: CIImage?
        let mask: CGImage
        init(source: CIImage, mask: CGImage) { self.source = source; self.mask = mask }
    }
    private var split: Division?

    /// `quick` (a look's small picture in the row): the photo's own light and focus on that picture, without Vision and without
    /// keeping it, unless the photo was divided already. Opening a photo must not wait on Vision for a look nobody chose.
    private func splitMask(for photo: Photo, quick: CIImage? = nil) -> CGImage? {
        if let split, let source = split.source, source === photo.source { return split.mask }
        if let quick { return SplitLook.mask(for: quick, context: readback, subject: nil) }
        guard let mask = SplitLook.mask(for: photo.preview, context: readback) else { return nil }
        split = Division(source: photo.source, mask: mask)
        return mask
    }
    /// Prepared cubes kept at once (about 1 MB each); one more evicts another, so the whole set (about 30 MB) is never held.
    static let preparedLimit = 16
    /// The hue strip before any look is the same for every photo and look: drawn once.
    private var plainSpectrum: UIImage?

    /// The shared cities, without the identity and Custom entries, with "Original" first.
    static func loadLooks() -> [FilterLook] {
        guard let directory = Bundle.main.resourceURL?.appendingPathComponent("LUTs", isDirectory: true) else { return [] }
        let cubes = CameraLUTPresets.load(cubesIn: directory, onSkipped: nil)
        let cities = cubes.compactMap { cube -> FilterLook? in
            guard let group = CameraLUTPresets.group(forIdentifier: cube.descriptor.identifier) else { return nil }
            var look = FilterLook(id: cube.descriptor.identifier, name: cube.descriptor.name, group: group, cube: cube)
            // A bundled look with a second table (Sokcho): the engine holds the table, this app divides the photo (`SplitLook`).
            look.back = CameraLUTSplit.back(forIdentifier: look.id)
            return look
        }
        return [FilterLook(id: "original", name: "Original", group: nil, cube: nil)] + cities
    }

    /// Compiles the looks' kernels ahead of their first use. Not on the actor: it takes seconds (8.1 s in a debug build on an
    /// iPhone 11 Pro), and a photo opened meanwhile must not queue behind it. The engine's kernel caches are locked.
    nonisolated func warmUp() async {
        await Task.detached(priority: .utility) { CameraLUTRecipe.warmUpKernels() }.value
    }

    /// A DNG / RAW file, by its type. These go through `CIRAWFilter` (`loadRaw`); everything else through ImageIO.
    static func isRawFile(_ data: Data) -> Bool {
        guard let imageSource = CGImageSourceCreateWithData(data as CFData, nil), let uti = CGImageSourceGetType(imageSource) as String? else { return false }
        return uti == "com.adobe.raw-image" || UTType(uti)?.conforms(to: .rawImage) == true
    }

    /// Recipes known in this run (`RawRecipeBook`): a RAW whose exposure one describes opens with it.
    nonisolated let recipes = RawRecipeBook()

    /// `rawDevelop` nil: a RAW opens with the recipe known for its exposure, else with the standard values. A stack file
    /// (`RawStacking.Bundle`) is merged and opens as one RAW.
    func load(_ data: Data, fileDate: Date? = nil, rawDevelop: RawDevelopParams? = nil) -> Photo? {
        if let frames = RawStacking.Bundle.frames(in: data) {
            return loadStack(frames, fileDate: fileDate, params: rawDevelop ?? recipeParams(for: frames[0]))
        }
        if Self.isRawFile(data), let raw = loadRaw(data, fileDate: fileDate, params: rawDevelop ?? recipeParams(for: data)) { return raw }
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }
        var info = Self.sourceInfo(data: data, image: source)
        info.fileDate = fileDate
        // What is shown is what is saved: a picture with transparency is laid on white (see `exportWithFacts`), not left to
        // show whatever is behind the screen.
        var shown = info.hasAlpha ? Self.flattenedOnWhite(source) : source
        var thumbnailSource = shown
        // A big photo is decoded once, at the size it is shown, and kept as pixels. Left lazy, every preview, thumbnail and graph
        // decoded the whole file again (48 MP: 0.4 s per preview, 20 s for the row of thumbnails). RAW and HDR keep the lazy path:
        // their development and range are not ImageIO's to decide.
        let long = max(source.extent.width, source.extent.height)
        if long > Self.previewSide * 1.5, !info.isHDR, info.format != .raw, info.format != .dng,
           let small = Self.downsampled(data, side: Int(Self.previewSide)) {
            shown = info.hasAlpha ? Self.flattenedOnWhite(small) : small
            thumbnailSource = Self.pixels(of: shown, scaledTo: Self.thumbnailSide, context: readback) ?? shown
        }
        func scaled(_ image: CIImage, _ side: CGFloat) -> CIImage {
            let k = min(1, side / max(image.extent.width, image.extent.height))
            return image.transformed(by: CGAffineTransform(scaleX: k, y: k))
        }
        let preview = scaled(shown, Self.previewSide)
        let faces = CameraFaceRegionDetector.detect(in: preview)
        return Photo(source: source, preview: preview, thumbnail: scaled(thumbnailSource, Self.thumbnailSide), faces: faces,
                     previewColors: CameraFaceRegionDetector.colors(in: preview, faces: faces), info: info)
    }

    /// A movie's first frame loaded directly as a poster `Photo`, without JPEG round-trip or actor-blocking Vision face
    /// detection. Pre-bakes a 240px `thumbnail` once so the look strip renders immediately on any video.
    func loadPoster(_ frame: CGImage, fileDate: Date? = nil) -> Photo {
        let source = CIImage(cgImage: frame)
        let space = frame.colorSpace
        let name = space?.name as String?
        let isHDR = name.map { $0.contains("PQ") || $0.contains("HLG") } ?? false
        let info = SourceInfo(
            data: Data(), uti: UTType.jpeg.identifier, format: .jpeg,
            bitDepth: max(8, frame.bitsPerComponent), colorSpaceName: name,
            isWideGamut: space?.isWideGamutRGB ?? false, isHDR: isHDR,
            gainMap: nil, orientation: 1, properties: [:], metadata: nil,
            colorReference: nil, fileDate: fileDate)
        func scaled(_ image: CIImage, _ side: CGFloat) -> CIImage {
            let extent = image.extent
            let k = min(1, side / max(extent.width, extent.height, 1))
            return k < 1 ? image.transformed(by: CGAffineTransform(scaleX: k, y: k)) : image
        }
        let preview = scaled(source, Self.previewSide)
        let thumb = Self.pixels(of: preview, scaledTo: Self.thumbnailSide, context: readback) ?? scaled(preview, Self.thumbnailSide)
        var photo = Photo(source: source, preview: preview, thumbnail: thumb, faces: [], previewColors: nil, info: info)
        photo.isPoster = true
        return photo
    }

    /// A RAW developed to linear light by `CIRAWFilter`: the full-size picture stays lazy (it is only drawn at export), and the
    /// preview is decoded at its own size (`scaleFactor`) rather than decoded whole and shrunk. nil when the decoder cannot read
    /// the file; the caller then falls back to ImageIO.
    private func loadRaw(_ data: Data, fileDate: Date?, params: RawDevelopParams, stack: RawStack? = nil) -> Photo? {
        var params = params.clamped
        // A stack is always the own engine's (as in BOKKI CAM): Apple's decoder takes one file.
        if stack != nil { params.engine = .bokkiMetalZero }
        // The own engine first (Bayer DNG); Apple's decoder is the fallback and the lazy full-size picture.
        let developed = BayerDeveloper.developed(data, params: params, flat: stack?.flat)
        let own = developed?.image
        let apple = stack == nil ? RawDeveloper.develop(data, params: params) : nil
        guard let source = stack == nil ? apple?.image ?? own : own else { return nil }
        var info = Self.sourceInfo(data: data, image: source)
        info.fileDate = fileDate
        let long = max(source.extent.width, source.extent.height)
        let draftScale = Float(min(1, Self.previewSide / max(long, 1)))
        let shown: CIImage
        if let own {
            shown = own
        } else if draftScale < 0.95 {
            shown = RawDeveloper.develop(data, params: params, scale: draftScale)?.image ?? source
        } else {
            shown = source
        }
        func scaled(_ image: CIImage, _ side: CGFloat) -> CIImage {
            let extent = image.extent
            let k = min(1, side / max(extent.width, extent.height))
            guard k < 1 else { return image }
            return image.transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
                .applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        }
        // The preview is drawn once as half-float pixels (linear Display P3), so every slider move does not decode the RAW again.
        var preview = scaled(shown, Self.previewSide)
        if let linear = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3),
           let baked = readback.createCGImage(preview, from: preview.extent.integral, format: .RGBAh, colorSpace: linear) {
            preview = CIImage(cgImage: baked)
        }
        let faces = CameraFaceRegionDetector.detect(in: preview)
        return Photo(source: source, preview: preview, thumbnail: scaled(preview, Self.thumbnailSide), faces: faces,
                     previewColors: CameraFaceRegionDetector.colors(in: preview, faces: faces), info: info, rawDevelop: params,
                     rawEngine: own == nil ? .appleCIRAW : .bokkiMetalZero,
                     rawExposureEV: developed?.exposureEV ?? apple?.report.exposureEV, rawStack: stack)
    }

    /// The develop values of the recipe known for this RAW's exposure, else the standard ones.
    private func recipeParams(for data: Data) -> RawDevelopParams {
        recipes.recipe(forKey: RawRecipes.facts(of: data).captureKey).map { RawRecipes.params(from: $0) } ?? .standard
    }

    /// The frames merged by the engine (`stackBayerBurst`) into flat scene light, then developed like one frame of the first.
    /// nil when the first frame is not a Bayer RAW.
    private func loadStack(_ frames: [Data], fileDate: Date?, params: RawDevelopParams) -> Photo? {
        guard let stack = RawStacking.merge(frames) else { return nil }
        return loadRaw(frames[0], fileDate: fileDate, params: params, stack: stack)
    }

    /// What an export draws from: the own engine's full-size picture for a RAW it developed, else the photo's own source. Made at
    /// export time and dropped after it, so a 48 MP frame is not held while the person edits.
    private func exportBase(_ photo: Photo) -> CIImage {
        guard photo.rawEngine == .bokkiMetalZero, let params = photo.rawDevelop,
              let own = BayerDeveloper.developed(photo.info.data, params: params, flat: photo.rawStack?.flat) else { return photo.source }
        return own.image
    }

    // MARK: Retouch (2026-12-01)

    /// The photo's full-size picture as 8-bit Display P3 pixels, for the Retouch tools to change in place. nil when it is
    /// larger than `RetouchSession.maxPixels` or cannot be drawn.
    func retouchPixels(_ photo: Photo) -> CGImage? {
        let base = photo.info.hasAlpha ? Self.flattenedOnWhite(exportBase(photo)) : exportBase(photo)
        let extent = base.extent
        guard !extent.isInfinite, extent.width * extent.height <= RetouchSession.maxPixels,
              let space = CGColorSpace(name: CGColorSpace.displayP3) else { return nil }
        return readback.createCGImage(base, from: extent, format: .RGBA8, colorSpace: space)
    }

    /// The photo with its picture replaced by the retouched one: written as a new file of the same kind (JPEG stays JPEG,
    /// everything else HEIC) with the source's metadata, and opened again, so saving, projects and "Original" all use the
    /// retouched picture. The HDR gain map is left out: it still holds what was erased. nil when it cannot be written.
    func retouched(_ photo: Photo, image: CIImage) -> Photo? {
        let old = photo.info
        let info = SourceInfo(data: old.data, uti: old.uti, format: old.format == .jpeg ? .jpeg : .heic, bitDepth: 8,
                              colorSpaceName: old.isWideGamut ? (CGColorSpace.displayP3 as String) : old.colorSpaceName,
                              isWideGamut: old.isWideGamut, isHDR: false, gainMap: nil, orientation: 1, properties: old.properties,
                              metadata: old.metadata, colorReference: old.colorReference, fileDate: old.fileDate)
        guard let data = try? encode(image.cropped(to: image.extent), info: info, preCorrected: false, lookBaked: false, reference: nil),
              let again = load(data, fileDate: old.fileDate) else { return nil }
        return again
    }

    /// The same RAW developed again with other values; any other photo comes back unchanged.
    func redeveloped(_ photo: Photo, params: RawDevelopParams) -> Photo {
        guard photo.rawDevelop != nil, photo.rawDevelop != params.clamped,
              let again = loadRaw(photo.info.data, fileDate: photo.info.fileDate, params: params, stack: photo.rawStack) else { return photo }
        return again
    }

    static let previewSide: CGFloat = 1800
    static let thumbnailSide: CGFloat = 240

    /// The photo decoded by ImageIO at `side` pixels on the long edge, upright, in its own colour space.
    static func downsampled(_ data: Data, side: Int) -> CIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceShouldCacheImmediately: true,
                  kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary) else { return nil }
        return CIImage(cgImage: cg)
    }

    /// `image` reduced to `side` (Lanczos) and rendered to pixels once, so that drawing it again costs nothing upstream.
    static func pixels(of image: CIImage, scaledTo side: CGFloat, context: CIContext) -> CIImage? {
        let extent = image.extent
        guard !extent.isInfinite, extent.width > 0, extent.height > 0 else { return nil }
        let k = min(1, side / max(extent.width, extent.height))
        let small = image.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: k, kCIInputAspectRatioKey: 1])
        let bounds = small.extent.integral
        guard let cg = context.createCGImage(small, from: bounds, format: .RGBA8, colorSpace: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)) else { return nil }
        return CIImage(cgImage: cg)
    }

    static func sourceInfo(data: Data, image: CIImage) -> SourceInfo {
        let imageSource = CGImageSourceCreateWithData(data as CFData, nil)
        let uti = imageSource.flatMap { CGImageSourceGetType($0) } as String? ?? ""
        let properties = imageSource.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [String: Any] ?? [:]
        let type = UTType(uti)
        let format: PhotoFormat
        if uti == "public.heic" || uti == "public.heif" {
            format = .heic
        } else if type?.conforms(to: .jpeg) == true {
            format = .jpeg
        } else if type?.conforms(to: .png) == true {
            format = .png
        } else if type?.conforms(to: .tiff) == true {
            format = .tiff
        } else if uti == "com.adobe.raw-image" {
            format = .dng
        } else if type?.conforms(to: .rawImage) == true {
            format = .raw
        } else {
            format = .other
        }
        let space = image.colorSpace
        let name = space?.name as String?
        let isHDR = name.map { $0.contains("PQ") || $0.contains("HLG") } ?? false
        let isRaw = format == .raw || format == .dng
        // A RAW file has no colour space of its own; it is developed wide.
        let wide = space?.isWideGamutRGB ?? isRaw
        let depth = (properties[kCGImagePropertyDepth as String] as? Int) ?? 8
        return SourceInfo(
            data: data, uti: uti, format: format, bitDepth: depth, colorSpaceName: name, isWideGamut: wide, isHDR: isHDR,
            gainMap: imageSource.flatMap { CameraLUTAuxiliaryImage.gainMap(from: $0) },
            orientation: (properties[kCGImagePropertyOrientation as String] as? Int) ?? 1,
            properties: properties,
            metadata: imageSource.flatMap { CGImageSourceCopyMetadataAtIndex($0, 0, nil) },
            colorReference: ColorReferences.read(photoData: data))
    }

    /// `preCorrection` (the colour reference's matrix) runs before the look, then `match` (Match colors, a batch's per-item
    /// gain). The engine's own global input correction stays off: a batch has a different matrix for every file.
    private func graded(_ image: CIImage, look: FilterLook, photo: Photo, intensity: Double, usesFaces: Bool = true,
                        includesFinish: Bool = true, preCorrection: PreCorrection? = nil,
                        match: ToneMatch.Adjustment? = nil, light: LightEffects = .off, cutout: Cutout? = nil,
                        quickSplit: Bool = false, mustDivide: Bool = false) throws -> CIImage {
        // The basic adjustments (and Auto) run on what the look is given, after the colour reference and the match.
        let before = Self.beforeLook(image, preCorrection: preCorrection, match: match)
        let image = light.activePicture.map { $0.tone(before) } ?? before
        func apply(_ look: FilterLook) throws -> CIImage {
            guard let cube = look.cube else { return image }
            let colors = Self.faceColors(for: photo, lookID: look.id, usesFaces: usesFaces, preCorrection: preCorrection, match: match)
            func through(_ cube: CubeLUT, key: String) throws -> CIImage {
                let preparedCube: CameraPreparedLUTCube
                if let known = prepared[key] {
                    preparedCube = known
                } else {
                    preparedCube = try renderer.prepare(cube)
                    // Never this look's other table: the two would push each other out on every drawing.
                    if prepared.count >= Self.preparedLimit,
                       let other = prepared.keys.first(where: { $0 != look.id && $0 != look.id + SplitLook.backKey }) { prepared[other] = nil }
                    prepared[key] = preparedCube
                }
                return try renderer.filteredImage(image, lut: cube, intensity: intensity, preparedCube: preparedCube, canvas: image.extent,
                                                  faces: usesFaces ? photo.faces : [], faceColors: colors,
                                                  includesFinish: includesFinish, includesCorrection: false,
                                                  // This app divides a two-table look itself, by the subject it finds.
                                                  division: .off,
                                                  adaptiveLook: includesFinish && look.adaptsPhoto(photo, intensity: intensity, cutout: cutout))
            }
            var graded = try through(cube, key: look.id)
            // A look with a table for the background: the photo is divided once and each part takes its own table. The
            // graphs' test strips (no finish) are not photos and take the subject's table alone.
            // A movie's still is not divided either: the movie takes the subject's table alone.
            if includesFinish, !photo.isPoster, let back = look.back {
                if let mask = splitMask(for: photo, quick: quickSplit ? image : nil) {
                    graded = SplitLook.blend(front: graded, back: try through(back, key: look.id + SplitLook.backKey), mask: mask, extent: image.extent)
                } else if mustDivide {
                    // A saved file must not quietly take one table (a preview may: it is drawn again).
                    throw PhotoError.notDivided
                }
            }
            // A custom look's own finish, where the engine draws a bundled look's.
            return includesFinish ? UserFinish.apply(to: graded, id: look.id, canvas: image.extent, intensity: intensity,
                                                    faces: usesFaces ? photo.faces : []) : graded
        }
        var out = try apply(look)
        // Only the chosen part takes the look (or a look of its own); the rest is the picture as it came to the look, or the
        // rest's own look, joined by a soft edge.
        if let cutout {
            let inside = try cutout.insideLook.flatMap { $0.id == look.id ? nil : try apply($0) } ?? out
            let outside = try cutout.outsideLook.flatMap { $0.id == look.id ? nil : try apply($0) } ?? out
            out = cutout.blend(inside: inside, outside: outside, original: image)
        }
        // A backdrop is painted under the effects; taking it away and the outline come after them, and the date goes on top.
        var light = light
        var stamp: CameraDateStamp?
        let styled = cutout.flatMap { $0.style.isPlain ? nil : $0 }
        if let styled {
            out = styled.style.paintingBackdrop(out.cropped(to: image.extent), cutout: styled)
            stamp = light.dateStamp
            light.dateStamp = nil
        }
        if !light.isEmpty {
            // The cut-out's chosen part stays sharp under the bokeh's blur and clear of haze; dust keeps off faces.
            let context = LightEffects.Context(keep: cutout.map { $0.keep(extent: image.extent) }, faces: usesFaces ? photo.faces : [],
                                               date: photo.info.stampDate)
            out = light.apply(to: out, canvas: image.extent, context: context)
        }
        if let styled {
            out = styled.style.finishing(out.cropped(to: image.extent), cutout: styled)
            if let stamp {
                let date = photo.info.stampDate
                out = styled.style.isTransparent
                    ? Self.stampedOverClear(stamp, on: out, canvas: image.extent, date: date)
                    : stamp.apply(to: out, canvas: image.extent, date: date.date, timeZone: date.timeZone)
            }
        }
        return out
    }

    /// The date stamp on a picture with its background taken away. The stamp keeps the picture's alpha, so where nothing is left
    /// it would not be seen in the file: it is drawn alone on black and laid over the picture with its own coverage (its red,
    /// which is full in every LED colour).
    static func stampedOverClear(_ stamp: CameraDateStamp, on image: CIImage, canvas: CGRect, date: StampDate) -> CIImage {
        let black = CIImage(color: .black).cropped(to: canvas)
        let light = stamp.apply(to: black, canvas: canvas, date: date.date, timeZone: date.timeZone)
        let alone = light.applyingFilter("CIBlendWithRedMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: canvas), kCIInputMaskImageKey: light,
        ]).unpremultiplyingAlpha() // the colour is the light itself again, now with the coverage as its alpha
        return alone.composited(over: image).cropped(to: canvas)
    }

    /// Grey and white squares behind a picture whose background was taken away, so that what is gone can be seen.
    static func overCheckerboard(_ image: CIImage) -> CIImage {
        let extent = image.extent
        guard !extent.isInfinite else { return image }
        let squares = CIFilter(name: "CICheckerboardGenerator", parameters: [
            "inputColor0": CIColor(red: 1, green: 1, blue: 1), "inputColor1": CIColor(red: 0.8, green: 0.8, blue: 0.8),
            "inputWidth": max(4, min(extent.width, extent.height) / 40), "inputSharpness": 1,
            "inputCenter": CIVector(x: extent.minX, y: extent.minY),
        ])?.outputImage?.cropped(to: extent)
        return squares.map { image.composited(over: $0).cropped(to: extent) } ?? image
    }

    /// The colours the look's skin protection judges: the face and its surroundings as the look will see them. They were
    /// measured when the photo was opened, before any colour correction or match gain; once one of those changes the picture
    /// (a gain of up to two stops), the measure is taken again on the small preview with the same steps, so that a face that
    /// was brightened to match is not protected as the dark one it was. Only a look that has skin protection pays for it.
    static func faceColors(for photo: Photo, lookID: String, usesFaces: Bool, preCorrection: PreCorrection?,
                           match: ToneMatch.Adjustment?) -> CameraLUTFaceColors? {
        guard usesFaces else { return nil }
        let changes = preCorrection != nil || (match.map { !$0.isIdentity } ?? false)
        guard changes, !photo.faces.isEmpty, CameraLUTFaceGuard.strength(forIdentifier: lookID) != nil else { return photo.previewColors }
        let seen = beforeLook(photo.preview, preCorrection: preCorrection, match: match)
        return CameraFaceRegionDetector.colors(in: seen, faces: photo.faces) ?? photo.previewColors
    }

    /// What the look is given: the colour reference's correction, then the batch's match. One place, for the picture, the
    /// graphs and the export.
    static func beforeLook(_ image: CIImage, preCorrection: PreCorrection?, match: ToneMatch.Adjustment?) -> CIImage {
        let corrected = preCorrection?(image) ?? image
        return match?.apply(to: corrected) ?? corrected
    }

    /// The picture for the screen. `side` draws it smaller (a dragged slider asks for this). A call whose task was cancelled
    /// while it waited (a newer slider value is already queued) draws nothing: the drawing itself cannot be stopped, so without
    /// this a fast drag piles up pictures nobody will see and the screen falls behind the finger.
    func preview(_ photo: Photo, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true,
                 preCorrection: PreCorrection? = nil, match: ToneMatch.Adjustment? = nil, light: LightEffects = .off,
                 cutout: Cutout? = nil, side: CGFloat? = nil, poster: FrostedPoster? = nil) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        let photo = side.map { photo.reduced(to: $0) } ?? photo
        return render(photo.preview, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces, preCorrection: preCorrection,
               match: match, light: light, cutout: cutout, poster: poster)
    }

    /// How the open picture is like before any look, for the colour editor's automatic first guess.
    func tones(of photo: Photo) -> CustomRecipe.Measure? {
        LookScopes.pixels(photo.thumbnail, context: readback).flatMap { CustomRecipe.measure(rgba: $0.bytes) }
    }

    func thumbnail(_ photo: Photo, look: FilterLook, preCorrection: PreCorrection? = nil,
                   match: ToneMatch.Adjustment? = nil) -> UIImage? {
        guard !Task.isCancelled else { return nil }
        return render(photo.thumbnail, look: look, photo: photo, intensity: 1, preCorrection: preCorrection, match: match, quickSplit: true)
    }

    /// The graphs for one look at one strength.
    func scopes(_ photo: Photo, look: FilterLook, intensity: Double, usesFaces: Bool = true,
                preCorrection: PreCorrection? = nil, match: ToneMatch.Adjustment? = nil) -> LookScopes {
        var scopes = LookScopes()
        if let image = try? graded(photo.thumbnail, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces,
                                   preCorrection: preCorrection, match: match),
           let pixels = LookScopes.pixels(image.cropped(to: photo.thumbnail.extent), context: readback),
           let plain = LookScopes.pixels(Self.beforeLook(photo.thumbnail, preCorrection: preCorrection, match: match), context: readback) {
            scopes.measure(bytes: pixels.bytes, plain: plain.bytes)
        }
        // The look alone, on known colours: no faces, no position-dependent finish.
        func throughLook(_ colors: [SIMD3<Float>]) -> CIImage? {
            LookScopes.strip(colors).flatMap { try? graded($0, look: look, photo: photo, intensity: intensity, usesFaces: false, includesFinish: false) }
        }
        if let image = throughLook(LookScopes.greyRamp), let ramp = LookScopes.pixels(image, context: readback) {
            scopes.curves = (0..<3).map { channel in
                stride(from: channel, to: ramp.bytes.count, by: 4).map { Float(ramp.bytes[$0]) / 255 }
            }
        }
        if plainSpectrum == nil { plainSpectrum = LookScopes.strip(LookScopes.hueRamp).flatMap(stripImage) }
        scopes.spectrumBefore = plainSpectrum
        scopes.spectrumAfter = throughLook(LookScopes.hueRamp).flatMap(stripImage)
        return scopes
    }

    private func stripImage(_ image: CIImage) -> UIImage? {
        readback.createCGImage(image, from: image.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)).map { UIImage(cgImage: $0) }
    }

    private func render(_ image: CIImage, look: FilterLook, photo: Photo, intensity: Double, usesFaces: Bool = true,
                        preCorrection: PreCorrection? = nil, match: ToneMatch.Adjustment? = nil, light: LightEffects = .off,
                        cutout: Cutout? = nil, quickSplit: Bool = false, poster: FrostedPoster? = nil) -> UIImage? {
        guard let output = try? graded(image, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces,
                                       preCorrection: preCorrection, match: match, light: light, cutout: cutout, quickSplit: quickSplit) else { return nil }
        // The framing, (the frosted poster,) sharpening, vignette and grain come last, on the finished picture.
        let cropped = output.cropped(to: image.extent)
        let framed = Self.finishing(cropped, picture: light.activePicture, poster: poster, mask: poster == nil ? nil : posterMask(photo, cutout: cutout))
        // Preview the same gamut as the saved SDR image. A fixed P3 preview can retain
        // saturated highlights that the sRGB export clips, especially at full Otaru.
        let contract: CameraImageColorContract = look.adaptsPhoto(photo, intensity: intensity, cutout: cutout)
            ? Self.outputContract(for: photo.info) : .displayP3SDR
        let display = cutout?.style.isTransparent == true ? Self.overCheckerboard(framed) : framed
        guard let cgImage = try? renderer.createCGImage(display, colorContract: contract) else { return nil }
        return UIImage(cgImage: cgImage)
    }

    /// The file to share, keeping the source's nature at full quality: HEIC stays HEIC, JPEG stays JPEG, and PNG,
    /// TIFF, RAW and the rest become HEIC. A source deeper than 8 bits is written as 10-bit HEIF. The HDR gain map
    /// and all metadata (EXIF, TIFF, GPS, XMP, maker data) go with it, with the orientation set to 1 because the
    /// pixels were turned upright on loading. The size is the source's unless `maxLongEdge` asks for less.
    ///
    /// `preCorrection` is the colour reference's correction: when given, the output's reference is re-written as
    /// `appliedToPixels`; otherwise the source's metadata is carried unchanged. `reference` says which reference
    /// that is (it defaults to the one in the file). "Original" with no correction and no resize returns the
    /// file's own bytes. `match` is a batch's Match colors gain: it runs right after `preCorrection`, and an adjustment that
    /// changes something counts as a change of the pixels (no pass-through).
    func export(_ photo: Photo, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true, maxLongEdge: Int? = nil,
                preCorrection: PreCorrection? = nil, reference: ActiveColorReference? = nil,
                match: ToneMatch.Adjustment? = nil, watermark: Watermark.Spec? = nil, light: LightEffects = .off,
                cutout: Cutout? = nil) throws -> URL {
        try exportWithFacts(photo, look: look, intensity: intensity, usesFaces: usesFaces, maxLongEdge: maxLongEdge,
                            preCorrection: preCorrection, reference: reference, match: match, watermark: watermark, light: light, cutout: cutout).url
    }

    /// A finished photo export: the file, and what the engine did to make it.
    struct PhotoExport: Sendable {
        let url: URL
        let facts: ExportFacts
    }

    /// The framing, then the frosted poster (when there is one), then the sharpening, vignette and grain. Without a poster
    /// this is `PictureEdit.finish` itself, so nothing else changes. The subject `mask` covers the whole uncropped picture
    /// and goes through the same framing, so the glass stays on the subject after a crop or a turn.
    nonisolated static func finishing(_ image: CIImage, picture: PictureEdit?, poster: FrostedPoster?, mask: CGImage?) -> CIImage {
        guard let poster else { return picture.map { $0.finish(image) } ?? image }
        let geometry = picture?.geometry ?? PictureGeometry()
        let framed = geometry.isIdentity ? image : geometry.apply(to: image)
        let placed = mask.flatMap { mask -> CIImage? in
            guard mask.width > 0, mask.height > 0 else { return nil }
            let e = image.extent
            let over = CIImage(cgImage: mask, options: [.colorSpace: NSNull()])
                .transformed(by: CGAffineTransform(scaleX: e.width / CGFloat(mask.width), y: e.height / CGFloat(mask.height)))
                .transformed(by: CGAffineTransform(translationX: e.minX, y: e.minY))
            return geometry.isIdentity ? over : geometry.apply(to: over)
        }
        let postered = FrostedPoster.apply(poster, to: framed, placedMask: placed)
        return picture.map { $0.adjust.finish(postered) } ?? postered
    }

    /// The subject for the frosted poster: the cut-out's mask (as the person corrected it) when there is one, otherwise the
    /// photo's own division (`SplitLook.mask`, made once per photo). nil when no subject is found: the whole panel is frosted.
    private func posterMask(_ photo: Photo, cutout: Cutout?) -> CGImage? {
        cutout?.mask ?? splitMask(for: photo)
    }

    /// `export`, with the facts of what was made. Same work, same file.
    func exportWithFacts(_ photo: Photo, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true, maxLongEdge: Int? = nil,
                         preCorrection: PreCorrection? = nil, reference: ActiveColorReference? = nil,
                         match: ToneMatch.Adjustment? = nil, watermark: Watermark.Spec? = nil,
                         light: LightEffects = .off, cutout: Cutout? = nil, decor: Decoration? = nil,
                         upscale: CGFloat = 1) throws -> PhotoExport {
        let started = Date()
        let info = photo.info
        let long = max(photo.source.extent.width, photo.source.extent.height)
        // "Upscale ×2" (2026-12-01): held to what a save may hold; it replaces the long-edge limit.
        let sourceScale = Upscale.factor(for: photo.source.extent.size, wanted: upscale, deep: info.isDeep || info.isHDR)
        let resizes = sourceScale > 1 || (maxLongEdge.map { $0 > 0 && CGFloat($0) < long } ?? false)
        let isOriginal = (look.cube == nil || intensity <= 0) && cutout == nil
        let url: URL
        let data: Data
        var facts: ExportFacts
        let matches = match.map { !$0.isIdentity } ?? false
        // A stack is never handed back as its first frame's file.
        if isOriginal, photo.rawStack == nil, Self.keepsRawFile(photo.rawDevelop), preCorrection == nil, !matches, !resizes,
           watermark == nil, light.isEmpty, decor == nil {
            data = info.data
            url = try ExportFiles.makeURL(look: look.name, extension: Self.originalExtension(for: info))
            facts = ExportFacts(kind: .photo, format: ExportFacts.photoName(info.format), bitDepth: info.bitDepth > 0 ? info.bitDepth : 8,
                                isHDR: info.isHDR, size: photo.source.extent.size, isOriginal: true)
        } else {
            guard !Self.isTooLarge(extent: photo.source.extent, deep: info.isDeep || info.isHDR) else { throw PhotoError.tooLarge }
            // A picture with transparency (PNG) is laid on white first: neither JPEG nor the 10-bit encoder keeps it, and
            // transparent pixels are black underneath.
            let developed = exportBase(photo)
            let base = info.hasAlpha ? Self.flattenedOnWhite(developed) : developed
            let graded = try graded(base, look: look, photo: photo, intensity: intensity, usesFaces: usesFaces,
                                    preCorrection: preCorrection, match: match, light: light, cutout: cutout, mustDivide: true)
            var whole = graded.cropped(to: developed.extent)
            // Framed (and given the frosted poster, sharpened, vignetted, grained) at full size, before any resize.
            let poster = decor?.poster
            whole = Self.finishing(whole, picture: light.activePicture, poster: poster, mask: poster == nil ? nil : posterMask(photo, cutout: cutout))
            // Words, stickers, a drawing and a frame, drawn at the photo's own size (`DecorRenderer`), before any resize.
            if let decor { whole = DecorRenderer.applied(decor, to: whole, info: ShotInfo.read(info.properties, date: info.stampDate)) }
            // "Upscale ×2" enlarges what is made; otherwise the long-edge limit.
            let deep = info.isDeep || info.isHDR
            guard !Self.isTooLarge(extent: whole.extent, deep: deep) else { throw PhotoError.tooLarge }
            let enlarge = Upscale.factor(for: whole.extent.size, wanted: upscale, deep: deep)
            let resized = enlarge > 1 ? Upscale.apply(whole, factor: enlarge) : Self.resized(whole, maxLongEdge: maxLongEdge)
            // The mark goes on after the size is final, so it is the same share of every picture.
            // It keeps clear of a date stamp (same short-side share, so the box is found on the final size).
            let stamp = light.stampBox(canvas: resized.extent, date: info.stampDate)
            let finished = watermark.map { Watermark.apply($0, to: resized, avoiding: stamp) } ?? resized
            // The adjustments change the colours as a look does: the colour reference no longer describes the pixels.
            let bakesColour = !isOriginal || light.activePicture.map { !$0.adjust.tonesAreEmpty } ?? false
            // A background taken away needs a file that keeps transparency: PNG.
            let transparent = cutout?.style.isTransparent == true
            let used = reference ?? info.colorReference.map { ActiveColorReference($0) }
            // A picture developed from a RAW says how, for this app (or BOKKI CAM) to open the RAW the same way again.
            let withRecipe = Self.withRawRecipe(info, photo: photo, look: isOriginal ? nil : look, intensity: intensity)
            data = try transparent
                ? encodePNG(finished, info: withRecipe, preCorrected: preCorrection != nil, lookBaked: bakesColour, reference: used)
                : encode(finished, info: withRecipe, preCorrected: preCorrection != nil, lookBaked: bakesColour, reference: used,
                         framing: light.activePicture?.geometry, uprightSize: developed.extent.size, border: decor?.frame)
            url = try ExportFiles.makeURL(look: look.name, extension: transparent ? "png" : info.format == .jpeg ? "jpg" : "heic")
            let written = transparent
                ? (name: "PNG", bitDepth: info.isDeep && !info.isHDR ? 16 : 8, isHDR: false)
                : ExportFacts.encodedPhoto(format: info.format, isDeep: info.isDeep, isHDR: info.isHDR)
            facts = ExportFacts(kind: .photo, format: written.name, bitDepth: written.bitDepth, isHDR: written.isHDR,
                                size: finished.extent.size)
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            ExportFiles.discard(url)
            throw error
        }
        facts.seconds = Date().timeIntervalSince(started)
        facts.sourceBytes = Int64(info.data.count)
        facts.outputBytes = Int64(data.count)
        return PhotoExport(url: url, facts: facts)
    }

    /// `info` with the RAW develop recipe of `photo` in its Exif user comment (a RAW only; any other photo's info is unchanged).
    nonisolated static func withRawRecipe(_ info: SourceInfo, photo: Photo, look: FilterLook?, intensity: Double) -> SourceInfo {
        guard let params = photo.rawDevelop else { return info }
        var exif = info.properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        let key = RawDevelopHandover.captureKey(dateTimeOriginal: exif[kCGImagePropertyExifDateTimeOriginal as String] as? String,
                                                subsecond: exif[kCGImagePropertyExifSubsecTimeOriginal as String].map { "\($0)" })
        let bundled = look.flatMap { $0.cube != nil && CameraLUTPresets.group(forIdentifier: $0.id) != nil ? $0.id : nil }
        let recipe = RawRecipes.recipe(engine: photo.rawEngine, params: params, exposureEV: photo.rawExposureEV, captureKey: key,
                                       stack: photo.rawStack.map { ($0.mode, $0.merged) }, lookID: bundled, lookAmount: intensity)
        guard let comment = RawDevelopHandover.comment(for: recipe) else { return info }
        exif[kCGImagePropertyExifUserComment as String] = comment
        var out = info
        out.properties[kCGImagePropertyExifDictionary as String] = exif
        return out
    }

    /// Whether an untouched save may hand back the file itself: not for a RAW developed with other values than it opens with,
    /// since the picture on screen is that development (대표 2026-11-28). Any photo that is not RAW (nil) may.
    nonisolated static func keepsRawFile(_ develop: RawDevelopParams?) -> Bool {
        guard let develop else { return true }
        return develop.clamped == RawDevelopParams.standard.clamped
    }

    static func flattenedOnWhite(_ image: CIImage) -> CIImage {
        guard !image.extent.isInfinite else { return image }
        return image.composited(over: CIImage(color: .white).cropped(to: image.extent)).cropped(to: image.extent)
    }

    private static func originalExtension(for info: SourceInfo) -> String {
        switch info.format {
        case .heic: "heic"
        case .jpeg: "jpg"
        case .png: "png"
        case .tiff: "tiff"
        case .dng: "dng"
        default: UTType(info.uti)?.preferredFilenameExtension ?? "img"
        }
    }

    /// High-quality downscale to `maxLongEdge` (Lanczos); a smaller picture is never enlarged.
    static func resized(_ image: CIImage, maxLongEdge: Int?) -> CIImage {
        let extent = image.extent
        let long = max(extent.width, extent.height)
        guard let maxLongEdge, maxLongEdge > 0, CGFloat(maxLongEdge) < long else { return image }
        let k = CGFloat(maxLongEdge) / long
        let width = max(1, (extent.width * k).rounded()), height = max(1, (extent.height * k).rounded())
        let yScale = height / extent.height
        let moved = image.clampedToExtent().transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
        return moved.applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: yScale, kCIInputAspectRatioKey: (width / extent.width) / yScale
        ]).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
    }

    /// The colour contract an export is written with: the source's gamut and transfer, 10-bit when it is deep or HDR.
    static func outputContract(for info: SourceInfo) -> CameraImageColorContract {
        let name = info.colorSpaceName ?? ""
        let isJPEG = info.format == .jpeg
        let hdr = info.isHDR && !isJPEG
        let deep = (info.isDeep || hdr) && !isJPEG
        let gamut: CameraColorGamut
        if name.contains("2020") || name.contains("2100") {
            gamut = .rec2020
        } else if hdr || info.isWideGamut {
            gamut = .displayP3
        } else {
            gamut = .sRGB
        }
        let transfer: CameraTransferFunction = hdr ? (name.contains("HLG") ? .hlg : .pq) : .sRGB
        let descriptor = CameraColorDescriptor(gamut: gamut, transferFunction: transfer, range: .full,
                                               bitDepth: deep ? .ten : .eight, dynamicRange: hdr ? .hdr : .sdr)
        return CameraImageColorContract(input: descriptor, working: descriptor, output: descriptor)
    }

    private func encode(_ image: CIImage, info: SourceInfo, preCorrected: Bool, lookBaked: Bool,
                        reference: ActiveColorReference?, framing: PictureGeometry? = nil, uprightSize: CGSize = .zero, border: FrameStyle? = nil) throws -> Data {
        let size = image.extent.size
        let properties = Self.outputProperties(from: info.properties, width: Int(size.width), height: Int(size.height))
        let metadata = Self.outputMetadata(info.metadata, width: Int(size.width), height: Int(size.height), properties: properties)
        let carried = Self.carriedMetadata(metadata, preCorrected: preCorrected, lookBaked: lookBaked, reference: reference)
        // A framed picture takes its gain map framed the same way (left out if it cannot be read).
        let auxiliary = info.gainMap.flatMap { Self.upright($0, orientation: info.orientation) }
            .flatMap { (framing ?? PictureGeometry()).framedGainMap($0, source: uprightSize, border: border) }
            .map { [$0] } ?? []
        let contract = Self.outputContract(for: info)
        if info.format == .jpeg {
            return try renderer.jpegRepresentation(of: image, colorContract: contract, quality: Self.jpegQuality,
                                                   metadata: carried, properties: properties, auxiliaryImages: auxiliary)
        }
        if contract.output.bitDepth != .eight {
            return try renderer.heif10Representation(of: image, colorContract: contract, quality: Self.heicQuality,
                                                      metadata: carried, properties: properties, auxiliaryImages: auxiliary)
        }
        return try renderer.heifRepresentation(of: image, colorContract: contract, quality: Self.heicQuality,
                                               metadata: carried, properties: properties, auxiliaryImages: auxiliary)
    }

    private static func carriedMetadata(_ metadata: CGImageMetadata?, preCorrected: Bool, lookBaked: Bool,
                                        reference: ActiveColorReference?) -> CGImageMetadata? {
        let carried = ColorReferences.photoMetadata(source: metadata, active: reference, correctionApplied: preCorrected)
        // A look is now in the pixels and the correction was not applied: the reference must not stay to be applied
        // on top of graded pixels when the file is opened again.
        if lookBaked, !preCorrected, let kept = carried, let found = CameraColorReference.reference(in: kept), !found.appliedToPixels {
            return ColorReferences.strippingReference(from: kept)
        }
        return carried
    }

    /// A picture with transparency, as PNG with the source's metadata: 16 bits for a deep source, the HDR gain map left out.
    private func encodePNG(_ image: CIImage, info: SourceInfo, preCorrected: Bool, lookBaked: Bool,
                           reference: ActiveColorReference?) throws -> Data {
        let size = image.extent.size
        let properties = Self.outputProperties(from: info.properties, width: Int(size.width), height: Int(size.height))
        let metadata = Self.carriedMetadata(Self.outputMetadata(info.metadata, width: Int(size.width), height: Int(size.height), properties: properties),
                                            preCorrected: preCorrected, lookBaked: lookBaked, reference: reference)
        let name = info.isWideGamut || info.isHDR ? CGColorSpace.displayP3 : CGColorSpace.sRGB
        let data = NSMutableData()
        guard let space = CGColorSpace(name: name),
              let picture = readback.createCGImage(image, from: image.extent, format: info.isDeep && !info.isHDR ? .RGBA16 : .RGBA8,
                                                   colorSpace: space),
              let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CameraLUTRenderError.outputUnavailable
        }
        CGImageDestinationAddImageAndMetadata(destination, picture, metadata, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CameraLUTRenderError.outputUnavailable }
        return data as Data
    }

    /// The source's properties for the output: everything descriptive stays; what describes the old file's
    /// pixels, container or colour encoding goes; orientation becomes 1 and the pixel size the new one.
    static func outputProperties(from source: [String: Any], width: Int, height: Int) -> [CFString: Any] {
        let dropped: Set<String> = [
            kCGImagePropertyPixelWidth, kCGImagePropertyPixelHeight, kCGImagePropertyDepth, kCGImagePropertyColorModel,
            kCGImagePropertyProfileName, kCGImagePropertyHasAlpha, kCGImagePropertyFileSize, kCGImagePropertyIsFloat,
            kCGImagePropertyIsIndexed, kCGImagePropertyJFIFDictionary, kCGImagePropertyPNGDictionary,
            kCGImagePropertyGIFDictionary, kCGImagePropertyHEICSDictionary, kCGImagePropertyRawDictionary,
            kCGImagePropertyDNGDictionary
        ].map { $0 as String }.reduce(into: Set<String>()) { $0.insert($1) }
        var result: [CFString: Any] = [:]
        for (key, value) in source where !dropped.contains(key) { result[key as CFString] = value }
        result[kCGImagePropertyOrientation] = 1
        if var tiff = result[kCGImagePropertyTIFFDictionary] as? [String: Any] {
            tiff[kCGImagePropertyTIFFOrientation as String] = 1
            result[kCGImagePropertyTIFFDictionary] = tiff
        }
        if var exif = result[kCGImagePropertyExifDictionary] as? [String: Any] {
            if let comment = exif[kCGImagePropertyExifUserComment as String] as? String {
                exif[kCGImagePropertyExifUserComment as String] = CaptureLook.outputComment(comment)
            }
            exif[kCGImagePropertyExifPixelXDimension as String] = width
            exif[kCGImagePropertyExifPixelYDimension as String] = height
            exif.removeValue(forKey: kCGImagePropertyExifColorSpace as String)
            result[kCGImagePropertyExifDictionary] = exif
        }
        return result
    }

    /// The source's XMP with orientation and pixel size brought in line with the rewritten picture.
    static func outputMetadata(_ source: CGImageMetadata?, width: Int, height: Int,
                               properties: [CFString: Any] = [:]) -> CGImageMetadata? {
        guard let source, let mutable = CGImageMetadataCreateMutableCopy(source) else { return source }
        // ImageIO can prefer the source metadata tag over a changed EXIF properties dictionary.
        // The two representations must agree or re-importing a rendered copy applies the look again.
        if let exif = properties[kCGImagePropertyExifDictionary] as? [String: Any],
           let comment = exif[kCGImagePropertyExifUserComment as String] as? String,
           comment.hasPrefix("BOKKI CAM;") || comment.hasPrefix("bokki-recipe:") {
            CGImageMetadataRemoveTagWithPath(mutable, nil, "exif:UserComment" as CFString)
            CGImageMetadataSetValueMatchingImageProperty(mutable, kCGImagePropertyExifDictionary,
                                                        kCGImagePropertyExifUserComment, comment as CFString)
        }
        func update(_ path: String, _ value: String) {
            if CGImageMetadataCopyTagWithPath(mutable, nil, path as CFString) != nil {
                CGImageMetadataSetValueWithPath(mutable, nil, path as CFString, value as CFString)
            }
        }
        update("tiff:Orientation", "1")
        update("exif:PixelXDimension", String(width))
        update("exif:PixelYDimension", String(height))
        update("tiff:ImageWidth", String(width))
        update("tiff:ImageLength", String(height))
        // The output is never RAW: develop settings of the RAW file (Camera Raw `crs:`) would mislead an editor.
        removeTags(in: mutable, namespace: "http://ns.adobe.com/camera-raw-settings/1.0/")
        return mutable
    }

    /// Removes the top-level tags of `namespace` (all of them, or only the one called `name`).
    static func removeTags(in metadata: CGMutableImageMetadata, namespace: String, name only: String? = nil) {
        guard let tags = CGImageMetadataCopyTags(metadata) as? [CGImageMetadataTag] else { return }
        for tag in tags {
            guard (CGImageMetadataTagCopyNamespace(tag) as String?) == namespace,
                  let name = CGImageMetadataTagCopyName(tag) as String?, only == nil || only == name,
                  let prefix = CGImageMetadataTagCopyPrefix(tag) as String? else { continue }
            CGImageMetadataRemoveTagWithPath(metadata, nil, "\(prefix):\(name)" as CFString)
        }
    }

    /// Bytes in one pixel of a gain map, from its PixelFormat; nil for a format not known.
    static func bytesPerPixel(pixelFormat: Int?, width: Int, bytesPerRow: Int) -> Int? {
        if let pixelFormat, let code = UInt32(exactly: pixelFormat) {
            switch code {
            case kCVPixelFormatType_OneComponent8: return 1
            case kCVPixelFormatType_OneComponent16Half, kCVPixelFormatType_OneComponent16, kCVPixelFormatType_TwoComponent8: return 2
            case kCVPixelFormatType_24RGB, kCVPixelFormatType_24BGR: return 3
            case kCVPixelFormatType_OneComponent32Float, kCVPixelFormatType_TwoComponent16Half, kCVPixelFormatType_32BGRA,
                 kCVPixelFormatType_32ARGB, kCVPixelFormatType_32RGBA, kCVPixelFormatType_32ABGR: return 4
            case kCVPixelFormatType_TwoComponent32Float, kCVPixelFormatType_64RGBAHalf: return 8
            case kCVPixelFormatType_128RGBAFloat: return 16
            default: break
            }
        }
        // No usable format: an unpadded row says it (bytesPerRow is a whole multiple of the width).
        guard pixelFormat == nil, width > 0, bytesPerRow % width == 0, (1...16).contains(bytesPerRow / width) else { return nil }
        return bytesPerRow / width
    }

    /// The gain map turned the same way as the pixels (orientation 1), so the map still lines up with the picture.
    static func upright(_ map: CameraLUTAuxiliaryImage, orientation: Int) -> CameraLUTAuxiliaryImage? {
        guard (2...8).contains(orientation) else { return map }
        let info = map.info as NSDictionary
        guard let data = info[kCGImageAuxiliaryDataInfoData as String] as? Data,
              let description = info[kCGImageAuxiliaryDataInfoDataDescription as String] as? [String: Any],
              let width = description["Width"] as? Int, let height = description["Height"] as? Int,
              let bytesPerRow = description["BytesPerRow"] as? Int, width > 0, height > 0, bytesPerRow >= width,
              height <= data.count / bytesPerRow else { return nil }
        // A map whose pixel size is not known is dropped rather than turned as garbage.
        guard let pixel = bytesPerPixel(pixelFormat: (description["PixelFormat"] as? NSNumber)?.intValue, width: width,
                                        bytesPerRow: bytesPerRow), width <= bytesPerRow / pixel else { return nil }
        let swaps = orientation >= 5
        let outWidth = swaps ? height : width, outHeight = swaps ? width : height
        var out = Data(count: outWidth * outHeight * pixel)
        data.withUnsafeBytes { (source: UnsafeRawBufferPointer) in
            out.withUnsafeMutableBytes { (target: UnsafeMutableRawBufferPointer) in
                for y in 0..<height {
                    for x in 0..<width {
                        let (dx, dy): (Int, Int)
                        switch orientation {
                        case 2: (dx, dy) = (width - 1 - x, y)
                        case 3: (dx, dy) = (width - 1 - x, height - 1 - y)
                        case 4: (dx, dy) = (x, height - 1 - y)
                        case 5: (dx, dy) = (y, x)
                        case 6: (dx, dy) = (height - 1 - y, x)
                        case 7: (dx, dy) = (height - 1 - y, width - 1 - x)
                        default: (dx, dy) = (y, width - 1 - x)
                        }
                        let from = y * bytesPerRow + x * pixel, to = (dy * outWidth + dx) * pixel
                        for b in 0..<pixel { target[to + b] = source[from + b] }
                    }
                }
            }
        }
        var newDescription = description
        newDescription["Width"] = outWidth
        newDescription["Height"] = outHeight
        newDescription["BytesPerRow"] = outWidth * pixel
        var newInfo = info as? [String: Any] ?? [:]
        newInfo[kCGImageAuxiliaryDataInfoData as String] = out
        newInfo[kCGImageAuxiliaryDataInfoDataDescription as String] = newDescription
        return CameraLUTAuxiliaryImage(type: map.type, info: newInfo as CFDictionary)
    }
}

#if DEBUG
extension FilterEngine {
    /// FilterBench "order": the look drawn on the full picture and then made smaller (what a save does), or the picture made
    /// smaller first and the look drawn on that. Faces are left out of both, since their places are the full picture's.
    func benchOrderRender(_ photo: Photo, look: FilterLook, maxLongEdge: Int, downscaleFirst: Bool) throws -> CGImage? {
        let developed = exportBase(photo)
        let out: CIImage
        if downscaleFirst {
            let small = Self.resized(developed, maxLongEdge: maxLongEdge)
            out = try graded(small, look: look, photo: photo, intensity: 1, usesFaces: false).cropped(to: small.extent)
        } else {
            let full = try graded(developed, look: look, photo: photo, intensity: 1, usesFaces: false).cropped(to: developed.extent)
            out = Self.resized(full, maxLongEdge: maxLongEdge)
        }
        let context = CIContext(options: [.cacheIntermediates: false])
        return context.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!)
    }
}
#endif
