@preconcurrency import AVFoundation

extension VideoFilter {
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
    static func feed(_ out: AVAssetReaderTrackOutput, into input: AVAssetWriterInput, writer: AVAssetWriter,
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
}
