@preconcurrency import AVFoundation
import BokkiEncoderCore
import CoreImage
import CoreImage.CIFilterBuiltins
import VideoToolbox

extension VideoFilter {
    // MARK: Metadata

    /// The movie's own items, with the date it was made added when the file does not carry one, so Photos shows the shot date.
    static func withCreationDate(_ items: [AVMetadataItem], date: Date?) -> [AVMetadataItem] {
        guard let date, !items.contains(where: { $0.identifier == .quickTimeMetadataCreationDate }) else { return items }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataCreationDate
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        item.value = formatter.string(from: date) as NSString
        return items + [item]
    }

    // MARK: Orientation

    /// The track's turn for a frame resized to `outputSize`: the quarter turn or mirror of the source's `transform` (signs
    /// only, as `VideoBlur.uprightTurn` reads it), moved so the turned frame starts at (0, 0) again. The source's own move
    /// matches its own size, so a resized portrait frame would otherwise be shown off its place. Anything other than a quarter
    /// turn or mirror keeps its turn as it is and is only moved.
    static func resizedTransform(_ transform: CGAffineTransform, outputSize: CGSize) -> CGAffineTransform {
        func sign(_ value: CGFloat) -> CGFloat { value > 0.001 ? 1 : value < -0.001 ? -1 : 0 }
        let a = sign(transform.a), b = sign(transform.b), c = sign(transform.c), d = sign(transform.d)
        let straight = a != 0 && d != 0 && b == 0 && c == 0
        let quarter = a == 0 && d == 0 && b != 0 && c != 0
        var turn = straight || quarter ? CGAffineTransform(a: a, b: b, c: c, d: d, tx: 0, ty: 0)
            : CGAffineTransform(a: transform.a, b: transform.b, c: transform.c, d: transform.d, tx: 0, ty: 0)
        let turned = CGRect(origin: .zero, size: outputSize).applying(turn)
        guard turned.minX.isFinite, turned.minY.isFinite else { return transform }
        turn.tx = -turned.minX
        turn.ty = -turned.minY
        return turn
    }

    /// Where the written movie ends: the source's end, or the end of the last frame when that is later. Nil when neither is a
    /// real time, and the writer is left to decide.
    static func sessionEnd(sourceEnd: CMTime, lastFrame: CMTime, frameDuration: CMTime) -> CMTime? {
        let frameEnd = lastFrame.isNumeric && frameDuration.isNumeric && frameDuration > .zero ? lastFrame + frameDuration : CMTime.invalid
        switch (sourceEnd.isNumeric && sourceEnd > .zero, frameEnd.isNumeric) {
        case (true, true): return max(sourceEnd, frameEnd)
        case (true, false): return sourceEnd
        case (false, true): return frameEnd
        case (false, false): return nil
        }
    }

    // MARK: Transcode

    /// Reads the source, grades and resizes the picture, writes it with everything else carried over as it was.
    /// Returns what could not be carried.
    static func transcode(_ plan: Plan, output: URL, grade: (@Sendable (CIImage, Double) -> CIImage)?,
                          metadata: [AVMetadataItem]? = nil, inFlight: Int, flag: CancelFlag, failures: GradeFailures? = nil, progress: @escaping @Sendable (Double) -> Void) async throws -> [String] {
        let color = plan.color
        let reader = try AVAssetReader(asset: plan.asset)
        // A trimmed movie reads only its kept part, sound and all.
        if let range = plan.timeRange { reader.timeRange = range }
        let videoOut = AVAssetReaderTrackOutput(track: plan.video.track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: color.pixelFormat,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
        ])
        videoOut.alwaysCopiesSampleData = false
        reader.add(videoOut)

        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        writer.metadata = withCreationDate(metadata ?? plan.metadata, date: plan.creationDate)
        // The source's own time scales keep frame times such as 1001/30000 s exact (the writer's default is 600).
        if plan.movieTimeScale > 0 { writer.movieTimeScale = plan.movieTimeScale }
        var warnings: [String] = []

        // A picture that goes through as it is keeps the file's own colour tags: nothing is filled in or changed.
        let passthrough = grade == nil && plan.size == plan.outputSize && plan.drawsNothing
        let settings = videoSettingsLadder(plan, retag: !passthrough)
        let accepted = settings.first { writer.canApply(outputSettings: $0, forMediaType: .video) } ?? settings[settings.count - 1]
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: accepted)
        videoIn.expectsMediaDataInRealTime = false
        // Through as it is, the source's own turn exactly; at a new size its move is set for that size.
        // A framed movie's frames are written upright: no turn at all.
        videoIn.transform = plan.framing != nil ? .identity
            : plan.size == plan.outputSize ? plan.transform : resizedTransform(plan.transform, outputSize: plan.outputSize)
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

        guard reader.startReading() else { throw failure(reader.error) }
        guard writer.startWriting() else {
            reader.cancelReading()
            // A size the encoder cannot take shows up here, as a failure to start.
            let pixels = max(plan.outputSize.width * plan.outputSize.height, plan.size.width * plan.size.height)
            if pixels > VideoLimits.largePixels { throw ExportError.tooLarge }
            throw failure(writer.error)
        }
        // The written movie starts at the trim's start (the file's own timeline starts at 0 again).
        writer.startSession(atSourceTime: plan.timeRange?.start ?? .zero)

        // The other tracks feed themselves, so the writer never waits on them while frames are rendering.
        let pipes = Pipes()
        for (index, feed) in feeds.enumerated() {
            Self.feed(feed.out, into: feed.input, writer: writer, label: "\(index)", pipes: pipes, flag: flag)
        }
        let loop = FrameLoop(plan: plan, out: videoOut, input: videoIn, adaptor: adaptor, writer: writer, grade: grade,
                             inFlight: VideoLimits.inFlight(requested: inFlight, pixels: max(plan.outputSize.width * plan.outputSize.height,
                                                                                          plan.size.width * plan.size.height)),
                             flag: flag, pipes: pipes, failures: failures, progress: progress)
        loop.start(on: DispatchQueue(label: "bokki.filter.frames"))
        // A writer that fails on its own, or a cancel while the encoder has no room, calls no pipe back: this ends them.
        let watch = pipes.watch(writer, flag: flag)
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            pipes.group.notify(queue: .global()) { done.resume() }
        }
        watch.cancel()

        // Every pipe has stopped appending, so the writer can be told to stop.
        if flag.isCancelled || pipes.error != nil || reader.status != .completed {
            let reason = pipes.error ?? (reader.status == .failed ? reader.error : nil)
            reader.cancelReading()
            writer.cancelWriting()
            // Only the person's (or the system's) stop is a cancellation; a reader that ended early with no word is a failure.
            if reason == nil, !flag.isCancelled { throw failure(nil) }
            throw reason ?? CancellationError()
        }
        let failed = failures?.count ?? 0
        switch VideoLimits.gradeVerdict(failed: failed, total: loop.frames) {
        case .clean: break
        case .warn: warnings.append("The look could not be applied to \(failed) frame\(failed == 1 ? "" : "s").")
        case .fail:
            reader.cancelReading()
            writer.cancelWriting()
            throw ExportError.lookFailed
        }
        // The last frame lasts until the source's end (or its own frame time when later), not however long the writer guesses.
        if let end = sessionEnd(sourceEnd: plan.sourceEnd, lastFrame: loop.lastTime, frameDuration: plan.frameDuration) {
            writer.endSession(atSourceTime: end)
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure(writer.error) }
        if flag.isCancelled { throw CancellationError() }
        progress(1)
        return warnings
    }
}
