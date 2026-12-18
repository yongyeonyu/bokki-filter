import AVFoundation
import CameraLUTRender
import CoreImage
import Testing
import UIKit
@testable import BOKKIFilter

/// The playing preview: frames drawn through `VideoFilter.previewComposition`, read back with an image generator.
struct VideoPreviewTests {
    @Test func trimmingTheChartLeavesTheSameRomeGradeAsManualSelection() async throws {
        var spec = TestClip.Spec()
        spec.metadata = false // DJI source, without a competing CAM capture tag.
        spec.audio = false
        spec.noise = 0
        let plain = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: plain) }
        spec.slateQR = "BOKKI:1:P3:N:8:shotguide-golden_years_film"
        spec.slateFrames = 30
        let chart = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: chart) }
        let read = await OsmoSlate.read(chart, start: .zero)
        let card = try #require(read)
        let rome = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-golden_years_film" })
        #expect(card.city == rome.id && card.strength == 8)
        let manual = try await VideoFilter.export(plain, look: rome, intensity: 0.8, usesFaces: false)
        defer { if !manual.isOriginal { try? FileManager.default.removeItem(at: manual.url) } }
        let cut = try await VideoFilter.export(chart, look: rome, intensity: Double(card.strength) / 10,
                                               usesFaces: false, trim: MovieTrim(start: 1, end: 2))
        defer { if !cut.isOriginal { try? FileManager.default.removeItem(at: cut.url) } }
        for x in [0.1, 0.5, 0.8] {
            let a = try await linearMean(manual.url, composition: nil, at: 1.5, x: x, width: 0.1)
            let b = try await linearMean(cut.url, composition: nil, at: 0.5, x: x, width: 0.1)
            #expect(distance(a, b) < 12)
        }
    }

    /// One decoded frame is also the still input. Exercise the actual four Filter paths.
    @Test(arguments: ["summer_platform", "otaru_snow", "jeonju_table", "golden_years_film", "tokyo_street"],
          [0.0, 0.8, 1.0])
    func cityPhotoAndMovieRoundTrip(city: String, strength: Double) async throws {
        var look = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-" + city })
        look.sceneEdition = .fiveCities
        #expect(look.adaptsScene(intensity: 0.8, isHDR: false))
        #expect(look.adaptsScene(intensity: 1, isHDR: false))
        #expect(!look.adaptsScene(intensity: 1, isHDR: true))
        #expect(!look.adaptsScene(intensity: 0, isHDR: false))
        let url = try await clip()
        defer { try? FileManager.default.removeItem(at: url) }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(value: 1, timescale: 2)).image
        let data = try #require(UIImage(cgImage: frame).pngData())
        let engine = FilterEngine()
        let loaded = await engine.load(data)
        let photo = try #require(loaded)
        let still = await engine.preview(photo, look: look, intensity: strength, usesFaces: false)
        let pixels = try #require(still?.cgImage)
        let file = try await engine.export(photo, look: look, intensity: strength, usesFaces: false)
        defer { try? FileManager.default.removeItem(at: file) }
        let decoded = try #require(CIImage(contentsOf: file))
        let preview = try await VideoFilter.previewComposition(url, look: look, intensity: strength, usesFaces: false)
        let output = try await VideoFilter.export(url, look: look, intensity: strength, usesFaces: false)
        defer { if !output.isOriginal { try? FileManager.default.removeItem(at: output.url) } }
        #expect(output.isOriginal == (strength == 0))
        var largest = SIMD3<Double>.zero
        for x in [0.12, 0.46, 0.78] {
            let a = try ciMean(CIImage(cgImage: pixels), x: x, width: 0.08)
            let b = try ciMean(decoded, x: x, width: 0.08)
            let c = try await linearMean(url, composition: preview, x: x, width: 0.08)
            let d = try await linearMean(output.url, composition: nil, x: x, width: 0.08)
            largest = SIMD3(max(largest.x, distance(a, b)), max(largest.y, distance(c, d)), max(largest.z, distance(a, c)))
            #expect(distance(a, b) < 12, "photo \(city) \(x): \(a) / \(b)")
            #expect(distance(c, d) < 12, "movie \(city) \(x): \(c) / \(d)")
            #expect(distance(a, c) < 12, "same frame \(city) \(x): \(a) / \(c)")
        }
        print("ADAPT1218 \(city) \(strength) still/movie/cross \(largest)")
    }

    @Test @MainActor func seoulProjectOptInSurvivesReopening() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "scene-\(UUID())")!)
        model.looks = FilterEngine.loadLooks()
        var file = ProjectFile(name: "Seoul", savedAt: Date(), items: [], position: 0,
                               lookID: FilterLook.seoulID, strength: 8, usesFaces: false, light: .off)
        for edition in [FilterLook.SceneEdition.legacy, .fiveCities, .seoul, .legacy] {
            file.adaptiveSeoul = edition == .legacy ? nil : true
            file.sceneVersion = edition == .fiveCities ? 2 : nil
            let data = try JSONEncoder().encode(file)
            let restored = try JSONDecoder().decode(ProjectFile.self, from: data)
            await model.applyProjectState(restored)
            let look = try #require(model.selectedLook)
            let active = model.looks.filter { $0.adaptsScene(intensity: 0.8, isHDR: false) }
            #expect(active.count == (edition == .legacy ? 0 : edition == .seoul ? 1 : 5))
            #expect(look.adaptsScene(intensity: 0.8, isHDR: false) == (edition != .legacy))
            #expect(model.currentProjectState().sceneVersion == file.sceneVersion)
            #expect(!look.adaptsScene(intensity: 1, isHDR: true))
            #expect(!look.adaptsScene(intensity: 0, isHDR: false))
            #expect(model.currentProjectState().adaptiveSeoul == file.adaptiveSeoul)
        }
        file.sceneVersion = 99
        file.adaptiveSeoul = true
        #expect(file.sceneEdition == .legacy)
        file.sceneVersion = 2
        file.movie = .init(slate: "BOKKI:1:P3:N:8:shotguide-summer_platform", convertsLog: false)
        file.adaptiveSeoul = true
        #expect(file.sceneEdition == .legacy)
    }

    @Test(arguments: [0.0, 0.8, 1.0])
    func seoulSceneChange(strength: Double) async throws {
        let original = try #require(FilterEngine.loadLooks().first { $0.id == FilterLook.seoulID })
        var scene = original
        scene.sceneEdition = .fiveCities
        var spec = TestClip.Spec()
        spec.flat = 70
        spec.flashRange = 10..<20
        spec.seconds = 1
        spec.audio = false
        spec.metadata = false
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let engine = FilterEngine()
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let frame = try await generator.image(at: CMTime(value: 6, timescale: 30)).image
        let data = try #require(UIImage(cgImage: frame).pngData())
        let loaded = await engine.load(data)
        let photo = try #require(loaded)
        func still(_ look: FilterLook) async throws -> SIMD3<Double> {
            let preview = await engine.preview(photo, look: look, intensity: strength, usesFaces: false)
            let pixels = try #require(preview?.cgImage)
            return try ciMean(CIImage(cgImage: pixels), x: 0.2, width: 0.6)
        }
        let a = try await still(scene)
        let old = try await still(original)
        let file = try await engine.export(photo, look: scene, intensity: strength, usesFaces: false)
        defer { try? FileManager.default.removeItem(at: file) }
        let decoded = try #require(CIImage(contentsOf: file))
        let b = try ciMean(decoded, x: 0.2, width: 0.6)
        let movie = try await VideoFilter.export(url, look: scene, intensity: strength, usesFaces: false)
        defer { if !movie.isOriginal { try? FileManager.default.removeItem(at: movie.url) } }
        #expect(movie.isOriginal == (strength == 0))
        func sample(_ look: FilterLook, _ times: [Double]) async throws -> [SIMD3<Double>] {
            let preview = try await VideoFilter.previewComposition(url, look: look, intensity: strength, usesFaces: false)
            var samples = [SIMD3<Double>]()
            for time in times {
                samples.append(try await linearMean(url, composition: preview, at: time, x: 0.2, width: 0.6))
            }
            return samples
        }
        let frames = try await sample(scene, [0.2, 0.5, 0.8])
        let legacy = try await sample(original, [0.2])
        let saved = try await linearMean(movie.url, composition: nil, at: 0.2, x: 0.2, width: 0.6)
        let photoDelta = distance(a, old), movieDelta = distance(frames[0], legacy[0])
        #expect(strength == 0 ? photoDelta < 0.1 : photoDelta > 1)
        #expect(strength == 0 ? movieDelta < 0.1 : movieDelta > 1)
        #expect(distance(a, b) < 12)
        #expect(distance(a, frames[0]) < 12)
        #expect(distance(frames[0], saved) < 12)
        #expect(distance(frames[0], frames[1]) > 100)
        #expect(distance(frames[0], frames[2]) < 2)
    }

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

/// Same-device test inputs only. Never searches Photos, writes attachments or reports URLs.
enum SavedLookComparison {
    enum Mismatch: Error { case geometry, timing, decode }
    struct Difference {
        let mean: Double
        let p95: Int
        let maximum: Int
    }

    static func photo(_ lhs: URL, _ rhs: URL) throws -> Difference {
        guard let a = CIImage(contentsOf: lhs, options: [.applyOrientationProperty: true]),
              let b = CIImage(contentsOf: rhs, options: [.applyOrientationProperty: true]) else { throw Mismatch.decode }
        return try compare(a, b)
    }

    /// Match exact presentation times, never the nearest keyframe. Includes orientation before comparison.
    static func movies(_ lhs: URL, _ rhs: URL, times: [CMTime]) async throws -> [Difference] {
        guard !times.isEmpty else { throw Mismatch.timing }
        func generator(_ url: URL) -> AVAssetImageGenerator {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            g.appliesPreferredTrackTransform = true
            g.requestedTimeToleranceBefore = .zero
            g.requestedTimeToleranceAfter = .zero
            g.dynamicRangePolicy = .matchSource
            return g
        }
        let left = generator(lhs), right = generator(rhs)
        var results = [Difference]()
        for time in times {
            try Task.checkCancellation()
            let a = try await left.image(at: time)
            let b = try await right.image(at: time)
            guard time.isNumeric, a.actualTime == time, b.actualTime == time else { throw Mismatch.timing }
            results.append(try compare(CIImage(cgImage: a.image), CIImage(cgImage: b.image)))
        }
        return results
    }

    /// Display P3, 8-bit absolute channel error. A bounded grid keeps memory independent of sensor resolution.
    static func compare(_ a: CIImage, _ b: CIImage) throws -> Difference {
        let size = a.extent.size
        guard size == b.extent.size, !a.extent.isInfinite, !a.extent.isEmpty,
              let space = CGColorSpace(name: CGColorSpace.displayP3) else { throw Mismatch.geometry }
        let scale = min(1, 640 / max(size.width, size.height))
        let width = Int(size.width * scale), height = Int(size.height * scale)
        guard width > 0, height > 0 else { throw Mismatch.geometry }
        let context = CIContext(options: [.cacheIntermediates: false])
        func pixels(_ image: CIImage) throws -> [UInt8] {
            let upright = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
            let reduced = upright.transformed(by: .init(scaleX: scale, y: scale))
            guard let cg = context.createCGImage(reduced, from: CGRect(x: 0, y: 0, width: width, height: height),
                                                 format: .RGBA8, colorSpace: space),
                  let data = cg.dataProvider?.data, let base = CFDataGetBytePtr(data),
                  cg.bitsPerPixel == 32, cg.bytesPerRow >= width * 4,
                  CFDataGetLength(data) >= cg.bytesPerRow * height else { throw Mismatch.decode }
            return withExtendedLifetime(data) {
                var values = [UInt8]()
                values.reserveCapacity(width * height * 3)
                for row in 0..<height {
                    let start = base + row * cg.bytesPerRow
                    for x in 0..<width {
                        values.append(start[x*4])
                        values.append(start[x*4+1])
                        values.append(start[x*4+2])
                    }
                }
                return values
            }
        }
        let x = try pixels(a), y = try pixels(b)
        var counts = [Int](repeating: 0, count: 256)
        var sum = 0, peak = 0
        for i in x.indices {
            let difference = abs(Int(x[i]) - Int(y[i]))
            counts[difference] += 1
            sum += difference
            peak = max(peak, difference)
        }
        var rank = (x.count * 95 + 99) / 100
        for (value, count) in counts.enumerated() {
            rank -= count
            if rank <= 0 { return Difference(mean: Double(sum) / Double(x.count), p95: value, maximum: peak) }
        }
        throw Mismatch.decode
    }
}

struct SavedLookComparisonTests {
    @Test func alignedAndChangedOutputs() async throws {
        let url = try await TestClip.make()
        defer { ExportFiles.discard(url) }
        let times = [0, 15, 30].map { CMTime(value: Int64($0), timescale: 30) }
        let identical = try await SavedLookComparison.movies(url, url, times: times)
        #expect(identical.count == 3 && identical.allSatisfy { $0.maximum == 0 })
        let frame = try await AVAssetImageGenerator(asset: AVURLAsset(url: url)).image(at: .zero).image
        let engine = FilterEngine()
        let data = try #require(UIImage(cgImage: frame).pngData())
        let loaded = await engine.load(data)
        let photo = try #require(loaded)
        var look = try #require(FilterEngine.loadLooks().first { $0.id == FilterLook.seoulID })
        look.sceneEdition = .fiveCities
        let a = try await engine.export(photo, look: plainLook, intensity: 0, usesFaces: false)
        defer { ExportFiles.discard(a) }
        let b = try await engine.export(photo, look: look, intensity: 0.8, usesFaces: false)
        defer { ExportFiles.discard(b) }
        let same = try SavedLookComparison.photo(a, a)
        let changed = try SavedLookComparison.photo(a, b)
        #expect(same.maximum == 0 && changed.mean > 0 && changed.p95 > 0)
        let image = CIImage(cgImage: frame)
        #expect(throws: SavedLookComparison.Mismatch.self) {
            try SavedLookComparison.compare(image, image.cropped(to: CGRect(x: 0, y: 0, width: 8, height: 8)))
        }
    }
}
