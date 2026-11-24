import AVFoundation
import CameraLUTRender
import CoreImage
import Testing
import UIKit
@testable import BOKKIFilter

/// The playing preview: frames drawn through `VideoFilter.previewComposition`, read back with an image generator.
struct VideoPreviewTests {
    /// A look that visibly changes colour and can be used on a movie.
    private static let look = FilterEngine.loadLooks().first { $0.id == "shotguide-hong_kong_street" }
        ?? FilterEngine.loadLooks().first { $0.cube != nil && !CameraLUTPresets.isPhotoOnly($0.id) }!

    @Test func theCompositionDeclaresTheSourcesTagsOnlyForHDR() {
        let hlg = (primaries: AVVideoColorPrimaries_ITU_R_2020, transfer: AVVideoTransferFunction_ITU_R_2100_HLG,
                   matrix: AVVideoYCbCrMatrix_ITU_R_2020)
        #expect(VideoFilter.previewTags(isHDR: true, source: hlg) == hlg)
        let sdr = VideoFilter.previewTags(isHDR: false, source: hlg)
        #expect(sdr.primaries == AVVideoColorPrimaries_ITU_R_709_2 && sdr.transfer == AVVideoTransferFunction_ITU_R_709_2
                && sdr.matrix == AVVideoYCbCrMatrix_ITU_R_709_2)
        #expect(VideoFilter.previewTags(isHDR: true, source: nil).transfer == AVVideoTransferFunction_ITU_R_709_2, "nothing to follow")
    }

    /// Mean RGB (0…255) of a part of the frame at `seconds`, `x` and `width` as fractions of the frame's width.
    private func mean(_ url: URL, composition: AVVideoComposition?, at seconds: Double = 0.5,
                      x: Double, width: Double) async throws -> SIMD3<Double> {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        let box = CGRect(x: Double(frame.width) * x, y: Double(frame.height) * 0.25,
                         width: Double(frame.width) * width, height: Double(frame.height) * 0.5).integral
        let part = try #require(frame.cropping(to: box))
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .high
        context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return SIMD3(Double(pixel[0]), Double(pixel[1]), Double(pixel[2]))
    }

    private func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let d = a - b
        return (d * d).sum().squareRoot()
    }

    private func clip() async throws -> URL {
        var spec = TestClip.Spec()
        spec.seconds = 1
        return try await TestClip.make(spec)
    }

    @Test func aLookChangesThePreviewFrames() async throws {
        let url = try await clip()
        defer { try? FileManager.default.removeItem(at: url) }
        let plain = try await VideoFilter.previewComposition(url, look: plainLook)
        let graded = try await VideoFilter.previewComposition(url, look: Self.look, usesFaces: false)
        let before = try await mean(url, composition: plain, x: 0.1, width: 0.8)
        let after = try await mean(url, composition: graded, x: 0.1, width: 0.8)
        #expect(distance(before, after) > 4, "\(Self.look.id) changes the picture: \(before) against \(after)")
    }

    @Test func theSplitLineShowsTheOriginalOnTheLeftAndTheLookOnTheRight() async throws {
        let url = try await clip()
        defer { try? FileManager.default.removeItem(at: url) }
        let split = SplitPosition(fraction: 0.5)
        let plain = try await VideoFilter.previewComposition(url, look: plainLook)
        let graded = try await VideoFilter.previewComposition(url, look: Self.look, usesFaces: false)
        let divided = try await VideoFilter.previewComposition(url, look: Self.look, usesFaces: false, split: split)

        // The line is always on; at the left edge the whole frame is the look.
        split.fraction = 0
        let edge = try await mean(url, composition: divided, x: 0.1, width: 0.3)
        #expect(distance(edge, try await mean(url, composition: graded, x: 0.1, width: 0.3)) < 2)

        split.fraction = 0.5
        let left = try await mean(url, composition: divided, x: 0.1, width: 0.3)
        let right = try await mean(url, composition: divided, x: 0.6, width: 0.3)
        #expect(distance(left, try await mean(url, composition: plain, x: 0.1, width: 0.3)) < 2, "left of the line is the original")
        #expect(distance(right, try await mean(url, composition: graded, x: 0.6, width: 0.3)) < 2, "right of the line is the look")

        // Moved: what was the original becomes the look, without building the composition again.
        split.fraction = 0.05
        let moved = try await mean(url, composition: divided, x: 0.1, width: 0.3)
        #expect(distance(moved, try await mean(url, composition: graded, x: 0.1, width: 0.3)) < 2, "the line moved left of this part")
    }

    @Test func theMovieIsMeasuredOnceForItsCompositions() async throws {
        let url = try await clip()
        defer { try? FileManager.default.removeItem(at: url) }
        let first = try await VideoFilter.previewInfo(url)
        let direct = try await VideoFilter.info(url)
        let again = try await VideoFilter.previewInfo(url)
        #expect(first.size == direct.size && first.duration == direct.duration)
        #expect(again.size == first.size && again.duration == first.duration)
    }
}
