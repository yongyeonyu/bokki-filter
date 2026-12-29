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
        try await compareOutputs(look, city: city, strength: strength)
    }

    @Test @MainActor func filmTextureAndFormulaIndicators() throws {
        let texture = LightEffects.filmTexture
        #expect(texture.dust > 0)
        #expect(texture.scratches == 0)
        #expect(texture.hairs == 0)
        #expect(!plainLook.usesColorFormula)
        let kyoto = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-kyoto_film" })
        #expect(kyoto.usesColorFormula)
        #expect(kyoto.stationLabel.contains("Film, Algorithmic color"))
        #expect(UIImage(systemName: "function") != nil)
    }

    /// Make review sheets from the same capture, exposure and intensity across the twelve new looks.
    @Test @MainActor func formulaPhotoProofs() async throws {
        let looks = Array(EditorModel.formulaLooks(from: FilterEngine.loadLooks()).prefix(12))
        try #require(looks.count == 12)
        let engine = FilterEngine()
        for sample in ["sample-photo", "sample-night"] {
            let url = try #require(Bundle.main.url(forResource: sample, withExtension: "heic"))
            let data = try Data(contentsOf: url)
            let loaded = await engine.load(data)
            let photo = try #require(loaded)
            var cells: [UIImage] = []
            for look in looks {
                let preview = await engine.preview(photo, look: look, intensity: 0.8, usesFaces: false, side: 480)
                cells.append(try #require(preview))
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let sheet = UIGraphicsImageRenderer(size: CGSize(width: 1296, height: 1290), format: format).image { context in
                UIColor.white.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 1296, height: 1290))
                for (index, image) in cells.enumerated() {
                    let box = CGRect(x: 324 * (index % 4) + 8, y: 430 * (index / 4) + 8, width: 308, height: 382)
                    let size = image.size
                    let scale = max(box.width / size.width, box.height / size.height)
                    let w = size.width * scale, h = size.height * scale
                    context.cgContext.saveGState()
                    context.cgContext.clip(to: box)
                    image.draw(in: CGRect(x: box.midX - w / 2, y: box.midY - h / 2, width: w, height: h))
                    context.cgContext.restoreGState()
                    (looks[index].name as NSString).draw(at: CGPoint(x: box.minX, y: box.maxY + 6),
                        withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: UIColor.black])
                }
            }
            Attachment.record(Array(try #require(sheet.jpegData(compressionQuality: 0.94))), named: "FX1228-\(sample).jpg")
        }
    }

    /// Decode actual QR frames. The patches here measure the look in sRGB after input conversion.
    @Test @MainActor func formulaIntensityKeepsTheOriginalAtZero() async throws {
        let looks = Array(EditorModel.formulaLooks(from: FilterEngine.loadLooks()).prefix(12))
        try #require(looks.count == 12)
        let patches: [SIMD3<Double>] = [SIMD3(180, 125, 92), SIMD3(12, 22, 50), SIMD3(20, 170, 220)]
        var rows = ["payload,input_r,input_g,input_b,output_r,output_g,output_b"]
        for look in looks {
            for level in [0, 8, 10] {
                var spec = TestClip.Spec()
                spec.metadata = false
                spec.audio = false
                spec.noise = 0
                spec.seconds = 1
                spec.fps = 10
                spec.slateQR = "BOKKI:1:P3:M:\(level):\(look.id)"
                let clip = try await TestClip.make(spec)
                defer { ExportFiles.discard(clip) }
                let decoded = await OsmoSlate.read(clip, start: .zero)
                let card = try #require(decoded)
                try #require(card.payload == spec.slateQR)
                let recipe = try #require(CameraLUTRecipe.recipe(forIdentifier: card.city))
                for patch in patches {
                    let rgb = patch / 255.0
                    let output = recipe.evaluate(sRGB: rgb, amount: Double(card.strength) / 10)
                    #expect(output.x.isFinite && output.y.isFinite && output.z.isFinite)
                    if level == 0 { #expect(distance(output, rgb) < 0.001) }
                    let values = [patch.x, patch.y, patch.z, output.x * 255, output.y * 255, output.z * 255]
                    rows.append(card.payload + "," + values.map { String($0) }.joined(separator: ","))
                }
            }
        }
        Attachment.record(Array(rows.joined(separator: "\n").utf8), named: "FX1228-QR.csv")
    }

    @Test @MainActor func retroSymbols() throws {
        let looks = FilterEngine.loadLooks().filter { FilterRetroBadge($0.id) != nil }
        let badges = looks.compactMap { FilterRetroBadge($0.id) }
        for look in looks {
            let cube = try #require(look.cube)
            #expect(cube.descriptor.identifier == look.id)
            #expect(CameraLUTFinish.finish(forIdentifier: look.id) != nil)
        }
        #expect(badges.filter { $0 == .film }.count == 12)
        #expect(badges.filter { $0 == .digi }.count == 4)
        for badge in badges {
            #expect(badge.rawValue == (badge == .film ? "Film" : "Digi"))
            #expect(badge.spoken == (badge == .film ? "Film" : "Digital camera"))
        }
        #expect(FilterRetroBadge("user-porto_film") == nil)
    }

    @Test(arguments: ["porto_film", "manila_digicam"], [0.0, 1.0])
    func retroRoundTrip(city: String, strength: Double) async throws {
        let look = try #require(FilterEngine.loadLooks().first { $0.id == "shotguide-" + city })
        try await compareOutputs(look, city: city, strength: strength)
    }

    private func compareOutputs(_ look: FilterLook, city: String, strength: Double) async throws {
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

/// Chart 34 style 33³ sRGB `.cube` import, reload, SDR photo/video round-trip, D-Log separation and HDR metadata preservation.
@Suite(.serialized)
struct ChartLUTVideoTests {
    private static func makeWarmChartCube(size: Int = 33, redShift: Double = 0.18, blueShift: Double = -0.15) -> String {
        var lines: [String] = []
        lines.reserveCapacity(size * size * size + 12)
        lines.append("# BOKKI Photo Look v1")
        lines.append("# Purpose: creative look / photo pair")
        lines.append("# Input: sRGB · BOKKI Filter / normalized full-range code values")
        lines.append("# Output: sRGB / normalized full range")
        lines.append("# Grid: \(size) / RGB red fastest")
        lines.append("# Log conversion embedded: no")
        lines.append("# Order: sRGB input -> creative look")
        lines.append("TITLE \"BOKKI Photo Look v1\"")
        lines.append("LUT_3D_SIZE \(size)")
        lines.append("DOMAIN_MIN 0 0 0")
        lines.append("DOMAIN_MAX 1 1 1")
        let denom = Double(size - 1)
        for b in 0..<size {
            let bv = min(max(Double(b) / denom + blueShift, 0), 1)
            for g in 0..<size {
                let gv = Double(g) / denom
                for r in 0..<size {
                    let rv = min(max(Double(r) / denom + redShift, 0), 1)
                    lines.append(String(format: "%.6f %.6f %.6f", rv, gv, bv))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private func withIsolatedLook(_ body: (FilterLook) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("chart-lut-video-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let suite = "bokki.filter.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedBase = UserLooks.baseDirectory, savedDefaults = UserLooks.defaults
        UserLooks.baseDirectory = root
        UserLooks.defaults = defaults
        defer {
            UserLooks.baseDirectory = savedBase
            UserLooks.defaults = savedDefaults
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let cubeURL = root.appendingPathComponent("chart-warm.cube")
        try Self.makeWarmChartCube().write(to: cubeURL, atomically: true, encoding: .utf8)
        let imported = try UserLooks.importCube(from: cubeURL)
        let reloaded = try #require(UserLooks.loadImported().first { $0.id == imported.id })
        try await body(reloaded)
    }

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

    private func ciMean(_ image: CIImage, x: Double, width: Double) -> SIMD3<Double> {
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

    private func distance(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double {
        let d = a - b
        return (d * d).sum().squareRoot()
    }

    @Test func importedChartSRGBCubePhotoAndSDRVideoRoundTrip() async throws {
        try await withIsolatedLook { look in
            var spec = TestClip.Spec()
            spec.seconds = 1
            spec.audio = true
            spec.noise = 0
            let url = try await TestClip.make(spec)
            defer { try? FileManager.default.removeItem(at: url) }
            let before = try await ClipFacts.read(url)

            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            let frame = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image
            let png = try #require(UIImage(cgImage: frame).pngData())
            let engine = FilterEngine()
            let loaded = await engine.load(png)
            let photo = try #require(loaded)

            // Strength 0: video stays original, photo/video preview & saved match.
            let still0 = try #require(await engine.preview(photo, look: look, intensity: 0, usesFaces: false)?.cgImage)
            let photoOut0 = try await engine.export(photo, look: look, intensity: 0, usesFaces: false)
            defer { ExportFiles.discard(photoOut0) }
            let decoded0 = try #require(CIImage(contentsOf: photoOut0))
            let preview0 = try await VideoFilter.previewComposition(url, look: look, intensity: 0, usesFaces: false)
            let videoOut0 = try await VideoFilter.export(url, look: look, intensity: 0, usesFaces: false)
            defer { if !videoOut0.isOriginal { ExportFiles.discard(videoOut0.url) } }
            #expect(videoOut0.isOriginal)

            // Strength 10 (1.0): applied consistently across photo & SDR video with intact timing and audio.
            let still1 = try #require(await engine.preview(photo, look: look, intensity: 1, usesFaces: false)?.cgImage)
            let photoOut1 = try await engine.export(photo, look: look, intensity: 1, usesFaces: false)
            defer { ExportFiles.discard(photoOut1) }
            let decoded1 = try #require(CIImage(contentsOf: photoOut1))
            let preview1 = try await VideoFilter.previewComposition(url, look: look, intensity: 1, usesFaces: false)
            let videoOut1 = try await VideoFilter.export(url, look: look, intensity: 1, usesFaces: false)
            defer { if !videoOut1.isOriginal { ExportFiles.discard(videoOut1.url) } }
            #expect(!videoOut1.isOriginal)

            for x in [0.15, 0.45, 0.75] {
                let p0 = ciMean(CIImage(cgImage: still0), x: x, width: 0.08)
                let f0 = ciMean(decoded0, x: x, width: 0.08)
                let vp0 = try await linearMean(url, composition: preview0, x: x, width: 0.08)
                let vf0 = try await linearMean(videoOut0.url, composition: nil, x: x, width: 0.08)
                #expect(distance(p0, f0) < 12, "strength 0 photo \(x): \(p0) / \(f0)")
                #expect(distance(vp0, vf0) < 12, "strength 0 video \(x): \(vp0) / \(vf0)")

                let p1 = ciMean(CIImage(cgImage: still1), x: x, width: 0.08)
                let f1 = ciMean(decoded1, x: x, width: 0.08)
                let vp1 = try await linearMean(url, composition: preview1, x: x, width: 0.08)
                let vf1 = try await linearMean(videoOut1.url, composition: nil, x: x, width: 0.08)
                #expect(distance(p1, f1) < 12, "strength 10 photo \(x): \(p1) / \(f1)")
                #expect(distance(vp1, vf1) < 12, "strength 10 video \(x): \(vp1) / \(vf1)")
                #expect(distance(p1, vp1) < 12, "strength 10 cross \(x): \(p1) / \(vp1)")
                #expect(distance(vf0, vf1) > 5, "strength 10 must visibly shift SDR color at \(x): \(vf0) / \(vf1)")
            }

            let after = try await ClipFacts.read(videoOut1.url)
            #expect(after.size == before.size)
            #expect(after.frames == before.frames)
            #expect(after.times == before.times)
            #expect(after.audioTracks == before.audioTracks)
            #expect(!after.audioBytes.isEmpty && after.audioBytes == before.audioBytes)
        }
    }

    @Test @MainActor func importedChartSRGBCubeDLogAndHDRPaths() async throws {
        try await withIsolatedLook { look in
            // 1. D-Log conversion stays off for plain SDR + imported sRGB cube, and explicit D-Log differs clearly.
            var sdrSpec = TestClip.Spec()
            sdrSpec.seconds = 1
            sdrSpec.audio = false
            sdrSpec.noise = 0
            let sdrURL = try await TestClip.make(sdrSpec)
            defer { try? FileManager.default.removeItem(at: sdrURL) }

            let defaults = try #require(UserDefaults(suiteName: "chart-dlog-\(UUID().uuidString)"))
            let model = EditorModel(defaults: defaults)
            model.looks = FilterEngine.loadLooks() + [look]
            #expect(await model.open(video: sdrURL) == .opened)
            defer { model.closeVideo() }
            model.selected = look.id
            #expect(model.convertsLog == false)
            #expect(model.logConversion == nil)

            let plain = try await VideoFilter.export(sdrURL, look: look, intensity: 1, usesFaces: false, conversion: nil)
            defer { if !plain.isOriginal { ExportFiles.discard(plain.url) } }
            let withDLog = try await VideoFilter.export(sdrURL, look: look, intensity: 1, usesFaces: false,
                                                        conversion: try #require(DLogConversion.action6))
            defer { if !withDLog.isOriginal { ExportFiles.discard(withDLog.url) } }
            let plainMid = try await linearMean(plain.url, composition: nil, x: 0.45, width: 0.1)
            let dlogMid = try await linearMean(withDLog.url, composition: nil, x: 0.45, width: 0.1)
            #expect(distance(plainMid, dlogMid) > 10, "plain sRGB cube vs explicit D-Log must differ: \(plainMid) / \(dlogMid)")

            // 2. HDR (HLG 10-bit) export preserves 10-bit depth, frame count, transfer function and primaries.
            var hdrSpec = TestClip.Spec()
            hdrSpec.codec = .hevc
            hdrSpec.tenBit = true
            hdrSpec.hdr = true
            hdrSpec.audio = false
            hdrSpec.seconds = 1
            hdrSpec.noise = 0
            let hdrURL = try await TestClip.make(hdrSpec)
            defer { try? FileManager.default.removeItem(at: hdrURL) }
            let hdrBefore = try await ClipFacts.read(hdrURL)
            let hdrOut = try await VideoFilter.export(hdrURL, look: look, intensity: 1, usesFaces: false)
            defer { if !hdrOut.isOriginal { ExportFiles.discard(hdrOut.url) } }
            let hdrAfter = try await ClipFacts.read(hdrOut.url)
            #expect(hdrAfter.bitDepth == 10)
            #expect(hdrAfter.frames == hdrBefore.frames)
            let transfer = kCMFormatDescriptionExtension_TransferFunction as String
            let primaries = kCMFormatDescriptionExtension_ColorPrimaries as String
            #expect(hdrAfter.extensions[transfer] as? String == hdrBefore.extensions[transfer] as? String)
            #expect(hdrAfter.extensions[primaries] as? String == hdrBefore.extensions[primaries] as? String)
        }
    }

    @Test @MainActor func openingAVideoPopulatesFirstFrameThumbnailsAndOriginal() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        spec.noise = 0
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }

        let defaults = try #require(UserDefaults(suiteName: "video-thumbs-\(UUID().uuidString)"))
        let model = EditorModel(defaults: defaults)
        model.looks = FilterEngine.loadLooks()
        #expect(await model.open(video: url) == .opened)
        defer { model.closeVideo() }

        #expect(model.original != nil)
        #expect(model.photo?.isPoster == true)
        let plainThumb = try #require(model.thumbnails[plainLook.id])
        #expect(max(plainThumb.size.width, plainThumb.size.height) > 0)
        #expect(max(plainThumb.size.width, plainThumb.size.height) <= FilterEngine.thumbnailSide)

        let videoLooks = model.visibleLooks.filter { $0.cube != nil }
        #expect(videoLooks.count > 10)
        for city in videoLooks.prefix(8) {
            #expect(model.thumbnails[city.id] != nil, "missing first-frame thumbnail for \(city.id)")
        }
        let plainData = try #require(plainThumb.pngData())
        let seoulThumb = try #require(model.thumbnails[FilterLook.seoulID]?.pngData())
        #expect(seoulThumb != plainData, "graded look thumbnail should differ from plain first frame")
    }

    @Test @MainActor func strengthAndFacesSlidersUpdateVideoPreviewWithoutRebuildingComposition() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        spec.noise = 0
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }

        let defaults = try #require(UserDefaults(suiteName: "video-slider-\(UUID().uuidString)"))
        let model = EditorModel(defaults: defaults)
        model.looks = FilterEngine.loadLooks()
        #expect(await model.open(video: url) == .opened)
        defer { model.closeVideo() }

        let look = try #require(model.looks.first { $0.id == "shotguide-tokyo_street" && !$0.isPhotoOnly })
        model.selected = look.id
        model.usesFaces = false
        model.strength = 10
        await model.renderSelected()

        let initialKey = try #require(model.shownComposition)
        let initialComposition = try #require(model.compositions[initialKey])
        let initialID = ObjectIdentifier(initialComposition)
        let fullGrade = try await linearMean(url, composition: initialComposition, x: 0.2, width: 0.6)

        model.strength = 4
        await model.renderSelected()
        #expect(model.shownComposition == initialKey)
        #expect(model.compositions[initialKey].map(ObjectIdentifier.init) == initialID,
                "changing filter strength must reuse the active AVVideoComposition without rebuilding")
        let partialGrade = try await linearMean(url, composition: initialComposition, x: 0.2, width: 0.6)

        model.usesFaces = true
        await model.renderSelected()
        #expect(model.shownComposition == initialKey)
        #expect(model.compositions[initialKey].map(ObjectIdentifier.init) == initialID,
                "toggling usesFaces must reuse the active AVVideoComposition without rebuilding")

        model.strength = 0
        await model.renderSelected()
        #expect(model.shownComposition == initialKey)
        #expect(model.compositions[initialKey].map(ObjectIdentifier.init) == initialID)
        let zeroGrade = try await linearMean(url, composition: initialComposition, x: 0.2, width: 0.6)

        let plain = try await VideoFilter.previewComposition(url, look: plainLook)
        let ungraded = try await linearMean(url, composition: plain, x: 0.2, width: 0.6)

        #expect(distance(zeroGrade, ungraded) < 1.5, "strength 0 must render ungraded frame through live controls")
        #expect(distance(fullGrade, zeroGrade) > 8, "strength 10 must visibly grade the frame")
        #expect(distance(partialGrade, zeroGrade) > 2 && distance(partialGrade, fullGrade) > 2,
                "strength 4 must render intermediate grade on the same cached composition")
    }
}
