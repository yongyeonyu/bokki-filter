import CoreImage
import Foundation
import ImageIO
import Testing
@testable import BOKKIFilter

struct WatermarkTests {
    @Test func theCameraLineIsBuiltFromWhatTheFileSays() {
        let properties: [String: Any] = [
            kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFMake as String: "Apple", kCGImagePropertyTIFFModel as String: "iPhone 15 Pro"],
            kCGImagePropertyExifDictionary as String: [
                kCGImagePropertyExifFocalLenIn35mmFilm as String: 24, kCGImagePropertyExifFNumber as String: 1.78,
                kCGImagePropertyExifExposureTime as String: 1.0 / 120, kCGImagePropertyExifISOSpeedRatings as String: [50]],
        ]
        let line = Watermark.cameraLine(from: properties)
        #expect(line == "iPhone 15 Pro · 24mm · ƒ/1.8 · 1/120s · ISO 50", "got \(line ?? "nil")")
        #expect(Watermark.cameraLine(from: [:]) == nil)
        let sony: [String: Any] = [kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFMake as String: "SONY", kCGImagePropertyTIFFModel as String: "ILCE-7M4"]]
        #expect(Watermark.cameraLine(from: sony) == "SONY ILCE-7M4")
    }

    @Test func theTitleNamesTheLook() {
        #expect(Watermark.Spec(lookName: "Seoul", camera: nil).title == "BOKKI Filter · Seoul")
        #expect(Watermark.Spec(lookName: "", camera: nil).title == "BOKKI Filter")
    }

    @Test func theTextIsLightOnDarkAndDarkOnLightWithTheHueKept() {
        let onDark = Watermark.textColor(behind: (0.1, 0.1, 0.3))
        #expect(onDark.r > 0.6 && onDark.b > onDark.r, "light, still bluish")
        let onLight = Watermark.textColor(behind: (0.9, 0.8, 0.6))
        #expect(onLight.r < 0.3 && onLight.r > onLight.b, "dark, still warm")
        let bad = Watermark.textColor(behind: (.nan, 2, -1))
        #expect((0...1).contains(bad.r) && (0...1).contains(bad.g) && (0...1).contains(bad.b))
    }

    @Test func theMarkChangesOnlyTheBottomRightCorner() {
        let base = CIImage(color: CIColor(red: 0.1, green: 0.2, blue: 0.4)).cropped(to: CGRect(x: 0, y: 0, width: 900, height: 1200))
        let marked = Watermark.apply(Watermark.Spec(lookName: "Seoul", camera: "iPhone 15 Pro"), to: base)
        #expect(marked.extent == base.extent)
        func average(_ image: CIImage, _ rect: CGRect) -> Double {
            let context = CIContext()
            let one = image.cropped(to: rect).applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: rect)])
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(one, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: one.extent.minX, y: one.extent.minY, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return Double(pixel[0]) + Double(pixel[1]) + Double(pixel[2])
        }
        let corner = CGRect(x: 520, y: 20, width: 360, height: 120)
        let away = CGRect(x: 20, y: 600, width: 360, height: 120)
        #expect(average(marked, corner) != average(base, corner), "text is drawn bottom right")
        #expect(average(marked, away) == average(base, away), "nothing elsewhere")
    }

    @Test func aTinyPictureIsLeftAlone() {
        let tiny = CIImage(color: .black).cropped(to: CGRect(x: 0, y: 0, width: 60, height: 60))
        #expect(Watermark.apply(Watermark.Spec(lookName: "x", camera: nil), to: tiny).extent == tiny.extent)
    }

    @Test func aWatermarkedExportDiffersFromAPlainOneAndStillOpens() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        let photo = try #require(await engine.load(data))
        let plain = try await engine.export(photo, look: plainLook, intensity: 1)
        let marked = try await engine.export(photo, look: plainLook, intensity: 1, watermark: Watermark.Spec(lookName: "Original", camera: "Test camera"))
        defer { [plain, marked].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: plain) != (try Data(contentsOf: marked)), "the original look is not passed through when marked")
        #expect(await engine.load(try Data(contentsOf: marked)) != nil)
    }
}
