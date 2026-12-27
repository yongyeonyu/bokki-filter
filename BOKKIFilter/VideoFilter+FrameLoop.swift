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

    /// The picture: frames read, resized and graded up to `inFlight` at once, and appended in the order they were read.
    /// It runs when the writer's input has room (`requestMediaDataWhenReady`), so nothing blocks waiting for the encoder.
    final class FrameLoop: @unchecked Sendable {
        typealias Pending = (task: CIRenderTask?, buffer: CVPixelBuffer, time: CMTime)
        let plan: Plan, out: AVAssetReaderTrackOutput, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
        let writer: AVAssetWriter
        let resize: Resize, grade: (@Sendable (CIImage, Double) -> CIImage)?, inFlight: Int
        let flag: CancelFlag, pipes: Pipes, progress: @Sendable (Double) -> Void, failures: GradeFailures?
        let context = CIContext(options: [.cacheIntermediates: false])
        private lazy var decor = plan.decor
        var pending: [Pending] = []
        var frames = 0
        /// The time of the last frame appended; invalid before the first.
        var lastTime = CMTime.invalid
        var readerDone = false
        var finished = false

        init(plan: Plan, out: AVAssetReaderTrackOutput, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor,
             writer: AVAssetWriter, grade: (@Sendable (CIImage, Double) -> CIImage)?, inFlight: Int,
             flag: CancelFlag, pipes: Pipes, failures: GradeFailures? = nil, progress: @escaping @Sendable (Double) -> Void) {
            self.plan = plan; self.out = out; self.input = input; self.adaptor = adaptor; self.writer = writer
            self.grade = grade; self.inFlight = inFlight; self.flag = flag; self.pipes = pipes; self.progress = progress; self.failures = failures
            resize = Resize(settings: plan.settings, sourceSize: plan.drawnSize, outputSize: plan.outputSize)
        }

        func start(on queue: DispatchQueue) {
            pipes.group.enter()
            // Ended from outside on the same queue, so it never runs alongside `run`.
            pipes.onStop { [self] in queue.async { self.finish() } }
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
                        guard adaptor.append(next.buffer, withPresentationTime: next.time) else { throw VideoFilter.failure(writer.error) }
                        frames += 1
                        lastTime = next.time
                        if frames % VideoLimits.progressStep == 0, plan.duration > 0 { progress(min(1, max(0, next.time.seconds - plan.startSeconds) / plan.duration)) }
                        // A look that keeps failing is not worth rendering the rest of the movie for.
                        if let failures, failures.count > VideoLimits.gradeFailureCount { throw ExportError.lookFailed }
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
                if grade == nil, resize.isIdentity, plan.drawsNothing {
                    pending.append((nil, buffer, time))
                    continue
                }
                guard let pool = adaptor.pixelBufferPool else { throw VideoFilter.failure(writer.error) }
                var made: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
                guard let target = made else { throw VideoFilter.failure(writer.error) }
                // A pooled YUV destination can default to a different matrix at SD sizes.
                // Match the writer before CI converts RGB, including 709 primaries with a 601 matrix.
                CVBufferSetAttachment(target, kCVImageBufferYCbCrMatrixKey,
                                      plan.color.matrix as CFString, .shouldPropagate)
                let destination = CIRenderDestination(pixelBuffer: target)
                let space = plan.color.space
                destination.colorSpace = space
                // Read in the space it is written in: left to itself, Core Image reads a 709 frame's tone differently
                // from how the destination writes it, and shadows come out lifted.
                let frame = plan.color.isHDR || space == nil ? CIImage(cvPixelBuffer: buffer)
                    : CIImage(cvPixelBuffer: buffer, options: [.colorSpace: space as Any])
                let overlay = try decor?.overlay(at: time.seconds)
                let image: CIImage
                if let framing = plan.framing {
                    // Graded as stored, turned upright, framed, finished, decorated, then resized (2026-12-01).
                    let graded = grade?(frame, time.seconds) ?? frame
                    let framed = framing.apply(to: VideoBlur.uprightFrame(graded, turned: plan.transform), even: true)
                    let finished = plan.finishing?.finish(framed, time: time.seconds) ?? framed
                    let decorated = overlay.map { VideoDecorCompositor.apply($0, to: finished) } ?? finished
                    image = resize.finish(resize.scaled(decorated))
                } else {
                    let sized = resize.scaled(frame)
                    let graded = grade?(sized, time.seconds) ?? sized
                    let finished = plan.finishing?.finish(graded, time: time.seconds) ?? graded
                    let decorated = overlay.map { layer in
                        VideoBlur.upright(finished, turned: plan.transform) { VideoDecorCompositor.apply(layer, to: $0) }
                    } ?? finished
                    image = resize.finish(decorated)
                }
                pending.append((try context.startTask(toRender: image, to: destination), target, time))
            }
        }
    }
}
