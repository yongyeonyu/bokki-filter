@preconcurrency import AVFoundation
import CoreImage
import Foundation
import Testing
import UIKit
@testable import BOKKIFilter

/// Blur on a movie (대표 2026-11-25): the kinds a movie takes, the people found in a frame, the preview and the saved file.
@MainActor
struct VideoBlurTests {
    private static let canvas = CGRect(x: 0, y: 0, width: 240, height: 160)
    private static let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    private static var squares: CIImage {
        let board = CIFilter(name: "CICheckerboardGenerator", parameters: [
            "inputCenter": CIVector(x: 0, y: 0), "inputColor0": CIColor.white, "inputColor1": CIColor.black,
            "inputWidth": 6, "inputSharpness": 1,
        ])?.outputImage ?? CIImage(color: .black)
        return board.cropped(to: canvas)
    }

    /// The mean red of the whole picture, 0…255.
    private static func meanRed(_ image: CIImage) -> Double {
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var data = [UInt8](repeating: 0, count: width * height * 4)
        context.render(image, toBitmap: &data, rowBytes: width * 4, bounds: image.extent, format: .RGBA8, colorSpace: nil)
        var sum = 0.0
        for i in stride(from: 0, to: data.count, by: 4) { sum += Double(data[i]) }
        return sum / Double(width * height)
    }

    /// The mean difference of the red channel of two pictures over the canvas, 0…255.
    private static func apart(_ a: CIImage, _ b: CIImage) -> Double {
        let width = Int(canvas.width), height = Int(canvas.height)
        func bytes(_ image: CIImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: width * height * 4)
            context.render(image, toBitmap: &data, rowBytes: width * 4, bounds: canvas, format: .RGBA8, colorSpace: nil)
            return data
        }
        let pa = bytes(a), pb = bytes(b)
        var sum = 0.0
        for i in stride(from: 0, to: pa.count, by: 4) { sum += abs(Double(pa[i]) - Double(pb[i])) }
        return sum / Double(width * height)
    }

    /// How far apart two frames are, 0…255: the mean difference of their pixels on a small grid.
    private static func difference(_ a: CGImage, _ b: CGImage) -> Double {
        func small(_ image: CGImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: 64 * 36 * 4)
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            let drawn = data.withUnsafeMutableBytes { raw -> Bool in
                guard let ctx = CGContext(data: raw.baseAddress, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 256, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: 64, height: 36))
                return true
            }
            return drawn ? data : []
        }
        let pa = small(a), pb = small(b)
        guard !pa.isEmpty, pa.count == pb.count else { return 0 }
        var sum = 0.0
        for i in 0..<pa.count where i % 4 != 3 { sum += abs(Double(pa[i]) - Double(pb[i])) }
        return sum / Double(pa.count / 4 * 3)
    }

    private func frame(_ url: URL, composition: AVVideoComposition? = nil, at seconds: Double = 0.5) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
    }

    @Test func aMovieTakesTheCheapKindsOnly() {
        #expect(BlurKind.videoKinds == [.gaussian, .motion, .zoom, .box, .hexagon, .pixel])
        for expensive in [BlurKind.bokeh, .disc, .crystallize] { #expect(!expensive.isForVideo, "\(expensive.title)") }
        let photo = LayerBlur(selected: PartBlur(kind: .bokeh, strength: 0.5), rest: PartBlur(kind: .crystallize, strength: 0.7),
                              separatesPeople: true)
        let video = photo.forVideo
        #expect(video.selected?.kind == .gaussian && video.rest?.kind == .gaussian, "a kind a movie does not take reads as Gaussian")
        #expect(video.selected?.strength == 0.5 && video.rest?.strength == 0.7 && video.separatesPeople)
        let kept = LayerBlur(selected: nil, rest: PartBlur(kind: .zoom, strength: 1, angle: 40)).forVideo
        #expect(kept.rest == PartBlur(kind: .zoom, strength: 1, angle: 40))
    }

    @Test func aSavedBlurWithoutTheNewKeysStillReads() throws {
        let old = #"{"rest":{"kind":"box","strength":0.3}}"#
        let blur = try JSONDecoder().decode(LayerBlur.self, from: Data(old.utf8))
        #expect(blur.rest == PartBlur(kind: .box, strength: 0.3, angle: 0))
        #expect(blur.selected == nil && !blur.separatesPeople)
        let round = try JSONDecoder().decode(LayerBlur.self, from: JSONEncoder().encode(
            LayerBlur(selected: PartBlur(kind: .motion, strength: 0.8, angle: 33), rest: nil, separatesPeople: true)))
        #expect(round.selected?.angle == 33 && round.separatesPeople)
    }

    @Test func separatingPeopleChangesTheKey() {
        var a = LayerBlur.default, b = LayerBlur.default
        b.separatesPeople = true
        #expect(a.key != b.key)
        a.separatesPeople = true
        #expect(a.key == b.key)
    }

    @Test func theSharedBlurDrawsWhatIsSetNow() {
        let box = VideoBlur()
        let before = Self.meanRed(box.apply(to: Self.squares, canvas: Self.canvas))
        #expect(before == Self.meanRed(Self.squares), "nothing set: the frame as it came")
        box.layers = LayerBlur(selected: nil, rest: PartBlur(kind: .gaussian, strength: 1)).forVideo
        let blurred = box.apply(to: Self.squares, canvas: Self.canvas)
        #expect(blurred.extent == Self.canvas)
        let grey = Self.meanRed(blurred)
        #expect(abs(grey - Self.meanRed(Self.squares)) < 6, "a blur keeps the average light")
        box.layers = nil
        #expect(Self.meanRed(box.apply(to: Self.squares, canvas: Self.canvas)) == before, "taken away, the frame is as it came again")
    }

    @Test func aStoredFrameIsTurnedUprightAsTheTrackSays() {
        // A phone's portrait movie: stored 240 x 160, shown 160 x 240, a quarter turn clockwise.
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 160, ty: 0)
        let turn = VideoBlur.uprightTurn(portrait)
        let turned = Self.canvas.applying(turn)
        // The stored top left (Core Image counts from the bottom) is seen at the top right.
        let corner = CGPoint(x: 0, y: Self.canvas.height).applying(turn)
        #expect(turned.size == CGSize(width: 160, height: 240))
        #expect(corner == CGPoint(x: turned.maxX, y: turned.maxY))
        #expect(VideoBlur.uprightTurn(.identity).isIdentity)
        #expect(VideoBlur.uprightTurn(CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 240, ty: 160))
                == CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0))
        #expect(VideoBlur.uprightTurn(CGAffineTransform(rotationAngle: 0.4)).isIdentity, "only quarter turns")
    }

    @Test func aTurnedMovieIsBlurredTheWayItIsSeen() {
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 160, ty: 0)
        let blur = LayerBlur(selected: nil, rest: PartBlur(kind: .motion, strength: 1, angle: 0))
        let matte = PersonMatte(quality: .fast)
        var seen = CGRect.null
        let out = VideoBlur.upright(Self.squares, turned: portrait) { frame in
            seen = frame.extent
            return VideoBlur.draw(blur, on: frame, canvas: frame.extent, matte: matte)
        }
        #expect(seen == CGRect(x: 0, y: 0, width: Self.canvas.height, height: Self.canvas.width), "drawn on upright")
        #expect(out.extent == Self.canvas, "it comes back as the file stores it")
        // Sideways on the screen is up and down in the stored frame.
        let along = BlurKind.motion.apply(to: Self.squares, strength: 1, angle: 90, canvas: Self.canvas)
        let across = BlurKind.motion.apply(to: Self.squares, strength: 1, angle: 0, canvas: Self.canvas)
        #expect(Self.apart(out, along) < 1)
        #expect(Self.apart(out, across) > 2)
    }

    @Test func framesWithoutAMatteAreSaid() {
        #expect(PersonMatte.warning(failedFrames: 0) == nil)
        #expect(PersonMatte.warning(failedFrames: 1) == "People could not be separated in 1 frame.")
        #expect(PersonMatte.warning(failedFrames: 12) == "People could not be separated in 12 frames.")
    }

    /// Vision's person model does not run reliably in the simulator ("E5RT is not supported"): the people are checked on a device.
    private static let onDevice: Bool = {
        #if targetEnvironment(simulator)
        false
        #else
        true
        #endif
    }()

    @Test(.enabled(if: VideoBlurTests.onDevice)) func thePeopleInTheSamplePhotoAreFoundAndTheRestIsNot() throws {
        let url = try #require(EditorModel.sampleURLs().first { $0.lastPathComponent.hasPrefix("sample-photo") })
        let photo = try #require(CIImage(contentsOf: url, options: [.applyOrientationProperty: true]))
        let canvas = photo.extent
        let matte = try #require(PersonMatte(quality: .balanced).matte(for: photo, canvas: canvas))
        #expect(matte.extent == canvas)
        let share = Self.meanRed(matte) / 255
        #expect(share > 0.03 && share < 0.8, "the person takes some of the frame, not all and not none (\(share))")
    }

    @Test func aFrameWithNoPersonKeepsNothing() throws {
        // Where Vision cannot run the matte is nil, which keeps nothing as well.
        let flat = CIImage(color: CIColor(red: 0.4, green: 0.5, blue: 0.6)).cropped(to: Self.canvas)
        let matte = PersonMatte(quality: .fast).matte(for: flat, canvas: Self.canvas)
        let share = matte.map { Self.meanRed($0) / 255 } ?? 0
        #expect(share < 0.05, "no one there: nothing is kept sharp (\(share))")
    }

    @Test func aPreviewFrameFollowsTheBlurSetOnTheScreen() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let box = VideoBlur()
        let composition = try await VideoFilter.previewComposition(url, look: plainLook, blur: box)
        let clear = try await frame(url, composition: composition)
        box.layers = LayerBlur(selected: nil, rest: PartBlur(kind: .box, strength: 1)).forVideo
        let blurred = try await frame(url, composition: composition)
        #expect(Self.difference(clear, blurred) > 1, "the same composition draws the new blur")
        box.layers = nil
        let again = try await frame(url, composition: composition)
        #expect(Self.difference(clear, again) < 0.5, "and the clear frame when it is taken away")
    }

    @Test func aSavedMovieCarriesTheBlur() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 1
        spec.audio = false
        let url = try await TestClip.make(spec)
        defer { try? FileManager.default.removeItem(at: url) }
        let blur = LayerBlur(selected: nil, rest: PartBlur(kind: .box, strength: 1))
        let blurred = try await VideoFilter.export(url, look: plainLook, blur: blur)
        defer { try? FileManager.default.removeItem(at: blurred.url) }
        #expect(!blurred.isOriginal, "a blur is a change: the source file does not come back")
        let none = try await VideoFilter.export(url, look: plainLook, forceReencode: true)
        defer { try? FileManager.default.removeItem(at: none.url) }
        let a = try await frame(blurred.url), b = try await frame(none.url)
        #expect(Self.difference(a, b) > 1, "the saved frames are blurred")
        let untouched = try await VideoFilter.export(url, look: plainLook, blur: LayerBlur(selected: nil, rest: nil))
        #expect(untouched.isOriginal, "a blur that is off changes nothing")
    }
}
