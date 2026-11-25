import CameraLUTRender
import CoreImage
import Foundation
import ImageIO
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import BOKKIFilter

/// The photo engine on the awkward pictures: transparency, every orientation, greyscale and CMYK, skin protection after a gain,
/// and the pass-through decisions.
struct PhotoReviewEngineTests {
    private let engine = FilterEngine()
    private var city: FilterLook { FilterEngine.loadLooks()[1] }
    private var original: FilterLook { FilterEngine.loadLooks()[0] }

    // MARK: Fixtures

    private static func encode(_ image: CGImage, as type: UTType, properties: [CFString: Any] = [:]) throws -> Data {
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    /// A PNG whose left half is opaque red and whose right half is fully transparent.
    private static func halfTransparentPNG(width: Int = 64, height: Int = 32) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        return try encode(try #require(context.makeImage()), as: .png)
    }

    private static func flatJPEG(grey: CGFloat, width: Int = 160, height: Int = 120) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(srgbRed: grey, green: grey, blue: grey, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try encode(try #require(context.makeImage()), as: .jpeg)
    }

    /// The 8-bit sRGB colour of an image at a fraction of it (0,0 top left), with alpha.
    private static func pixel(_ image: UIImage?, x fx: Double, y fy: Double) throws -> (r: Int, g: Int, b: Int, a: Int) {
        let cg = try #require(image?.cgImage)
        let context = try #require(CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        let base = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        let x = min(cg.width - 1, Int(fx * Double(cg.width))), y = min(cg.height - 1, Int(fy * Double(cg.height)))
        let p = base + y * context.bytesPerRow + x * 4
        return (Int(p[0]), Int(p[1]), Int(p[2]), Int(p[3]))
    }

    // MARK: Warm-up

    @Test func aPhotoOpensAndTakesALookWhileTheKernelsAreStillCompiling() async throws {
        async let warm: Void = engine.warmUp()
        let photo = try #require(await engine.load(Self.flatJPEG(grey: 0.5)))
        let preview = await engine.preview(photo, look: city)
        #expect(preview != nil)
        await warm
    }

    // MARK: Transparency

    @Test func aTransparentPhotoIsShownOnWhiteLikeItIsSaved() async throws {
        let photo = try #require(await engine.load(Self.halfTransparentPNG()))
        for image in [await engine.preview(photo, look: original), await engine.thumbnail(photo, look: original),
                      await engine.preview(photo, look: city), await engine.thumbnail(photo, look: city)] {
            let clear = try Self.pixel(image, x: 0.9, y: 0.5)
            #expect(clear.a == 255, "the transparent half must not stay transparent: \(clear)")
            #expect(clear.r > 200 && clear.g > 200 && clear.b > 200, "the transparent half must be white: \(clear)")
        }
        let red = try Self.pixel(await engine.preview(photo, look: original), x: 0.1, y: 0.5)
        #expect(red.r > 200 && red.g < 60 && red.a == 255)
        // And the file written is the same picture: red left, white right.
        let url = try await engine.export(photo, look: original, maxLongEdge: 32)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        let right = try #require(output.color(atX: 0.9, y: 0.5))
        #expect(right.r > 200 && right.g > 200 && right.b > 200)
    }

    // MARK: Orientation

    @Test(arguments: 1...8)
    func everyOrientationLandsTheRedHalfWhereItBelongs(orientation: Int) async throws {
        var options = PhotoFixture.Options()
        options.orientation = orientation
        let data = try PhotoFixture.make(options)
        let photo = try #require(await engine.load(data))
        let swaps = orientation >= 5
        #expect(Int(photo.source.extent.width) == (swaps ? 32 : 64) && Int(photo.source.extent.height) == (swaps ? 64 : 32))
        // A resize forces a re-encode with no look in the way.
        let url = try await engine.export(photo, look: original, maxLongEdge: 32)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.orientation == 1)
        #expect(swaps ? (output.width == 16 && output.height == 32) : (output.width == 32 && output.height == 16))
        let first: (r: Int, g: Int, b: Int), second: (r: Int, g: Int, b: Int)
        if swaps {
            first = try #require(output.color(atX: 0.5, y: 0.1)); second = try #require(output.color(atX: 0.5, y: 0.9))
        } else {
            first = try #require(output.color(atX: 0.1, y: 0.5)); second = try #require(output.color(atX: 0.9, y: 0.5))
        }
        // The stored red half is first (left or top) for 1, 4, 5, 6 and second for 2, 3, 7, 8.
        let redFirst = [1, 4, 5, 6].contains(orientation)
        let red = redFirst ? first : second, blue = redFirst ? second : first
        #expect(red.r > 180 && red.b < 90, "orientation \(orientation): red half was \(red)")
        #expect(blue.b > 180 && blue.r < 90, "orientation \(orientation): blue half was \(blue)")
    }

    // MARK: Colour models

    @Test func aGreyscaleJPEGIsFilteredAndComesOutAsAPicture() async throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let data = try Self.encode(try #require(context.makeImage()), as: .jpeg)
        let photo = try #require(await engine.load(data), "a greyscale JPEG must open")
        let url = try await engine.export(photo, look: city)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.uti == "public.jpeg" && output.width == 64 && output.height == 48)
    }

    @Test func aCMYKJPEGIsFilteredAndComesOutAsAPicture() async throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceCMYK(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(CGColor(colorSpace: CGColorSpaceCreateDeviceCMYK(), components: [0.2, 0.5, 0.7, 0.1, 1])!)
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let data = try Self.encode(try #require(context.makeImage()), as: .jpeg)
        let photo = try #require(await engine.load(data), "a CMYK JPEG must open")
        let url = try await engine.export(photo, look: city)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.uti == "public.jpeg" && output.width == 64 && output.height == 48)
        let colour = try #require(output.color(atX: 0.5, y: 0.5))
        // Warm, mid-dark: red above blue, nothing black or white.
        #expect(colour.r > colour.b && colour.r > 40 && colour.r < 230)
    }

    @Test func aSixteenBitTIFFInDisplayP3GivesTenBitHEICInDisplayP3() async throws {
        let space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let both = CIImage(color: CIColor(red: 0.8, green: 0.3, blue: 0.2, colorSpace: space)!).cropped(to: CGRect(x: 0, y: 0, width: 48, height: 32))
        let cg = try #require(CIContext().createCGImage(both, from: both.extent, format: .RGBA16, colorSpace: space))
        let data = try Self.encode(cg, as: .tiff)
        let photo = try #require(await engine.load(data))
        #expect(photo.info.bitDepth == 16 && photo.info.isWideGamut)
        let url = try await engine.export(photo, look: city)
        defer { ExportFiles.discard(url) }
        let output = try #require(EncodedPhoto(Data(contentsOf: url)))
        #expect(output.uti == "public.heic" && output.depth == 10)
        #expect(output.properties[kCGImagePropertyProfileName as String] as? String == "Display P3")
    }

    // MARK: Pass-through

    @Test func strengthZeroPassesTheFileThroughUnlessACorrectionOrAMatchChangesIt() async throws {
        var options = PhotoFixture.Options()
        options.reference = PhotoFixture.sample
        let data = try PhotoFixture.make(options)
        let photo = try #require(await engine.load(data))
        let same = try await engine.export(photo, look: city, intensity: 0)
        defer { ExportFiles.discard(same) }
        #expect(try Data(contentsOf: same) == data)

        let corrected = try await engine.export(photo, look: city, intensity: 0, preCorrection: { $0 })
        defer { ExportFiles.discard(corrected) }
        let correctedFile = try #require(EncodedPhoto(Data(contentsOf: corrected)))
        #expect(try Data(contentsOf: corrected) != data)
        #expect(correctedFile.reference?.appliedToPixels == true)

        // A match gain alone changes the pixels but is no colour correction: the reference stays for later.
        let matched = try await engine.export(photo, look: original, match: ToneMatch.Adjustment(gains: SIMD3(0.7, 1, 1)))
        defer { ExportFiles.discard(matched) }
        let matchedFile = try #require(EncodedPhoto(Data(contentsOf: matched)))
        #expect(try Data(contentsOf: matched) != data)
        #expect(matchedFile.reference?.appliedToPixels == false)
        #expect(matchedFile.xmpCustom == "kept-value")
        // The match leaves a near-identity gain as a pass-through.
        let tiny = try await engine.export(photo, look: original, match: ToneMatch.Adjustment(gains: SIMD3(1, 1, 1 + 1e-9)))
        defer { ExportFiles.discard(tiny) }
        #expect(try Data(contentsOf: tiny) == data)
    }

    // MARK: Skin protection after a gain

    @Test func skinProtectionJudgesTheFaceAsTheLookWillSeeIt() async throws {
        let loaded = try #require(await engine.load(Self.flatJPEG(grey: 0.4)))
        let faces = [CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4)]
        let photo = FilterEngine.Photo(source: loaded.source, preview: loaded.preview, thumbnail: loaded.thumbnail, faces: faces,
                                       previewColors: CameraFaceRegionDetector.colors(in: loaded.preview, faces: faces), info: loaded.info)
        let guarded = try #require(FilterEngine.loadLooks().first { CameraLUTFaceGuard.strength(forIdentifier: $0.id) != nil })
        let unguarded = try #require(FilterEngine.loadLooks().first { $0.cube != nil && CameraLUTFaceGuard.strength(forIdentifier: $0.id) == nil })
        let before = try #require(photo.previewColors)

        // Nothing changes the picture before the look: the colours measured at loading stand.
        #expect(FilterEngine.faceColors(for: photo, lookID: guarded.id, usesFaces: true, preCorrection: nil, match: nil) == before)
        #expect(FilterEngine.faceColors(for: photo, lookID: guarded.id, usesFaces: true, preCorrection: nil, match: .identity) == before)
        // A gain does: the face the look is judged on is the brightened one.
        let gain = ToneMatch.Adjustment(gains: SIMD3(1.6, 1.6, 1.6))
        let after = try #require(FilterEngine.faceColors(for: photo, lookID: guarded.id, usesFaces: true, preCorrection: nil, match: gain))
        #expect(after.face.x > before.face.x * 1.1 && after.background.x > before.background.x * 1.1)
        // So does a colour reference's correction.
        let warm: FilterEngine.PreCorrection = { ToneMatch.Adjustment(gains: SIMD3(1.3, 1, 0.8)).apply(to: $0) }
        let corrected = try #require(FilterEngine.faceColors(for: photo, lookID: guarded.id, usesFaces: true, preCorrection: warm, match: nil))
        #expect(corrected.face.x > corrected.face.z)
        // Faces switched off, or a look that has no protection: no measuring.
        #expect(FilterEngine.faceColors(for: photo, lookID: guarded.id, usesFaces: false, preCorrection: nil, match: gain) == nil)
        #expect(FilterEngine.faceColors(for: photo, lookID: unguarded.id, usesFaces: true, preCorrection: nil, match: gain) == before)
    }

    // MARK: Graphs

    @Test func readingPixelsOfAFractionalExtentStaysInsideItsBuffer() throws {
        let context = CIContext()
        let image = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 240, height: 160.4))
        let read = try #require(LookScopes.pixels(image, context: context))
        #expect(read.width == 240 && read.height == 161)
        #expect(read.bytes.count == 240 * 161 * 4)
        // The last row was really written: mid grey, not the zeros the buffer started with.
        #expect(read.bytes[(160 * 240 + 100) * 4] > 100)
        // An image with no extent (a colour fill) cannot be read; it is not a crash.
        #expect(LookScopes.pixels(CIImage(color: .red), context: context) == nil)
        #expect(LookScopes.pixels(CIImage.empty(), context: context) == nil)
    }

    @Test func graphsAreMadeForAnAwkwardSizedPhoto() async throws {
        let data = try Self.flatJPEG(grey: 0.4, width: 1001, height: 667)
        let photo = try #require(await engine.load(data))
        let scopes = await engine.scopes(photo, look: city, intensity: 1)
        #expect(!scopes.luma.isEmpty && scopes.curves[0].count == 64)
    }
}
