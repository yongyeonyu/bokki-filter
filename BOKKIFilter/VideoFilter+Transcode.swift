@preconcurrency import AVFoundation
import BokkiEncoderCore
import CoreImage
import CoreImage.CIFilterBuiltins
import VideoToolbox

extension VideoFilter {
    // MARK: Resize

    /// The resize of every frame, done by Core Image in the same render as the grade, in the frame's own colour space,
    /// so HDR and 10-bit frames are not tone mapped on the way.
    struct Resize: Sendable {
        let sourceSize: CGSize
        let outputSize: CGSize
        let transform: CGAffineTransform
        let letterboxes: Bool

        var isIdentity: Bool { sourceSize == outputSize }
        var outputRect: CGRect { CGRect(origin: .zero, size: outputSize) }

        init(settings: ExportSettings, sourceSize: CGSize, outputSize: CGSize) {
            self.sourceSize = sourceSize
            self.outputSize = outputSize
            transform = settings.scaleTransform(from: sourceSize, to: outputSize)
            letterboxes = settings.letterboxes(from: sourceSize, to: outputSize)
        }

        /// The picture at its new size, before the grade. With bars it is only the picture; `finish` adds the bars.
        func scaled(_ image: CIImage) -> CIImage {
            guard !isIdentity else { return image }
            let filter = CIFilter.lanczosScaleTransform()
            filter.inputImage = image
            filter.scale = Float(transform.d)
            filter.aspectRatio = Float(transform.a / transform.d)
            let resampled = (filter.outputImage ?? image.transformed(by: CGAffineTransform(scaleX: transform.a, y: transform.d)))
                .transformed(by: CGAffineTransform(translationX: transform.tx, y: transform.ty))
            let content = CGRect(x: transform.tx, y: transform.ty, width: sourceSize.width * transform.a, height: sourceSize.height * transform.d)
            return resampled.cropped(to: letterboxes ? content : outputRect)
        }

        /// The graded picture on the frame: bars behind it where it does not fill it.
        func finish(_ image: CIImage) -> CIImage {
            guard !isIdentity else { return image }
            let frame = letterboxes ? image.composited(over: CIImage(color: .black)) : image
            return frame.cropped(to: outputRect)
        }
    }

    // MARK: Writer settings

    /// Encoder settings from the richest to the plainest. The first one the writer accepts is used, so a device or
    /// simulator that refuses a key still saves the movie.
    static func videoSettingsLadder(_ plan: Plan) -> [[String: Any]] {
        func settings(hints: Bool, hdr: Bool, profile: Bool) -> [String: Any] {
            var compression: [String: Any] = [AVVideoAverageBitRateKey: plan.bitRate]
            if plan.frameRate > 0 { compression[AVVideoExpectedSourceFrameRateKey] = plan.frameRate }
            if profile {
                compression[AVVideoAllowFrameReorderingKey] = false
                compression[AVVideoProfileLevelKey] = EncoderProfile.profileLevel(codec: plan.color.profileCodec, tenBit: plan.color.isTenBit)
            }
            if hints { EncoderPerformanceHints.apply(to: &compression, sourceFrameCount: plan.frameCount) }
            if hdr {
                if let data = plan.color.masteringDisplay { compression[kVTCompressionPropertyKey_MasteringDisplayColorVolume as String] = data }
                if let data = plan.color.contentLight { compression[kVTCompressionPropertyKey_ContentLightLevelInfo as String] = data }
            }
            return [
                AVVideoCodecKey: plan.color.codec,
                AVVideoWidthKey: Int(plan.outputSize.width),
                AVVideoHeightKey: Int(plan.outputSize.height),
                AVVideoCompressionPropertiesKey: compression,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: plan.color.primaries,
                    AVVideoTransferFunctionKey: plan.color.transfer,
                    AVVideoYCbCrMatrixKey: plan.color.matrix,
                ],
            ]
        }
        return [settings(hints: true, hdr: true, profile: true), settings(hints: false, hdr: true, profile: true),
                settings(hints: false, hdr: false, profile: true), settings(hints: false, hdr: false, profile: false)]
    }

    // MARK: Pipes

    /// The pipes of one export: the first error, and a count of those still running.
    final class Pipes: @unchecked Sendable {
        let group = DispatchGroup()
        private let lock = NSLock()
        private var failure: Error?
        var error: Error? { lock.withLock { failure } }
        func fail(_ error: Error) { lock.withLock { if failure == nil { failure = error } } }
    }

    /// One track that goes through untouched, fed whenever its input has room: no decoding, no waiting on the picture.
    private static func feed(_ out: AVAssetReaderTrackOutput, into input: AVAssetWriterInput, writer: AVAssetWriter,
                             label: String, pipes: Pipes, flag: CancelFlag) {
        pipes.group.enter()
        let queue = DispatchQueue(label: "bokki.filter.feed.\(label)")
        nonisolated(unsafe) var finished = false
        input.requestMediaDataWhenReady(on: queue) {
            while !finished, input.isReadyForMoreMediaData {
                if !flag.isCancelled, let sample = out.copyNextSampleBuffer() {
                    if input.append(sample) {
                        #if DEBUG
                        if input.mediaType == .audio { FilterBench.audioSamples += 1 }
                        #endif
                        continue
                    }
                    pipes.fail(writer.error ?? CancellationError())
                    flag.cancel()
                }
                finished = true
                input.markAsFinished()
                pipes.group.leave()
            }
        }
    }

    /// The picture: frames read, resized and graded up to `inFlight` at once, and appended in the order they were read.
    /// It runs when the writer's input has room (`requestMediaDataWhenReady`), so nothing blocks waiting for the encoder.
    private final class FrameLoop: @unchecked Sendable {
        typealias Pending = (task: CIRenderTask?, buffer: CVPixelBuffer, time: CMTime)
        let plan: Plan, out: AVAssetReaderTrackOutput, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
        let writer: AVAssetWriter
        let resize: Resize, grade: (@Sendable (CIImage, Double) -> CIImage)?, inFlight: Int
        let flag: CancelFlag, pipes: Pipes, progress: @Sendable (Double) -> Void
        let context = CIContext(options: [.cacheIntermediates: false])
        var pending: [Pending] = []
        var frames = 0
        var readerDone = false
        var finished = false

        init(plan: Plan, out: AVAssetReaderTrackOutput, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor,
             writer: AVAssetWriter, grade: (@Sendable (CIImage, Double) -> CIImage)?, inFlight: Int,
             flag: CancelFlag, pipes: Pipes, progress: @escaping @Sendable (Double) -> Void) {
            self.plan = plan; self.out = out; self.input = input; self.adaptor = adaptor; self.writer = writer
            self.grade = grade; self.inFlight = inFlight; self.flag = flag; self.pipes = pipes; self.progress = progress
            resize = Resize(settings: plan.settings, sourceSize: plan.size, outputSize: plan.outputSize)
        }

        func start(on queue: DispatchQueue) {
            pipes.group.enter()
            input.requestMediaDataWhenReady(on: queue) { [self] in run() }
        }

        private func finish(_ error: Error? = nil) {
            guard !finished else { return }
            finished = true
            if let error { pipes.fail(error); flag.cancel() }
            input.markAsFinished()
            pipes.group.leave()
        }

        private func run() {
            guard !finished else { return }
            do {
                while !finished, input.isReadyForMoreMediaData {
                    if flag.isCancelled { return finish() }
                    var done = false
                    try autoreleasepool {
                        #if DEBUG
                        FilterBench.exportStage = "decode, frame \(frames)"
                        #endif
                        try topUp()
                        guard let next = pending.first else { done = true; return }
                        #if DEBUG
                        FilterBench.exportStage = "render wait, frame \(frames)"
                        #endif
                        _ = try next.task?.waitUntilCompleted()
                        // The encoder can have filled up while the frame rendered: it stays first in line.
                        guard input.isReadyForMoreMediaData else { return }
                        pending.removeFirst()
                        guard adaptor.append(next.buffer, withPresentationTime: next.time) else { throw writer.error ?? CancellationError() }
                        frames += 1
                        if frames % 15 == 0, plan.duration > 0 { progress(min(1, next.time.seconds / plan.duration)) }
                        try topUp()
                    }
                    if done { return finish() }
                }
            } catch {
                finish(error)
            }
        }

        /// Reads and starts frames until `inFlight` are under way.
        private func topUp() throws {
            while !readerDone, pending.count < inFlight {
                if flag.isCancelled { throw CancellationError() }
                guard let sample = out.copyNextSampleBuffer() else { readerDone = true; break }
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                let time = CMSampleBufferGetPresentationTimeStamp(sample)
                // A movie whose video starts after 0:00 reads as a blank frame at 0:00 first. The gap stays; the blank doesn't.
                if time < plan.firstFrame { continue }
                if grade == nil, resize.isIdentity {
                    pending.append((nil, buffer, time))
                    continue
                }
                guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? CancellationError() }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let target = made else { throw CancellationError() }
                let destination = CIRenderDestination(pixelBuffer: target)
                let space = plan.color.space
                destination.colorSpace = space
                // Read in the space it is written in: left to itself, Core Image reads a 709 frame's tone differently
                // from how the destination writes it, and shadows come out lifted.
                let frame = plan.color.isHDR || space == nil ? CIImage(cvPixelBuffer: buffer)
                    : CIImage(cvPixelBuffer: buffer, options: [.colorSpace: space as Any])
                let sized = resize.scaled(frame)
                let image = resize.finish(grade?(sized, time.seconds) ?? sized)
                pending.append((try context.startTask(toRender: image, to: destination), target, time))
            }
        }
    }

    // MARK: Transcode

    /// Reads the source, grades and resizes the picture, writes it with everything else carried over as it was.
    /// Returns what could not be carried.
    static func transcode(_ plan: Plan, output: URL, grade: (@Sendable (CIImage, Double) -> CIImage)?,
                          metadata: [AVMetadataItem]? = nil, inFlight: Int, flag: CancelFlag, progress: @escaping @Sendable (Double) -> Void) async throws -> [String] {
        let color = plan.color
        let reader = try AVAssetReader(asset: plan.asset)
        let videoOut = AVAssetReaderTrackOutput(track: plan.video.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: color.pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        videoOut.alwaysCopiesSampleData = false
        reader.add(videoOut)

        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        writer.metadata = metadata ?? plan.metadata
        // The source's own time scales keep frame times such as 1001/30000 s exact (the writer's default is 600).
        if plan.movieTimeScale > 0 { writer.movieTimeScale = plan.movieTimeScale }
        var warnings: [String] = []

        let settings = videoSettingsLadder(plan)
        let accepted = settings.first { writer.canApply(outputSettings: $0, forMediaType: .video) } ?? settings[settings.count - 1]
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: accepted)
        videoIn.expectsMediaDataInRealTime = false
        videoIn.transform = plan.transform
        if plan.mediaTimeScale > 0 { videoIn.mediaTimeScale = plan.mediaTimeScale }
        videoIn.languageCode = plan.video.language
        videoIn.extendedLanguageTag = plan.video.languageTag
        if !plan.video.metadata.isEmpty { videoIn.metadata = plan.video.metadata }
        videoIn.marksOutputTrackAsEnabled = plan.video.isEnabled
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoIn, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: color.pixelFormat,
            kCVPixelBufferWidthKey as String: Int(plan.outputSize.width),
            kCVPixelBufferHeightKey as String: Int(plan.outputSize.height),
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        writer.add(videoIn)

        // Every other track goes through as it is: no settings means no decoding.
        var feeds: [(out: AVAssetReaderTrackOutput, input: AVAssetWriterInput)] = []
        var inputsByTrack: [CMPersistentTrackID: AVAssetWriterInput] = [plan.video.id: videoIn]
        for source in plan.others {
            let isAudio = source.mediaType == .audio
            let name = "\(source.mediaType.rawValue) track \(source.id)"
            let out = AVAssetReaderTrackOutput(track: source.track, outputSettings: nil)
            out.alwaysCopiesSampleData = false
            let input = AVAssetWriterInput(mediaType: source.mediaType, outputSettings: nil, sourceFormatHint: source.hint)
            input.expectsMediaDataInRealTime = false
            input.languageCode = source.language
            input.extendedLanguageTag = source.languageTag
            if !source.metadata.isEmpty { input.metadata = source.metadata }
            input.marksOutputTrackAsEnabled = source.isEnabled
            guard reader.canAdd(out), writer.canAdd(input), isAudio || source.hint != nil else {
                // Sound is promised; a timecode or data track that cannot be added is left out.
                if isAudio { throw ExportError.audioNotCarried }
                warnings.append("The \(name) could not be kept.")
                continue
            }
            reader.add(out)
            writer.add(input)
            feeds.append((out, input))
            inputsByTrack[source.id] = input
        }
        // Tracks that are alternatives to each other stay alternatives, or players would mix them.
        for ids in plan.trackGroups {
            let inputs = ids.compactMap { inputsByTrack[$0] }.filter { $0.mediaType == .audio }
            guard inputs.count > 1 else { continue }
            let group = AVAssetWriterInputGroup(inputs: inputs, defaultInput: inputs.first { $0.marksOutputTrackAsEnabled })
            if writer.canAdd(group) { writer.add(group) }
        }
        // A video that points at its timecode, a data track at the picture it describes: the same links as the source.
        for source in [plan.video] + plan.others {
            guard let input = inputsByTrack[source.id] else { continue }
            for association in source.associations {
                for target in association.ids.compactMap({ inputsByTrack[$0] }) where input.canAddTrackAssociation(withTrackOf: target, type: association.type) {
                    input.addTrackAssociation(withTrackOf: target, type: association.type)
                }
            }
        }

        guard reader.startReading() else { throw reader.error ?? CancellationError() }
        guard writer.startWriting() else {
            reader.cancelReading()
            throw writer.error ?? CancellationError()
        }
        writer.startSession(atSourceTime: .zero)

        // The other tracks feed themselves, so the writer never waits on them while frames are rendering.
        let pipes = Pipes()
        for (index, feed) in feeds.enumerated() {
            Self.feed(feed.out, into: feed.input, writer: writer, label: "\(index)", pipes: pipes, flag: flag)
        }
        let loop = FrameLoop(plan: plan, out: videoOut, input: videoIn, adaptor: adaptor, writer: writer, grade: grade,
                             inFlight: max(1, inFlight), flag: flag, pipes: pipes, progress: progress)
        loop.start(on: DispatchQueue(label: "bokki.filter.frames"))
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            pipes.group.notify(queue: .global()) { done.resume() }
        }

        // Every pipe has stopped appending, so the writer can be told to stop.
        if flag.isCancelled || pipes.error != nil || reader.status != .completed {
            let failure = pipes.error ?? (reader.status == .failed ? reader.error : nil)
            reader.cancelReading()
            writer.cancelWriting()
            throw failure ?? CancellationError()
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CancellationError() }
        if flag.isCancelled { throw CancellationError() }
        progress(1)
        return warnings
    }
}
