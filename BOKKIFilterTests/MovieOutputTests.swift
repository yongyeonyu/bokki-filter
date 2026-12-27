@preconcurrency import AVFoundation
import CoreImage
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// Movies made by the movie panel's tools (2026-12-01): a trimmed save, an enhanced preview and save, and joined movies.
@MainActor
struct MovieOutputTests {
    private func frame(_ url: URL, composition: AVVideoComposition? = nil, at seconds: Double = 0.5) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    /// The mean green of a frame on a small grid, 0…255.
    private func brightness(_ image: CGImage) -> Double {
        var data = [UInt8](repeating: 0, count: 32 * 18 * 4)
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        data.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: 32, height: 18, bitsPerComponent: 8, bytesPerRow: 128, space: space,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            ctx?.draw(image, in: CGRect(x: 0, y: 0, width: 32, height: 18))
        }
        var sum = 0.0
        for i in stride(from: 1, to: data.count, by: 4) { sum += Double(data[i]) }
        return sum / Double(32 * 18)
    }

    private func seconds(_ url: URL, _ type: AVMediaType = .video) async throws -> Double {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: type).first else { return 0 }
        return try await track.load(.timeRange).duration.seconds
    }

    @Test func aTrimmedSaveKeepsOnlyThePartBetweenTheHandles() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 3
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let trim = MovieTrim(start: 1, end: 2.2)
        let settings = ExportSettings(videoSize: .targetMegabytes(0.2))
        let asset = AVURLAsset(url: url)
        let original = try await VideoFilter.Plan.make(asset: asset, settings: settings)
        let kept = try await VideoFilter.Plan.make(asset: asset, settings: settings, trim: trim)
        #expect(kept.duration == trim.length)
        #expect(kept.frameCount < original.frameCount)
        #expect(kept.bitRate > original.bitRate)
        let made = try await VideoFilter.export(url, look: plainLook, trim: trim)
        defer { try? FileManager.default.removeItem(at: made.url) }
        #expect(!made.isOriginal, "a trim is a change")
        let video = try await seconds(made.url)
        #expect(abs(video - 1.2) < 0.1, "the picture lasts the kept part (\(video))")
        let sound = try await seconds(made.url, .audio)
        #expect(sound > 0.9 && sound < 1.4, "the sound is cut with it (\(sound))")
        let facts = try await ClipFacts.read(made.url)
        #expect(abs(Double(facts.frames) - 36) <= 2, "about 1.2 s of 30 fps frames (\(facts.frames))")
        #expect(abs((made.facts.duration ?? 0) - 1.2) < 0.05)
    }

    @Test func anEnhancedSaveAndPreviewAreBrighter() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        spec.flat = 40
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let lift = MovieEnhance(lowLight: 1)
        let made = try await VideoFilter.export(url, look: plainLook, enhance: lift)
        defer { try? FileManager.default.removeItem(at: made.url) }
        #expect(!made.isOriginal)
        let plain = brightness(try await frame(url)), lifted = brightness(try await frame(made.url))
        #expect(lifted > plain + 5, "the saved frames are lifted (\(plain) → \(lifted))")
        let untouched = try await VideoFilter.export(url, look: plainLook, enhance: .off)
        #expect(untouched.isOriginal, "an enhancement that is off changes nothing")

        // The preview reads the same box as the blur, frame by frame.
        let box = VideoBlur()
        let composition = try await VideoFilter.previewComposition(url, look: plainLook, blur: box)
        let before = brightness(try await frame(url, composition: composition))
        box.enhance = lift
        #expect(box.isActive)
        let after = brightness(try await frame(url, composition: composition))
        #expect(after > before + 5, "the playing movie shows it at once (\(before) → \(after))")
        box.enhance = .off
        #expect(!box.isActive, "an empty enhancement is none")
    }

    @Test func joinedMoviesOverlapByTheCrossfadeAndKeepTheirSound() async throws {
        var a = TestClip.Spec(), b = TestClip.Spec()
        a.seconds = 2; b.seconds = 1.5
        a.flat = 30; b.flat = 220
        let first = try await TestClip.make(a), second = try await TestClip.make(b)
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        var settings = MovieJoin.Settings()
        settings.transition = 0.5
        let joined = try await MovieJoin.export([first, second], settings: settings)
        defer { try? FileManager.default.removeItem(at: joined.url) }
        #expect(joined.fade == 0.5)
        let length = try await seconds(joined.url)
        #expect(abs(length - 3.0) < 0.1, "2 + 1.5 - 0.5 (\(length))")
        #expect(try await seconds(joined.url, .audio) > 2.5, "the movies' own sound is there")
        let early = brightness(try await frame(joined.url, at: 0.5))
        let middle = brightness(try await frame(joined.url, at: 1.75))
        let late = brightness(try await frame(joined.url, at: 2.7))
        #expect(early < 60 && late > 180, "first the dark movie, then the bright one (\(early), \(late))")
        #expect(middle > early + 30 && middle < late - 30, "halfway through the fade both show (\(middle))")
        let size = try await ClipFacts.read(joined.url).size
        #expect(size == CGSize(width: 640, height: 360), "the first movie's size")
    }

    @Test func joinedMusicRepeatsToTheEnd() async throws {
        var clip = TestClip.Spec()
        clip.seconds = 1.5
        clip.audio = false
        var song = TestClip.Spec()
        song.seconds = 1
        let first = try await TestClip.make(clip), second = try await TestClip.make(clip), music = try await TestClip.make(song)
        defer { [first, second, music].forEach { try? FileManager.default.removeItem(at: $0) } }
        var settings = MovieJoin.Settings()
        settings.transition = 0
        settings.music = music
        let joined = try await MovieJoin.export([first, second], settings: settings)
        defer { try? FileManager.default.removeItem(at: joined.url) }
        let length = try await seconds(joined.url), sound = try await seconds(joined.url, .audio)
        #expect(abs(length - 3) < 0.1)
        #expect(abs(sound - length) < 0.15, "a 1 s song plays three times to fill 3 s (\(sound))")
        let tooFew = await #expect(throws: MovieJoin.JoinError.self) { try await MovieJoin.export([first], settings: settings) }
        #expect(tooFew != nil)
    }

    @Test func aShortMovieShortensTheCrossfade() async throws {
        var long = TestClip.Spec(), short = TestClip.Spec()
        long.seconds = 2; short.seconds = 0.6
        long.audio = false; short.audio = false
        let first = try await TestClip.make(long), second = try await TestClip.make(short)
        defer { [first, second].forEach { try? FileManager.default.removeItem(at: $0) } }
        var settings = MovieJoin.Settings()
        settings.transition = 2
        let joined = try await MovieJoin.export([first, second], settings: settings)
        defer { try? FileManager.default.removeItem(at: joined.url) }
        #expect(abs(joined.fade - 0.3) < 0.02)
        #expect(abs(try await seconds(joined.url) - 2.3) < 0.1)
    }
}
