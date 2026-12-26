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
        guard let track = try await mainVideoTrack(asset) else { throw CocoaError(.fileReadCorruptFile) }
        let (natural, transform) = try await track.load(.naturalSize, .preferredTransform)
        let turned = natural.applying(transform)
        return Info(size: CGSize(width: abs(turned.width), height: abs(turned.height)),
                    duration: Plan.finiteSeconds(try await asset.load(.duration).seconds))
    }

    private static let posterContext = CIContext(options: [.cacheIntermediates: false])
    private static let previewContext = CIContext(options: [.cacheIntermediates: false])

    /// Decodes the first visible frame directly as an upright `CGImage` without JPEG round-trip. Falls back to wider tolerance
    /// when a file's GOP has no sample within 1 s after `start`, and cancels the underlying generator on task cancellation.
    static func posterFrame(_ url: URL, start: CMTime? = nil, side: CGFloat = 1800) async throws -> CGImage {
        let asset = AVURLAsset(url: url)
        let target = if let start { start } else { await firstFrameTime(asset) }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        return try await withTaskCancellationHandler {
            if let first = try? await generator.image(at: target).image { return first }
            try Task.checkCancellation()
            generator.requestedTimeToleranceBefore = .positiveInfinity
            generator.requestedTimeToleranceAfter = .positiveInfinity
            return try await generator.image(at: target).image
        } onCancel: {
            generator.cancelAllCGImageGeneration()
        }
    }

    /// The first frame, as a still file the photo path can read for the thumbnails. A movie whose picture starts after
    /// 0:00 is black before that, so the still is taken where it starts, as the player and the export do.
    static func poster(_ url: URL, side: CGFloat = 1800) async throws -> Data {
        #if DEBUG
        defer { FilterBench.importMark("poster") }
        #endif
        let frame = try await posterFrame(url, side: side)
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let data = posterContext.jpegRepresentation(of: CIImage(cgImage: frame), colorSpace: srgb) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return data
    }

    /// The colour space a movie's frames are stored in, from its main video track's tags; nil when Core Video does not know them.
    static func storedSpace(_ asset: AVAsset) async -> CGColorSpace? {
        guard let track = try? await mainVideoTrack(asset), let description = try? await track.load(.formatDescriptions).first else { return nil }
        let color = SourceColor(description)
        return DLogConversion.space(primaries: color.primaries, transfer: color.transfer, matrix: color.matrix)
    }

    /// A still read the way a Log conversion reads the saved file's frames: the stored values as Rec.709. The image generator
    /// hands over the frame as its source declares it (no SDR tone mapping), and `space` is the source's.
    static func storedFrame(_ generator: AVAssetImageGenerator, at time: CMTime, space: CGColorSpace) async throws -> CIImage {
        generator.dynamicRangePolicy = .matchSource
        let frame = try await generator.image(at: time).image
        return DLogConversion.storedValues(of: CIImage(cgImage: frame), in: space)
    }

    /// The first frame as `storedFrame` reads it, the size of `poster`: what the thumbnails and graphs start a Log conversion
    /// from (2026-11-29), so they match the playing preview and the saved file. Nil when the movie's tags are already Rec.709
    /// SDR (where `storedValues` is an identity no-op) or cannot be read within the generator timeout.
    static func storedStill(_ url: URL, start: CMTime? = nil, side: CGFloat = 1800) async -> CIImage? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await mainVideoTrack(asset),
              let description = try? await track.load(.formatDescriptions).first else { return nil }
        let color = SourceColor(description)
        if color.primaries == AVVideoColorPrimaries_ITU_R_709_2,
           color.transfer == AVVideoTransferFunction_ITU_R_709_2,
           color.matrix == AVVideoYCbCrMatrix_ITU_R_709_2,
           !color.isHDR, !color.isDolbyVision {
            return nil
        }
        guard let space = DLogConversion.space(primaries: color.primaries, transfer: color.transfer, matrix: color.matrix) else { return nil }
        let target = if let start { start } else { await firstFrameTime(asset) }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: side, height: side)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        return await withTaskGroup(of: CIImage??.self) { group in
            group.addTask {
                try? await storedFrame(generator, at: target, space: space)
            }
            group.addTask {
                try? await Task.sleep(for: .milliseconds(1500))
                return .some(nil)
            }
            let first = await group.next() ?? nil
            generator.cancelAllCGImageGeneration()
            group.cancelAll()
            return first ?? nil
        }
    }

    // MARK: Preview

    /// The open movie's size and length, read once: every look and every strength builds a composition, and each read the
    /// file's tracks again. Known by the file and its modification date.
    static func previewInfo(_ url: URL) async throws -> Info {
        let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if let known = previewInfos.value(url, stamp) { return known }
        let measured = try await info(url)
        previewInfos.store(measured, url, stamp)
        return measured
    }

    private static let previewInfos = InfoCache()

    final class InfoCache: @unchecked Sendable {
        private let lock = NSLock()
        private var kept: (url: URL, stamp: Date?, info: Info)?
        func value(_ url: URL, _ stamp: Date?) -> Info? {
            lock.withLock { kept.flatMap { $0.url == url && $0.stamp == stamp ? $0.info : nil } }
        }
        func store(_ info: Info, _ url: URL, _ stamp: Date?) { lock.withLock { kept = (url, stamp, info) } }
    }

    /// Plays smaller than the file, so a 4K source keeps up on an old phone.
    /// `split`, when on, shows the picture before the look (after the colour correction, the Log conversion and the batch's
    /// colour match) to the left of the line and the graded picture to the right. It is only read here, per frame: an export
    /// never takes it. `match` is the batch's Match colors gain for this movie, applied before the look.
    static func previewComposition(_ url: URL, look: FilterLook, intensity: Double = 1, usesFaces: Bool = true,
                                   lookControls: VideoLookControls? = nil,
                                   realtimeFaces: Bool = false,
                                   conversion: DLogConversion? = nil,
                                   preCorrection: (@Sendable (CIImage) -> CIImage)? = nil,
                                   match: ToneMatch.Adjustment? = nil,
                                   split: SplitPosition? = nil,
                                   blur: VideoBlur? = nil,
                                   picture: VideoPicture? = nil, framing: PictureGeometry? = nil) async throws -> AVVideoComposition {
        let asset = AVURLAsset(url: url)
        let info = try await previewInfo(url)
        let scale = min(1, previewSide / max(info.size.width, info.size.height))
        let canvas = CGRect(x: 0, y: 0, width: (info.size.width * scale).rounded(), height: (info.size.height * scale).rounded())
        // A framed movie is drawn at its framed size (the box is a share of the picture, so the small canvas takes it alike).
        let framing = framing.flatMap { $0.isIdentity ? nil : $0 }
        let shown = framing.map { CGRect(origin: .zero, size: $0.outputSize(canvas.size, even: true)) } ?? canvas
        var sourceColor: SourceColor?
        if let track = try await mainVideoTrack(asset), let description = try await track.load(.formatDescriptions).first {
            sourceColor = SourceColor(description)
        }
        let isHDRSource = sourceColor.map { $0.isHDR || $0.isDolbyVision } ?? true
        let canAdapt = conversion == nil && look.adaptsScene(intensity: 1, isHDR: isHDRSource)
        let grade = try look.cube.map {
            try grader($0, intensity: intensity, usesFaces: usesFaces, adaptive: canAdapt,
                       controls: lookControls, realtimeFaces: realtimeFaces)
        }
        // A Log conversion starts from the frame's stored values read as Rec.709, as the saved file does (`FrameLoop`). The
        // preview keeps the source's tags so the frames arrive as stored, and reads them back that way (2026-11-29: an HLG
        // movie's preview had started from its light turned into Rec.709, much darker than the file).
        let storedSpace: CGColorSpace? = conversion == nil ? nil : sourceColor.flatMap {
            DLogConversion.space(primaries: $0.primaries, transfer: $0.transfer, matrix: $0.matrix)
        }
        let composition = try await AVMutableVideoComposition(applyingFiltersTo: asset) { request in
            let frame = storedSpace.map { DLogConversion.storedValues(of: request.sourceImage, in: $0) } ?? request.sourceImage
            let small = frame.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).cropped(to: canvas)
            let corrected = preCorrection?(small) ?? small
            let converted = conversion?.apply(to: corrected) ?? corrected
            let before = match?.apply(to: converted) ?? converted
            var result = before
            let blurred = blur?.isActive ?? false
            let adjust = picture?.adjust ?? PictureAdjust()
            if grade != nil || blurred || !adjust.tonesAreEmpty {
                // The enhancement (low light, noise, colour) is the movie's own: before the look, after the batch's match;
                // the adjustments' tones after it (2026-12-01).
                let lifted = blur?.enhanced(before) ?? before
                let toned = adjust.tone(lifted)
                var graded = grade?(toned, request.compositionTime.seconds) ?? toned
                if blurred, let blur { graded = blur.apply(to: graded, canvas: canvas) }
                result = split?.isOn == true
                    ? SplitCompare.composite(original: before, graded: graded, fraction: split?.fraction ?? 0.5, extent: canvas)
                    : graded
            }
            #if DEBUG
            FilterBench.countPreviewFrame()
            #endif
            let framed = framing.map { $0.apply(to: result.cropped(to: canvas), even: true) } ?? result.cropped(to: canvas)
            let finished = adjust.finish(framed, time: request.compositionTime.seconds)
            return AVCIImageFilteringResult(resultImage: finished.cropped(to: shown), ciContext: previewContext)
        }
        composition.renderSize = shown.size
        // An HDR source keeps its own tags; declaring Rec.709 over HLG or PQ frames would show the preview blown out or flat.
        // With a Log conversion every source keeps them, so its frames are not changed on the way in (see `storedSpace`).
        let tags = previewTags(isHDR: sourceColor?.isHDR ?? false, keepsSource: storedSpace != nil,
                               source: sourceColor.map { ($0.primaries, $0.transfer, $0.matrix) })
        composition.colorPrimaries = tags.primaries
        composition.colorTransferFunction = tags.transfer
        composition.colorYCbCrMatrix = previewMatrix(file: sourceColor?.fileTags, size: info.size, fallback: tags.matrix)
        return composition
    }

    /// The reader uses SD coefficients for untagged SD video. A 709 composition would
    /// otherwise decode the same chroma differently before applying the look.
    static func previewMatrix(file: ColorTags?, size: CGSize, fallback: String) -> String {
        guard let file, !file.isHDR else { return fallback }
        if let matrix = file.matrix { return matrix }
        guard file.primaries == nil, file.transfer == nil, min(size.width, size.height) > 0,
              min(size.width, size.height) <= 576, max(size.width, size.height) <= 1024 else { return fallback }
        return AVVideoYCbCrMatrix_ITU_R_601_4
    }

    /// The colour tags the preview composition declares: the source's for HDR and under a Log conversion (`keepsSource`),
    /// Rec.709 for everything else.
    static func previewTags(isHDR: Bool, keepsSource: Bool = false,
                            source: (primaries: String, transfer: String, matrix: String)?) -> (primaries: String, transfer: String, matrix: String) {
        if isHDR || keepsSource, let source { return source }
        return (AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrix_ITU_R_709_2)
    }

    // MARK: Export

    enum ExportError: LocalizedError {
        case audioNotCarried
        case photoOnlyLook(String)
        case tooLarge
        case lookFailed
        /// The reader or writer stopped without saying why: the movie could not be made, and nobody cancelled it.
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .audioNotCarried: "This movie's sound can't be kept."
            case .photoOnlyLook(let name): "\(name) is a look for photos only."
            case .tooLarge: "This video is too large to filter on this device."
            case .lookFailed: "The look could not be applied to this video."
            case .writeFailed: "This video could not be saved."
            }
        }
    }

    /// The reason a reader or writer gave, or `writeFailed` when it gave none. Never `CancellationError`: that is for the
    /// person (or the system) stopping the export, and a batch treats it as the end of the whole batch.
    static func failure(_ reason: Error?) -> Error { reason ?? ExportError.writeFailed }

    /// A finished export. `isOriginal` means nothing had to change, so `url` is the source file itself and is not the
    /// export's to delete. `warnings` name what was left out (an extra video track, a track the writer could not take).
    /// `facts` says what the file is now and what was carried.
    struct Exported: Sendable {
        let url: URL
        let isOriginal: Bool
        let warnings: [String]
        let facts: ExportFacts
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
                       match: ToneMatch.Adjustment? = nil,
                       blur: LayerBlur? = nil, enhance: MovieEnhance? = nil, trim: MovieTrim? = nil,
                       picture: PictureEdit? = nil,
                       decor: Decoration? = nil,
                       outputMetadata: (@Sendable ([AVMetadataItem]) -> [AVMetadataItem])? = nil, forceReencode: Bool = false, inFlight: Int = framesInFlight,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Exported {
        if let look, look.isPhotoOnly { throw ExportError.photoOnlyLook(look.name) }
        let started = Date()
        // A look at strength 0 changes nothing, as for a photo: it counts as no look (unless the encode is forced).
        let cube = intensity <= 0 && !forceReencode ? nil : look?.cube
        // A colour match that changes nothing (the movie already is the target) leaves the picture alone.
        let matches = match.map { !$0.isIdentity } ?? false
        let movieBlur = blur.flatMap { $0.isEmpty ? nil : $0.forVideo }
        let lift = enhance.flatMap { $0.isEmpty ? nil : $0.sanitized }
        // The framing and the adjustments (2026-12-01): the tones before the look, the rest on the framed frame (`FrameLoop`).
        let picture = picture.flatMap { $0.isEmpty ? nil : $0 }
        let tones = picture.flatMap { $0.adjust.tonesAreEmpty ? nil : $0.adjust }
        let videoDecor = decor?.forVideo
        if cube == nil, conversion == nil, preCorrection == nil, !matches, movieBlur == nil, lift == nil, trim == nil, picture == nil,
           videoDecor == nil, !settings.changesVideo, !forceReencode {
            guard FileManager.default.fileExists(atPath: source.path) else { throw CocoaError(.fileNoSuchFile) }
            let facts = await originalFacts(source, started: started)
            return Exported(url: source, isOriginal: true, warnings: [], facts: facts)
        }

        let asset = AVURLAsset(url: source)
        // A converted Log picture is Rec.709 SDR: it is written and tagged as that, not with the source's Log tags.
        var plan = try await Plan.make(asset: asset, settings: settings, convertsToRec709: conversion != nil, picture: picture)
        // Only the kept part is read and written (대표 2026-12-01); a trim that keeps everything was already left out.
        if let trim { plan.keep(trim) }
        if let videoDecor {
            let uprightOutput = ExportFacts.uprightSize(plan.outputSize, transform: plan.writtenTransform)
            plan.decor = VideoDecorCompositor(decoration: videoDecor, uprightSize: uprightOutput)
        }
        try ExportFiles.requireRoom(forBytes: plan.estimatedBytes)
        let failures = GradeFailures()
        let adaptive = conversion == nil && look?.adaptsScene(intensity: intensity, isHDR: plan.color.isHDR || plan.color.isDolbyVision) == true
        let lookGrade = try cube.map { try grader($0, intensity: intensity, usesFaces: usesFaces, adaptive: adaptive, failures: failures) }
        var grade: (@Sendable (CIImage, Double) -> CIImage)?
        let matte = PersonMatte(quality: .balanced)
        // The export's frames lie as the file stores them; they are drawn on as they are seen, as the preview's are.
        let turn = plan.transform
        if lookGrade != nil || conversion != nil || preCorrection != nil || matches || movieBlur != nil || lift != nil || tones != nil {
            // The order: colour reference, Log conversion, colour match, look. The match is one fixed gain for the whole movie.
            grade = { image, time in
                VideoBlur.upright(image, turned: turn) { frame in
                    let corrected = preCorrection?(frame) ?? frame
                    let converted = conversion?.apply(to: corrected) ?? corrected
                    let matched = match?.apply(to: converted) ?? converted
                    let lifted = lift?.apply(to: matched) ?? matched
                    let toned = tones?.tone(lifted) ?? lifted
                    let graded = lookGrade?(toned, time) ?? toned
                    guard let movieBlur else { return graded }
                    return VideoBlur.draw(movieBlur, on: graded, canvas: graded.extent, matte: matte)
                }
            }
        }
        let output = try ExportFiles.makeURL(look: look?.name ?? "Video", extension: "mov")
        let flag = CancelFlag()
        // A `var` cannot be handed to the detached task; this copy is final.
        let finalGrade = grade
        let finalPlan = plan

        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                do {
                    let metadata = await CaptureLook.outputItems(outputMetadata?(finalPlan.metadata) ?? finalPlan.metadata)
                    let warnings = try await transcode(finalPlan, output: output, grade: finalGrade, metadata: metadata, inFlight: inFlight,
                                                        flag: flag, failures: failures, progress: progress)
                    let all = finalPlan.warnings + warnings + [PersonMatte.warning(failedFrames: matte.failedFrames)].compactMap { $0 }
                    return Exported(url: output, isOriginal: false, warnings: all,
                                    facts: exportFacts(of: finalPlan, output: output, source: source, started: started, warnings: all))
                } catch {
                    ExportFiles.discard(output)
                    throw error
                }
            }.value
        } onCancel: {
            flag.cancel()
        }
    }

    /// What a re-encoded movie is, from the plan it was made with. Sound is carried or the export fails, so any audio
    /// track in the plan was copied.
    static func exportFacts(of plan: Plan, output: URL, source: URL, started: Date, warnings: [String]) -> ExportFacts {
        ExportFacts(kind: .video, format: plan.color.codec == .h264 ? "H.264" : "HEVC", bitDepth: plan.color.isTenBit ? 10 : 8,
                    isHDR: plan.color.isHDR, size: ExportFacts.uprightSize(plan.outputSize, transform: plan.writtenTransform), duration: plan.duration,
                    audioCopied: plan.others.contains { $0.mediaType == .audio }, isOriginal: false,
                    seconds: Date().timeIntervalSince(started), sourceBytes: ExportFacts.fileSize(source),
                    outputBytes: ExportFacts.fileSize(output), warnings: warnings)
    }

    /// The facts of a movie passed through untouched, read from the source itself; what cannot be read stays at its
    /// plain default.
    private static func originalFacts(_ source: URL, started: Date) async -> ExportFacts {
        let asset = AVURLAsset(url: source)
        var facts = ExportFacts(kind: .video, format: "Video", isOriginal: true, sourceBytes: ExportFacts.fileSize(source),
                                outputBytes: ExportFacts.fileSize(source))
        if let info = try? await info(source) {
            facts.size = info.size
            facts.duration = info.duration
        }
        if let track = try? await mainVideoTrack(asset),
           let description = (try? await track.load(.formatDescriptions))?.first {
            let color = SourceColor(description)
            let code = SourceFacts(description).subType
            facts.format = ExportFacts.videoCodecName(CodecChoice.name(code))
            facts.bitDepth = color.isTenBit ? 10 : 8
            facts.isHDR = color.isHDR
        }
        facts.audioCopied = ((try? await asset.loadTracks(withMediaType: .audio)) ?? []).isEmpty == false
        facts.seconds = Date().timeIntervalSince(started)
        return facts
    }

    /// About how many bytes a movie exported with `settings` takes; nil when the file cannot be read.
    static func estimatedBytes(_ source: URL, settings: ExportSettings) async -> Int64? {
        try? await Plan.make(asset: AVURLAsset(url: source), settings: settings).estimatedBytes
    }

    /// The same work on every frame: faces looked up every 0.2 s of movie time unless turned off (or skipped entirely for looks
    /// without skin protection or face glow), then the whole look. Live `AVPlayer` preview (`realtimeFaces`) uses asynchronous
    /// background face updates on a downscaled copy so Vision never stalls the video composition render queue.
    private static func grader(_ cube: CubeLUT, intensity: Double, usesFaces: Bool, adaptive: Bool,
                               controls: VideoLookControls? = nil, realtimeFaces: Bool = false,
                               failures: GradeFailures? = nil) throws -> @Sendable (CIImage, Double) -> CIImage {
        let renderer = CameraLUTRenderer()
        let prepared = try renderer.prepare(cube)
        let id = cube.descriptor.identifier
        let baseUsesFaces = CameraLUTFaceGuard.strength(forIdentifier: id) != nil
            || CameraLUTFaceGuard.softGlow(forIdentifier: id) != nil
        let tracker = CameraFaceRegionTracker(interval: realtimeFaces ? 0.25 : 0.2)
        return { image, time in
            let state = controls?.values ?? (intensity: intensity, usesFaces: usesFaces)
            guard state.intensity > 0 else { return image }
            let needsFaces = state.usesFaces && (baseUsesFaces || (UserFinishes.finish(for: id)?.faceGlow ?? 0) > 0)
            let faces: [CGRect]
            if needsFaces {
                if realtimeFaces {
                    let long = max(image.extent.width, image.extent.height)
                    let k = long > 320 ? 320 / long : 1
                    let sample = k < 1 ? image.transformed(by: CGAffineTransform(scaleX: k, y: k)) : image
                    faces = tracker.latestFaces(updatingWith: sample)
                } else {
                    faces = tracker.faces(in: image, at: time)
                }
            } else {
                faces = []
            }
            do {
                // A frame is never divided on its own: the edge between a two-table look's parts would move.
                let graded = try renderer.filteredImage(image, lut: cube, intensity: state.intensity, preparedCube: prepared,
                                                        canvas: image.extent, faces: faces, division: .off, adaptiveLook: adaptive)
                // A custom look's own finish, as the engine draws a bundled look's (no style that is for photos only).
                return UserFinish.apply(to: graded, id: id, canvas: image.extent, intensity: state.intensity,
                                        faces: faces, stills: false)
            } catch {
                failures?.record()
                return image
            }
        }
    }
}
