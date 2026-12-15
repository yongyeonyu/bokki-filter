import AVFoundation
import CameraLUTRender
import CoreImage
import Testing
import UIKit
@testable import BOKKIFilter

/// The playing preview: frames drawn through `VideoFilter.previewComposition`, read back with an image generator.
struct VideoPreviewTests {
    @Test func matrixFollowsTheSourceBeforePreviewScaling() {
        let sd = CGSize(width: 640, height: 360)
        let hd = CGSize(width: 1080, height: 1920)
        let m601 = AVVideoYCbCrMatrix_ITU_R_601_4
        let m709 = AVVideoYCbCrMatrix_ITU_R_709_2
        #expect(VideoFilter.previewMatrix(file: .init(), size: sd, fallback: m709) == m601)
        #expect(VideoFilter.previewMatrix(file: .init(), size: hd, fallback: m709) == m709)
        #expect(VideoFilter.previewMatrix(file: .init(matrix: m709), size: sd, fallback: m601) == m709)
        #expect(VideoFilter.previewMatrix(file: .init(matrix: m601), size: hd, fallback: m709) == m601)
    }

    /// A look that visibly changes colour and can be used on a movie.
    private static let look = FilterEngine.loadLooks().first { $0.id == "shotguide-tokyo_street" }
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

    /// As `mean`, but the frame as its source declares it (an HLG preview is not tone-mapped to SDR on the way out), read in
    /// extended linear sRGB and given back sRGB-encoded on a 0…255 scale, so an SDR frame reads as `mean` does.
    private func linearMean(_ url: URL, composition: AVVideoComposition?, at seconds: Double = 0.5,
                            x: Double, width: Double) async throws -> SIMD3<Double> {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.dynamicRangePolicy = .matchSource
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        let box = CGRect(x: Double(frame.width) * x, y: Double(frame.height) * 0.25,
                         width: Double(frame.width) * width, height: Double(frame.height) * 0.5).integral
        let part = try #require(frame.cropping(to: box))
        var pixel = [Float](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 32, bytesPerRow: 16,
                                             space: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.floatComponents.rawValue
                                                 | CGBitmapInfo.byteOrder32Little.rawValue))
        context.interpolationQuality = .high
        context.draw(part, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        func encode(_ v: Float) -> Double {
            let l = Double(max(v, 0))
            return 255 * (l <= 0.0031308 ? 12.92 * l : 1.055 * pow(l, 1 / 2.4) - 0.055)
        }
        return SIMD3(encode(pixel[0]), encode(pixel[1]), encode(pixel[2]))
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

    /// A Log conversion on an HLG movie (2026-11-28 review): the preview and the saved file must start the conversion from the
    /// same values, so one frame of each looks the same across the grey ramp. The SDR clip is the control.
    @Test(arguments: ["sdr", "601", "hlg", "wide"])
    func theLogConversionStartsFromTheSameValuesInThePreviewAndTheFile(kind: String) async throws {
        let hdr = kind == "hlg"
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        spec.flat = nil
        spec.matrix601 = kind == "601"
        spec.noise = 0
        if kind == "hlg" { spec.hdr = true; spec.tenBit = true; spec.codec = .hevc }
        if kind == "wide" { spec.wideSDR = true; spec.tenBit = true; spec.codec = .hevc }
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let conversion = try #require(DLogConversion.action6)
        let preview = try await VideoFilter.previewComposition(url, look: plainLook, conversion: conversion)
        let saved = try await VideoFilter.export(url, look: nil, conversion: conversion)
        defer { if !saved.isOriginal { try? FileManager.default.removeItem(at: saved.url) } }
        var worst = 0.0
        for x in [0.1, 0.35, 0.6, 0.85] {
            let a = try await linearMean(url, composition: preview, x: x, width: 0.05)
            let b = try await linearMean(saved.url, composition: nil, x: x, width: 0.05)
            worst = max(worst, distance(a, b))
            print("log-start \(kind) x=\(x) preview=\(a) file=\(b)")
        }
        #expect(worst < 12, "\(kind) (hdr \(hdr)): preview and file differ by \(worst)")
    }

    /// The thumbnails and graphs of a converted HLG movie start from the same values as the saved file (2026-11-29): the first
    /// frame as stored, not the poster, which is already SDR. Without the stored still they come out far darker.
    @MainActor @Test func theThumbnailsOfAConvertedHLGMovieMatchTheFile() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        spec.noise = 0
        spec.hdr = true
        spec.tenBit = true
        spec.codec = .hevc
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(await model.open(video: url) == .opened)
        defer { model.closeVideo() }
        model.convertsLog = true
        #expect(model.videoStoredStill != nil)
        let still = try #require(model.photo?.preview)
        let correction = try #require(model.previewCorrection)
        let saved = try await VideoFilter.export(url, look: nil, conversion: try #require(model.logConversion))
        defer { if !saved.isOriginal { try? FileManager.default.removeItem(at: saved.url) } }
        var worst = 0.0
        for x in [0.1, 0.35, 0.6, 0.85] {
            let a = try ciMean(correction(still), x: x, width: 0.05)
            let b = try await linearMean(saved.url, composition: nil, at: 0, x: x, width: 0.05)
            worst = max(worst, distance(a, b))
            print("thumb-start x=\(x) thumbnail=\(a) file=\(b)")
        }
        #expect(worst < 12, "thumbnail and file differ by \(worst)")
        model.videoStoredStill = nil
        let poster = try #require(model.previewCorrection)
        let fromPoster = try ciMean(poster(still), x: 0.6, width: 0.05)
        let file = try await linearMean(saved.url, composition: nil, at: 0, x: 0.6, width: 0.05)
        #expect(distance(fromPoster, file) > 20, "from the SDR poster it would not match")
    }

    /// Mean of a part of a Core Image picture, read as `linearMean` reads a frame.
    private func ciMean(_ image: CIImage, x: Double, width: Double) throws -> SIMD3<Double> {
        let e = image.extent
        let box = CGRect(x: e.minX + e.width * x, y: e.minY + e.height * 0.25, width: e.width * width, height: e.height * 0.5).integral
        let average = image.cropped(to: box).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: box)])
        var pixel = [Float](repeating: 0, count: 4)
        CIContext().render(average, toBitmap: &pixel, rowBytes: 16, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBAf,
                           colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!)
        func encode(_ v: Float) -> Double {
            let l = Double(max(v, 0))
            return 255 * (l <= 0.0031308 ? 12.92 * l : 1.055 * pow(l, 1 / 2.4) - 0.055)
        }
        return SIMD3(encode(pixel[0]), encode(pixel[1]), encode(pixel[2]))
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
