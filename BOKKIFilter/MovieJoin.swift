@preconcurrency import AVFoundation
import CoreImage
import Foundation

/// Several movies made into one (대표 2026-12-01, Meitu free features): in the order they were picked, joined with a crossfade of
/// a fixed length (None, 0.5, 1 or 2 s, as iMovie offers them), with music from the person's own files looped to the length and
/// faded out at the end. Each movie has had its look, trim and effects put on by the usual export first; this only places them.
/// The picture is written at the first movie's upright size on the highest-quality HEVC preset; the others are fitted inside it.
enum MovieJoin {
    /// The transition lengths offered, in seconds; 0 is a straight cut.
    static let transitions: [Double] = [0, 0.5, 1, 2]
    static let defaultTransition = 0.5
    /// The music's fade at the end of the joined movie, at most this long.
    static let musicFade = 1.5
    /// Where the two sliders start: the movies' own sound in full, the music under it.
    static let defaultMusicVolume = 0.5
    static let defaultVideoVolume = 1.0

    // MARK: Timing (pure, tested)

    /// The crossfade actually used: never more than half the shortest movie, so a fade never runs into the next one; 0 for
    /// fewer than two movies.
    static func fade(requested: Double, durations: [Double]) -> Double {
        guard durations.count > 1, requested.isFinite, requested > 0 else { return 0 }
        let shortest = durations.min() ?? 0
        return max(0, min(requested, shortest / 2))
    }

    /// Where each movie starts in the joined one: each overlaps the one before by `fade`.
    static func starts(durations: [Double], fade: Double) -> [Double] {
        var at = 0.0
        return durations.map { length in
            defer { at += length - fade }
            return at
        }
    }

    /// How long the joined movie is: the movies end to end, less one fade at every join.
    static func total(durations: [Double], fade: Double) -> Double {
        guard !durations.isEmpty else { return 0 }
        return max(0, durations.reduce(0, +) - fade * Double(durations.count - 1))
    }

    /// The music laid end to end until the movie is over, the last piece cut short: (where it starts, how long it plays).
    static func musicPieces(musicLength: Double, total: Double) -> [(at: Double, length: Double)] {
        guard musicLength > 0.05, total > 0, musicLength.isFinite, total.isFinite else { return [] }
        var pieces: [(at: Double, length: Double)] = []
        var at = 0.0
        while at < total - 0.001 {
            let length = min(musicLength, total - at)
            pieces.append((at, length))
            at += length
        }
        return pieces
    }

    /// The music's fade-out at the end: (start, length), a quarter of the movie at most.
    static func musicFadeOut(total: Double) -> (start: Double, length: Double) {
        let length = max(0, min(musicFade, total / 4))
        return (max(0, total - length), length)
    }

    /// A volume from a slider, kept inside 0…1.
    static func volume(_ value: Double) -> Float { Float(value.isFinite ? min(1, max(0, value)) : 0) }

    /// What the line under the Transition choice says when a fade had to be shortened (nil when it was not).
    static func shortenedNote(requested: Double, used: Double) -> String? {
        guard requested > 0, used + 0.001 < requested else { return nil }
        return used <= 0 ? "A movie is too short for a transition, so they are cut together."
            : String(format: "A movie is short, so the transitions last %.1f s.", used)
    }

    /// The upright size made even (encoders want even sides).
    static func renderSize(_ upright: CGSize) -> CGSize {
        func even(_ v: CGFloat) -> CGFloat { max(2, (abs(v) / 2).rounded(.down) * 2) }
        return CGSize(width: even(upright.width), height: even(upright.height))
    }

    /// The transform that stands a track's picture upright (its `preferredTransform`) and fits it in the middle of `render`.
    static func fit(natural: CGSize, transform: CGAffineTransform, into render: CGSize) -> CGAffineTransform {
        let box = CGRect(origin: .zero, size: natural).applying(transform)
        guard box.width > 0, box.height > 0 else { return transform }
        let scale = min(render.width / box.width, render.height / box.height)
        let moved = transform.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
        return moved.concatenating(CGAffineTransform(scaleX: scale, y: scale))
            .concatenating(CGAffineTransform(translationX: (render.width - box.width * scale) / 2,
                                             y: (render.height - box.height * scale) / 2))
    }

    // MARK: Making it

    enum JoinError: LocalizedError {
        case tooFew, unreadable, cannotWrite
        var errorDescription: String? {
            switch self {
            case .tooFew: "Open two or more videos together to join them."
            case .unreadable: "One of the videos could not be read."
            case .cannotWrite: "The joined video could not be saved."
            }
        }
    }

    struct Settings: Sendable {
        var transition = MovieJoin.defaultTransition
        var music: URL?
        var musicVolume = MovieJoin.defaultMusicVolume
        var videoVolume = MovieJoin.defaultVideoVolume
    }

    private struct Clip {
        let asset: AVURLAsset
        let video: AVAssetTrack
        let audio: AVAssetTrack?
        let range: CMTimeRange
        let natural: CGSize
        let transform: CGAffineTransform
        let frameRate: Float
    }

    private static let scale: CMTimeScale = 600
    private static func time(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: scale) }

    /// A joined movie and the crossfade it was made with (shorter than asked when a movie is short).
    struct Joined: Sendable { let url: URL; let fade: Double }

    /// The joined movie written to a new file. `progress` runs 0…1. Cancelling the task stops it and leaves nothing.
    static func export(_ sources: [URL], settings: Settings, progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Joined {
        guard sources.count > 1 else { throw JoinError.tooFew }
        var clips: [Clip] = []
        for url in sources {
            let asset = AVURLAsset(url: url)
            guard let video = try await VideoFilter.mainVideoTrack(asset) else { throw JoinError.unreadable }
            let (range, natural, transform, rate) = try await video.load(.timeRange, .naturalSize, .preferredTransform, .nominalFrameRate)
            let audio = try await asset.loadTracks(withMediaType: .audio).first
            guard range.duration.seconds.isFinite, range.duration.seconds > 0 else { throw JoinError.unreadable }
            clips.append(Clip(asset: asset, video: video, audio: audio, range: range, natural: natural, transform: transform, frameRate: rate))
        }
        let durations = clips.map { $0.range.duration.seconds }
        let fade = Self.fade(requested: settings.transition, durations: durations)
        let first = clips[0]
        let render = renderSize(CGRect(origin: .zero, size: first.natural).applying(first.transform).size)

        let composition = AVMutableComposition()
        // Two picture tracks and two sound tracks, taken in turn, so a fade has both movies at once.
        guard let videoA = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let videoB = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioA = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid),
              let audioB = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw JoinError.cannotWrite
        }
        let videos = [videoA, videoB], audios = [audioA, audioB]
        var audioParameters: [AVMutableAudioMixInputParameters] = []
        let partA = AVMutableAudioMixInputParameters(track: audioA), partB = AVMutableAudioMixInputParameters(track: audioB)
        let audioParts = [partA, partB]
        let videoVolume = volume(settings.videoVolume)
        var instructions: [AVMutableVideoCompositionInstruction] = []
        let fadeTime = time(fade)
        // Times are added up exactly (the clips' own lengths), so one instruction ends where the next begins.
        var cursor = CMTime.zero

        for (index, clip) in clips.enumerated() {
            let slot = index % 2
            let at = cursor
            try videos[slot].insertTimeRange(clip.range, of: clip.video, at: at)
            if let audio = clip.audio {
                let audioRange = try await audio.load(.timeRange)
                let kept = audioRange.intersection(clip.range)
                if kept.duration > .zero {
                    try audios[slot].insertTimeRange(kept, of: audio, at: at + (kept.start - clip.range.start))
                }
            }
            let end = at + clip.range.duration
            cursor = end - fadeTime
            // Sound: in at full over the fade in, out over the fade out.
            let part = audioParts[slot]
            if index > 0, fade > 0 {
                part.setVolumeRamp(fromStartVolume: 0, toEndVolume: videoVolume, timeRange: CMTimeRange(start: at, duration: fadeTime))
            } else {
                part.setVolume(videoVolume, at: at)
            }
            if index < clips.count - 1, fade > 0 {
                part.setVolumeRamp(fromStartVolume: videoVolume, toEndVolume: 0,
                                   timeRange: CMTimeRange(start: end - fadeTime, duration: fadeTime))
            }
            // Picture: this movie alone between its fades, then both while it fades into the next.
            let alone = CMTimeRange(start: index > 0 ? at + fadeTime : at,
                                    end: index < clips.count - 1 ? end - fadeTime : end)
            let fitted = fit(natural: clip.natural, transform: clip.transform, into: render)
            if alone.duration > .zero {
                let only = AVMutableVideoCompositionInstruction()
                only.timeRange = alone
                let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: videos[slot])
                layer.setTransform(fitted, at: alone.start)
                only.layerInstructions = [layer]
                instructions.append(only)
            }
            if index < clips.count - 1, fade > 0 {
                let next = clips[index + 1]
                let crossing = CMTimeRange(start: end - fadeTime, duration: fadeTime)
                let both = AVMutableVideoCompositionInstruction()
                both.timeRange = crossing
                let out = AVMutableVideoCompositionLayerInstruction(assetTrack: videos[slot])
                out.setTransform(fitted, at: crossing.start)
                out.setOpacityRamp(fromStartOpacity: 1, toEndOpacity: 0, timeRange: crossing)
                let into = AVMutableVideoCompositionLayerInstruction(assetTrack: videos[1 - slot])
                into.setTransform(fit(natural: next.natural, transform: next.transform, into: render), at: crossing.start)
                both.layerInstructions = [out, into]
                instructions.append(both)
            }
        }
        audioParameters = audioParts

        if let music = settings.music {
            let song = AVURLAsset(url: music)
            if let musicTrack = try await song.loadTracks(withMediaType: .audio).first,
               let musicLane = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let songRange = try await musicTrack.load(.timeRange)
                let total = (cursor + fadeTime).seconds
                for piece in musicPieces(musicLength: songRange.duration.seconds, total: total) {
                    try musicLane.insertTimeRange(CMTimeRange(start: songRange.start, duration: time(piece.length)), of: musicTrack, at: time(piece.at))
                }
                let lift = AVMutableAudioMixInputParameters(track: musicLane)
                let level = volume(settings.musicVolume)
                lift.setVolume(level, at: .zero)
                let out = musicFadeOut(total: total)
                if out.length > 0 {
                    lift.setVolumeRamp(fromStartVolume: level, toEndVolume: 0, timeRange: CMTimeRange(start: time(out.start), duration: time(out.length)))
                }
                audioParameters.append(lift)
            } else {
                throw MusicError.unreadable
            }
        }
        // Empty sound lanes would be written as silent tracks.
        for lane in [audioA, audioB] where lane.segments.isEmpty { composition.removeTrack(lane) }
        audioParameters = audioParameters.filter { part in composition.tracks.contains { $0.trackID == part.trackID } }

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = render
        let fps = min(60, max(24, clips.map(\.frameRate).max() ?? 30))
        videoComposition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rounded()))
        videoComposition.instructions = instructions
        let mix = AVMutableAudioMix()
        mix.inputParameters = audioParameters

        let output = try ExportFiles.makeURL(look: "Joined", extension: "mov")
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHEVCHighestQuality) else {
            throw JoinError.cannotWrite
        }
        session.videoComposition = videoComposition
        session.audioMix = mix
        session.shouldOptimizeForNetworkUse = false
        let watch = Task {
            for await state in session.states(updateInterval: 0.25) {
                if case .exporting(let p) = state { progress(p.fractionCompleted) }
            }
        }
        defer { watch.cancel() }
        do {
            try await session.export(to: output, as: .mov)
        } catch {
            ExportFiles.discard(output)
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
        progress(1)
        return Joined(url: output, fade: fade)
    }

    enum MusicError: LocalizedError {
        case unreadable, protected
        var errorDescription: String? {
            switch self {
            case .unreadable: "This music file could not be read."
            case .protected: "This song can't be used. It may be protected or not downloaded to this iPhone."
            }
        }
    }
}
