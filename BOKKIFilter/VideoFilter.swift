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

/// Looks on movies. A saved movie always matches its source: size, frame timing, codec, bit rate, bit depth,
/// colour tags and audio, on the hardware encoder. There are no export settings. The preview alone is reduced.
enum VideoFilter {
    /// Frames rendering at once. A13 reaches the encoder's own speed at this many and no further.
    static let framesInFlight = 3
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
                                   conversion: DLogConversion? = nil) async throws -> AVVideoComposition {
        let asset = AVURLAsset(url: url)
        let info = try await info(url)
        let scale = min(1, previewSide / max(info.size.width, info.size.height))
        let canvas = CGRect(x: 0, y: 0, width: (info.size.width * scale).rounded(), height: (info.size.height * scale).rounded())
        let grade = try look.cube.map { try grader($0, intensity: intensity, usesFaces: usesFaces) }
        let composition = try await AVMutableVideoComposition(applyingFiltersTo: asset) { request in
            let small = request.sourceImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale)).cropped(to: canvas)
            let converted = conversion?.apply(to: small) ?? small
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

    /// What the source's colour is, read from its file, and how to carry it through.
    private struct SourceColor: Sendable {
        let isHDR: Bool
        let primaries: String
        let transfer: String
        let matrix: String
        let codec: AVVideoCodecType
        let isTenBit: Bool
        let isFullRange: Bool

        init(_ description: CMFormatDescription?) {
            func value(_ key: CFString) -> String? {
                description.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: key) as? String }
            }
            let source = value(kCMFormatDescriptionExtension_TransferFunction)
            let hlg = source == (kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
            let pq = source == (kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String)
            isHDR = hlg || pq
            transfer = hlg ? AVVideoTransferFunction_ITU_R_2100_HLG : pq ? AVVideoTransferFunction_SMPTE_ST_2084_PQ
                : AVVideoTransferFunction_ITU_R_709_2
            let wanted = value(kCMFormatDescriptionExtension_ColorPrimaries)
            primaries = wanted == (kCMFormatDescriptionColorPrimaries_ITU_R_2020 as String) || isHDR ? AVVideoColorPrimaries_ITU_R_2020
                : wanted == (kCMFormatDescriptionColorPrimaries_P3_D65 as String) ? AVVideoColorPrimaries_P3_D65
                : AVVideoColorPrimaries_ITU_R_709_2
            let table = value(kCMFormatDescriptionExtension_YCbCrMatrix)
            matrix = table == (kCMFormatDescriptionYCbCrMatrix_ITU_R_2020 as String) || isHDR ? AVVideoYCbCrMatrix_ITU_R_2020
                : table == (kCMFormatDescriptionYCbCrMatrix_ITU_R_601_4 as String) ? AVVideoYCbCrMatrix_ITU_R_601_4
                : AVVideoYCbCrMatrix_ITU_R_709_2
            let type = description.map { CMFormatDescriptionGetMediaSubType($0) }
            codec = type == kCMVideoCodecType_H264 ? .h264 : .hevc
            // HEVC names its depth in its header; D-Log is 10-bit without being tagged HDR. The H.264 encoder is 8-bit only.
            let atoms = description.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms) as? [String: Any] }
            let header = atoms?["hvcC"] as? Data
            let depth = header.flatMap { $0.count > 17 ? Int($0[$0.startIndex + 17] & 7) + 8 : nil } ?? (isHDR ? 10 : 8)
            isTenBit = codec == .hevc && depth > 8
            isFullRange = description.flatMap { CMFormatDescriptionGetExtension($0, extensionKey: kCMFormatDescriptionExtension_FullRangeVideo) as? Bool } ?? false
        }

        var pixelFormat: OSType {
            if isTenBit { return isFullRange ? kCVPixelFormatType_420YpCbCr10BiPlanarFullRange : kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange }
            return isFullRange ? kCVPixelFormatType_420YpCbCr8BiPlanarFullRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        }

        var space: CGColorSpace? {
            if transfer == AVVideoTransferFunction_ITU_R_2100_HLG { return CGColorSpace(name: CGColorSpace.itur_2100_HLG) }
            if transfer == AVVideoTransferFunction_SMPTE_ST_2084_PQ { return CGColorSpace(name: CGColorSpace.itur_2100_PQ) }
            // The space a composition hands its frames in, so a saved file comes out the same as the preview.
            return primaries == AVVideoColorPrimaries_P3_D65 ? CGColorSpace(name: CGColorSpace.displayP3) : DLogConversion.videoRec709
        }
    }

    /// One sound track and what its player needs to treat it as the source did.
    private struct AudioSource: @unchecked Sendable {
        let track: AVAssetTrack
        let hint: CMFormatDescription?
        let language: String?
        let languageTag: String?
        let metadata: [AVMetadataItem]
        let isEnabled: Bool
    }

    enum ExportError: LocalizedError {
        case audioNotCarried

        var errorDescription: String? { "This movie's sound can't be kept." }
    }

    private final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelled = false
        var isCancelled: Bool { lock.withLock { cancelled } }
        func cancel() { lock.withLock { cancelled = true } }
    }

    /// The finished file; cancelling the calling task stops it and leaves nothing behind.
    /// A nil look re-encodes without a look, to measure the encoder alone.
    static func export(_ source: URL, look: FilterLook?, intensity: Double = 1, usesFaces: Bool = true, conversion: DLogConversion? = nil,
                       inFlight: Int = framesInFlight,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CocoaError(.fileReadCorruptFile) }
        let (size, transform, rate, frameRate) = try await track.load(.naturalSize, .preferredTransform, .estimatedDataRate, .nominalFrameRate)
        let color = SourceColor(try await track.load(.formatDescriptions).first)
        let firstFrame = try await track.load(.segments).first { !$0.isEmpty }?.timeMapping.target.start ?? .zero
        let duration = try await asset.load(.duration).seconds
        var audio: [AudioSource] = []
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let (formats, language, languageTag, trackMetadata, isEnabled) = try await track.load(
                .formatDescriptions, .languageCode, .extendedLanguageTag, .metadata, .isEnabled)
            audio.append(AudioSource(track: track, hint: formats.first, language: language, languageTag: languageTag,
                                     metadata: trackMetadata, isEnabled: isEnabled))
        }
        let trackGroups = try await asset.load(.trackGroups).map { $0.trackIDs.map(\.int32Value) }
        let metadata = try await asset.load(.metadata)
        let lookGrade = try look?.cube.map { try grader($0, intensity: intensity, usesFaces: usesFaces) }
        let grade: (@Sendable (CIImage, Double) -> CIImage)? = conversion.map { conversion in
            { image, time in
                let converted = conversion.apply(to: image)
                return lookGrade?(converted, time) ?? converted
            }
        } ?? lookGrade
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("BOKKI-\(look?.name ?? "Video").mov")
        try? FileManager.default.removeItem(at: output)
        let flag = CancelFlag()
        let sound = audio

        return try await withTaskCancellationHandler {
            try await Task.detached(priority: .userInitiated) {
                do {
                    try transcode(asset: asset, track: track, firstFrame: firstFrame, audio: sound, trackGroups: trackGroups, metadata: metadata, size: size,
                                  transform: transform, bitRate: Int(rate), frameRate: frameRate, color: color, duration: duration,
                                  output: output, grade: grade, inFlight: inFlight, flag: flag, progress: progress)
                } catch {
                    try? FileManager.default.removeItem(at: output)
                    throw error
                }
                return output
            }.value
        } onCancel: {
            flag.cancel()
        }
    }

    /// The same work on every frame: faces looked up every 0.2 s of movie time unless turned off, then the whole look.
    private static func grader(_ cube: CubeLUT, intensity: Double, usesFaces: Bool) throws -> @Sendable (CIImage, Double) -> CIImage {
        let renderer = CameraLUTRenderer()
        let prepared = try renderer.prepare(cube)
        let tracker = usesFaces ? CameraFaceRegionTracker(interval: 0.2) : nil
        return { image, time in
            let faces = tracker?.faces(in: image, at: time) ?? []
            return (try? renderer.filteredImage(image, lut: cube, intensity: intensity, preparedCube: prepared,
                                                canvas: image.extent, faces: faces)) ?? image
        }
    }

    private static func transcode(asset: AVAsset, track: AVAssetTrack, firstFrame: CMTime, audio: [AudioSource], trackGroups: [[CMPersistentTrackID]],
                                  metadata: [AVMetadataItem], size: CGSize, transform: CGAffineTransform, bitRate: Int, frameRate: Float,
                                  color: SourceColor, duration: Double, output: URL, grade: ((CIImage, Double) -> CIImage)?,
                                  inFlight: Int, flag: CancelFlag, progress: @escaping @Sendable (Double) -> Void) throws {
        let reader = try AVAssetReader(asset: asset)
        let videoOut = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: color.pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        videoOut.alwaysCopiesSampleData = false
        reader.add(videoOut)

        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        writer.metadata = metadata
        var compression: [String: Any] = [AVVideoAverageBitRateKey: bitRate, AVVideoExpectedSourceFrameRateKey: frameRate]
        if color.isTenBit { compression[AVVideoProfileLevelKey] = kVTProfileLevel_HEVC_Main10_AutoLevel as String }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: color.codec,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: color.primaries,
                AVVideoTransferFunctionKey: color.transfer,
                AVVideoYCbCrMatrixKey: color.matrix,
            ],
        ])
        videoIn.expectsMediaDataInRealTime = false
        videoIn.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: color.pixelFormat,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(videoIn)

        // Every sound track goes through as it is: no settings means no decoding.
        var feeds: [(out: AVAssetReaderTrackOutput, input: AVAssetWriterInput)] = []
        var inputsByTrack: [CMPersistentTrackID: AVAssetWriterInput] = [:]
        for source in audio {
            let out = AVAssetReaderTrackOutput(track: source.track, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: source.hint)
            input.expectsMediaDataInRealTime = false
            input.languageCode = source.language
            input.extendedLanguageTag = source.languageTag
            input.metadata = source.metadata
            input.marksOutputTrackAsEnabled = source.isEnabled
            guard reader.canAdd(out), writer.canAdd(input) else { throw ExportError.audioNotCarried }
            reader.add(out)
            writer.add(input)
            feeds.append((out, input))
            inputsByTrack[source.track.trackID] = input
        }
        // Tracks that are alternatives to each other stay alternatives, or players would mix them.
        for ids in trackGroups {
            let inputs = ids.compactMap { inputsByTrack[$0] }
            guard inputs.count > 1 else { continue }
            let group = AVAssetWriterInputGroup(inputs: inputs, defaultInput: inputs.first { $0.marksOutputTrackAsEnabled })
            if writer.canAdd(group) { writer.add(group) }
        }

        guard reader.startReading(), writer.startWriting() else { throw reader.error ?? writer.error ?? CancellationError() }
        writer.startSession(atSourceTime: .zero)

        // Audio feeds itself, so the writer never waits on it while frames are rendering.
        let audioFinished = DispatchSemaphore(value: 0)
        var audioQueues: [DispatchQueue] = []
        for feed in feeds {
            let queue = DispatchQueue(label: "bokki.filter.audio.\(audioQueues.count)")
            audioQueues.append(queue)
            nonisolated(unsafe) let out = feed.out, input = feed.input
            nonisolated(unsafe) var finished = false
            input.requestMediaDataWhenReady(on: queue) {
                while !finished, input.isReadyForMoreMediaData {
                    if flag.isCancelled {
                        finished = true
                    } else if let sample = out.copyNextSampleBuffer(), input.append(sample) {
                        #if DEBUG
                        FilterBench.audioSamples += 1
                        #endif
                        continue
                    } else {
                        input.markAsFinished()
                        finished = true
                    }
                    audioFinished.signal()
                }
            }
        }

        let context = CIContext(options: [.cacheIntermediates: false])
        var pending: [(task: CIRenderTask?, buffer: CVPixelBuffer, time: CMTime)] = []
        var frames = 0

        func finishOldest() throws {
            let oldest = pending.removeFirst()
            #if DEBUG
            FilterBench.exportStage = "render wait, frame \(frames)"
            #endif
            _ = try oldest.task?.waitUntilCompleted()
            #if DEBUG
            FilterBench.exportStage = "encoder wait, frame \(frames), writer \(writer.status.rawValue), reader \(reader.status.rawValue)"
            #endif
            while !videoIn.isReadyForMoreMediaData {
                if flag.isCancelled { throw CancellationError() }
                if writer.status == .failed { throw writer.error ?? CancellationError() }
                Thread.sleep(forTimeInterval: 0.001)
            }
            guard adaptor.append(oldest.buffer, withPresentationTime: oldest.time) else { throw writer.error ?? CancellationError() }
            frames += 1
            if frames % 15 == 0, duration > 0 { progress(min(1, oldest.time.seconds / duration)) }
        }

        do {
            while let sample = videoOut.copyNextSampleBuffer() {
                try autoreleasepool {
                    #if DEBUG
                    FilterBench.exportStage = "decode done, frame \(frames)"
                    #endif
                    if flag.isCancelled { throw CancellationError() }
                    guard let buffer = CMSampleBufferGetImageBuffer(sample) else { return }
                    let time = CMSampleBufferGetPresentationTimeStamp(sample)
                    // A movie whose video starts after 0:00 reads as a blank frame at 0:00 first. The gap stays; the blank doesn't.
                    if time < firstFrame { return }
                    if grade == nil {
                        pending.append((nil, buffer, time))
                    } else {
                        guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? CancellationError() }
                        var made: CVPixelBuffer?
                        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                        guard let target = made else { throw CancellationError() }
                        let destination = CIRenderDestination(pixelBuffer: target)
                        destination.colorSpace = color.space
                        // Read in the space it is written in: left to itself, Core Image reads a 709 frame's tone differently
                        // from how the destination writes it, and shadows come out lifted.
                        let frame = color.isHDR || color.space == nil ? CIImage(cvPixelBuffer: buffer)
                            : CIImage(cvPixelBuffer: buffer, options: [.colorSpace: color.space as Any])
                        let image = grade?(frame, time.seconds) ?? frame
                        pending.append((try context.startTask(toRender: image, to: destination), target, time))
                    }
                    if pending.count >= inFlight { try finishOldest() }
                }
            }
            while !pending.isEmpty { try finishOldest() }
            videoIn.markAsFinished()
            var audioLeft = feeds.count
            while audioLeft > 0 {
                if audioFinished.wait(timeout: .now() + 0.05) == .success { audioLeft -= 1; continue }
                if flag.isCancelled { throw CancellationError() }
                if writer.status == .failed { throw writer.error ?? CancellationError() }
            }
            guard !flag.isCancelled, reader.status == .completed else { throw reader.error ?? CancellationError() }
        } catch {
            // No append may be running when the writer is cancelled; the audio queues stop at the flag.
            flag.cancel()
            audioQueues.forEach { $0.sync {} }
            reader.cancelReading()
            writer.cancelWriting()
            throw error
        }
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        done.wait()
        guard writer.status == .completed else { throw writer.error ?? CancellationError() }
        if flag.isCancelled { throw CancellationError() }
        progress(1)
    }
}
