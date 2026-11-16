@preconcurrency import AVFoundation
import CameraLUTCore
import CameraLUTRender
import CoreImage
import CoreTransferable
import UniformTypeIdentifiers
import VideoToolbox

/// A movie picked from the library, copied somewhere this app can keep reading it.
struct VideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            #if DEBUG
            FilterBench.importMark("picker_delivered")
            defer { FilterBench.importMark("copy") }
            #endif
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent("source-\(UUID().uuidString)")
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return VideoFile(url: copy)
        }
    }
}

/// Looks on movies. Unless `ExportSettings` ask for less, a saved movie matches its source: size, frame timing, codec,
/// bit rate, bit depth, colour tags, sound and the tracks and tags that are not the picture, on the hardware encoder.
/// The preview alone is reduced. Reading the source is in `VideoFilter+Source`, the encode in `VideoFilter+Transcode`.
enum VideoFilter {
    /// Frames rendering at once. A13 reaches the encoder's own speed at this many and no further.
    static let framesInFlight = VideoLimits.framesInFlight
    private static let previewSide: CGFloat = 1280

    struct Info: Sendable {
        let size: CGSize
        let duration: Double
    }

    static func info(_ url: URL) async throws -> Info {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let turned = natural.applying(transform)
        return Info(size: CGSize(width: abs(turned.width), height: abs(turned.height)),
                    duration: try await asset.load(.duration).seconds)
    }

    /// The first frame, as a still file the photo path can read for the thumbnails.
    static func poster(_ url: URL, side: CGFloat = 1800) async throws -> Data {
        #if DEBUG
        defer { FilterBench.importMark("poster") }
        #endif
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        let frame = try await generator.image(at: .zero).image
        guard let data = CIContext().jpegRepresentation(of: CIImage(cgImage: frame),
                                                        colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    // MARK: Preview

    /// Plays smaller than the file, so a 4K source keeps up on an old phone.
    static func previewComposition(_ url: URL, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true,
                                   conversion: DLogConversion? = nil,
                                   preCorrection: (@Sendable (CIImage) -> CIImage)? = nil) async throws -> AVVideoComposition {
        let asset = AVURLAsset(url: url)
        let info = try await info(url)
        let scale = min(1, previewSide / max(info.size.width, info.size.height))
        let canvas = CGRect(x: 0, y: 0, width: (info.size.width * scale).rounded(), height: (info.size.height * scale).rounded())
        let grade = try look.cube.map { try grader($0, intensity: intensity, usesFaces: usesFaces) }
        let composition = try await AVMutableVideoComposition(applyingFiltersTo: asset) { request in
            let small = request.sourceImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).cropped(to: canvas)
            let corrected = preCorrection?(small) ?? small
            let converted = conversion?.apply(to: corrected) ?? corrected
            let result = grade?(converted, request.compositionTime.seconds) ?? converted
            #if DEBUG
            FilterBench.countPreviewFrame()
            #endif
            return AVCIImageFilteringResult(resultImage: result.cropped(to: canvas), ciContext: nil)
        }
        composition.renderSize = canvas.size
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return composition
    }

    // MARK: Export

    enum ExportError: LocalizedError {
        case audioNotCarried
        case photoOnlyLook(String)
        case tooLarge
        case lookFailed

        var errorDescription: String? {
            switch self {
            case .audioNotCarried: "This movie's sound can't be kept."
            case .photoOnlyLook(let name): "\(name) is a look for photos only."
            case .tooLarge: "This video is too large to filter on this device."
            case .lookFailed: "The look could not be applied to this video."
            }
        }
    }

    /// A finished export. `isOriginal` means nothing had to change, so `url` is the source file itself and is not the
    /// export's to delete. `warnings` name what was left out (an extra video track, a track the writer could not take).
    struct Exported: Sendable {
        let url: URL
        let isOriginal: Bool
        let warnings: [String]
    }

    final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }

    /// The finished file; cancelling the calling task stops it and leaves nothing behind.
    /// A nil look re-encodes without a look, to measure the encoder alone (`forceReencode`); otherwise, when nothing
    /// changes the picture (no look, no conversion, no `preCorrection`, source settings), the source file comes back as it is.
    /// `preCorrection` runs on every frame, after the resize and before the conversion and the look.
    /// `outputMetadata` receives the source's movie-level metadata items and returns the ones the file is written with
    /// (the colour reference is re-written there when the correction was applied); nil carries the source's unchanged.
    static func export(_ source: URL, look: FilterLook?, intensity: Double = 1, usesFaces: Bool = true, conversion: DLogConversion? = nil,
                       settings: ExportSettings = ExportSettings(), preCorrection: (@Sendable (CIImage) -> CIImage)? = nil,
                       outputMetadata: (@Sendable ([AVMetadataItem]) -> [AVMetadataItem])? = nil, forceReencode: Bool = false, inFlight: Int = framesInFlight,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Exported {
        if let look, CameraLUTPresets.isPhotoOnly(look.id) { throw ExportError.photoOnlyLook(look.name) }
        let cube = look?.cube
        if cube == nil, conversion == nil, preCorrection == nil, !settings.changesVideo, !forceReencode {
            guard FileManager.default.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
            return Exported(url: source, isOriginal: true, warnings: [])
        }

        let asset = AVURLAsset(url: source)
        let plan = try await Plan.make(asset: asset, settings: settings)
        try ExportFiles.requireRoom(forBytes: plan.estimatedBytes)
        let failures = GradeFailures()
        let lookGrade = try cube.map { try grader($0, intensity: intensity, usesFaces: usesFaces, failures: failures) }
        var grade: (@Sendable (CIImage, Double) -> CIImage)?
        if lookGrade != nil || conversion != nil || preCorrection != nil {
            grade = { image, time in
                let corrected = preCorrection?(image) ?? image
                let converted = conversion?.apply(to: corrected) ?? corrected
                return lookGrade?(converted, time) ?? converted
            }
        }
        let output = try ExportFiles.makeURL(look: look?.name ?? "Video", extension: "mov")
        let flag = CancelFlag()

        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                do {
                    let warnings = try await transcode(plan, output: output, grade: grade, metadata: outputMetadata?(plan.metadata), inFlight: inFlight,
                                                        flag: flag, failures: failures, progress: progress)
                    return Exported(url: output, isOriginal: false, warnings: plan.warnings + warnings)
                } catch {
                    ExportFiles.discard(output)
                    throw error
                }
            }.value
        } onCancel: {
            flag.cancel()
        }
    }

    /// About how many bytes a movie exported with `settings` takes; nil when the file cannot be read.
    static func estimatedBytes(_ source: URL, settings: ExportSettings) async -> Int64? {
        try? await Plan.make(asset: AVURLAsset(url: source), settings: settings).estimatedBytes
    }

    /// The same work on every frame: faces looked up every 0.2 s of movie time unless turned off, then the whole look.
    /// A frame the look fails on goes through ungraded and is counted; the export decides what that many failures mean.
    private static func grader(_ cube: CubeLUT, intensity: Double, usesFaces: Bool, failures: GradeFailures? = nil) throws -> @Sendable (CIImage, Double) -> CIImage {
        let renderer = CameraLUTRenderer()
        let prepared = try renderer.prepare(cube)
        let tracker = usesFaces ? CameraFaceRegionTracker(interval: 0.2) : nil
        return { image, time in
            let faces = tracker?.faces(in: image, at: time) ?? []
            do {
                return try renderer.filteredImage(image, lut: cube, intensity: intensity, preparedCube: prepared,
                                                  canvas: image.extent, faces: faces)
            } catch {
                failures?.record()
                return image
            }
        }
    }
}
