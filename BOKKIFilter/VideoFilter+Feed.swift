@preconcurrency import AVFoundation

extension VideoFilter {
    // MARK: Pipes

    /// The pipes of one export: the first error, a count of those still running, and a way to end each from outside.
    final class Pipes: @unchecked Sendable {
        let group = DispatchGroup()
        private let lock = NSLock()
        private var failure: Error?
        private var stops: [@Sendable () -> Void] = []
        var error: Error? { lock.withLock { failure } }
        func fail(_ error: Error) { lock.withLock { if failure == nil { failure = error } } }

        /// A pipe's way to end itself (on its own queue) when nobody will call it again: an input is only called back when it
        /// has room, and a writer that failed on its own (the GPU taken in the background, a full disk) never has room again.
        func onStop(_ stop: @escaping @Sendable () -> Void) { lock.withLock { stops.append(stop) } }

        /// Stop closures retain the track readers and frame loop until the last track finishes.
        func releaseStops() { lock.withLock { stops.removeAll() } }

        /// Ends every pipe that is still running; each one that already ended ignores it. Runs them once.
        func stopAll() {
            let all = lock.withLock { () -> [@Sendable () -> Void] in
                defer { stops = [] }
                return stops
            }
            all.forEach { $0() }
        }

        /// What `watch` does when it looks: stop the pipes when the writer failed or the export was cancelled.
        static func shouldStop(writer status: AVAssetWriter.Status, cancelled: Bool) -> Bool {
            cancelled || status == .failed || status == .cancelled
        }

        /// Looks at the writer until cancelled; when it failed (or the export was cancelled) while a pipe waits for room,
        /// records the writer's reason and ends the pipes, so the export ends instead of waiting for ever.
        func watch(_ writer: AVAssetWriter, flag: CancelFlag, every interval: Duration = .milliseconds(200)) -> Task<Void, Never> {
            nonisolated(unsafe) let writer = writer
            return Task.detached { [self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: interval)
                    guard !Task.isCancelled else { return }
                    let status = writer.status
                    guard Self.shouldStop(writer: status, cancelled: flag.isCancelled) else { continue }
                    if status == .failed { fail(VideoFilter.failure(writer.error)) }
                    flag.cancel()
                    stopAll()
                    return
                }
            }
        }
    }

    /// One track that goes through untouched, fed whenever its input has room: no decoding, no waiting on the picture.
    static func feed(_ out: AVAssetReaderTrackOutput, into input: AVAssetWriterInput, writer: AVAssetWriter,
                             label: String, pipes: Pipes, flag: CancelFlag) {
        pipes.group.enter()
        let queue = DispatchQueue(label: "bokki.filter.feed.\(label)")
        nonisolated(unsafe) var finished = false
        nonisolated(unsafe) let input = input
        nonisolated(unsafe) let out = out
        nonisolated(unsafe) let writer = writer
        pipes.onStop {
            queue.async {
                guard !finished else { return }
                finished = true
                input.markAsFinished()
                pipes.group.leave()
            }
        }
        input.requestMediaDataWhenReady(on: queue) {
            while !finished, input.isReadyForMoreMediaData {
                if !flag.isCancelled, let sample = out.copyNextSampleBuffer() {
                    if input.append(sample) {
                        #if DEBUG
                        if input.mediaType == .audio { FilterBench.audioSamples += 1 }
                        #endif
                        continue
                    }
                    pipes.fail(failure(writer.error))
                    flag.cancel()
                }
                finished = true
                input.markAsFinished()
                pipes.group.leave()
            }
        }
    }
}
