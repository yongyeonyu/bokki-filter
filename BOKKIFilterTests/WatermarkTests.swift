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

    private func changedPixels(_ before: CIImage, _ after: CIImage) -> Int {
        let context = CIContext()
        let extent = before.extent
        let width = Int(extent.width), height = Int(extent.height)
        func pixels(_ image: CIImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: width * height * 4)
            context.render(image, toBitmap: &data, rowBytes: width * 4, bounds: extent, format: .RGBA8,
                           colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return data
        }
        let a = pixels(before), b = pixels(after)
        return stride(from: 0, to: a.count, by: 4).filter { a[$0] != b[$0] || a[$0 + 1] != b[$0 + 1] || a[$0 + 2] != b[$0 + 2] }.count
    }

    @Test func aTinyPictureIsMarkedToo() {
        let spec = Watermark.Spec(lookName: "Seoul", camera: "iPhone 15 Pro · 24mm")
        let tiny = CIImage(color: CIColor(red: 0.1, green: 0.2, blue: 0.4)).cropped(to: CGRect(x: 0, y: 0, width: 60, height: 60))
        let marked = Watermark.apply(spec, to: tiny)
        #expect(marked.extent == tiny.extent)
        #expect(changedPixels(tiny, marked) > 20, "a 60×60 picture carries the mark")
        let layout = Watermark.layout(spec, in: tiny.extent)
        #expect(layout.lines.count == 1 && layout.size >= Watermark.smallestText, "the app's name alone, still readable")
    }

    @Test func aThinPictureIsMarkedWithTheWholeMark() {
        let spec = Watermark.Spec(lookName: "Seoul", camera: "iPhone 15 Pro · 24mm")
        let thin = CIImage(color: CIColor(red: 0.8, green: 0.7, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 4000, height: 110))
        let marked = Watermark.apply(spec, to: thin)
        #expect(marked.extent == thin.extent)
        #expect(changedPixels(thin, marked) > 100, "a 4000×110 picture carries the mark")
        let layout = Watermark.layout(spec, in: thin.extent)
        #expect(layout.lines.map(\.0) == [spec.title, "iPhone 15 Pro · 24mm"], "room enough for both lines")
        #expect(layout.size >= 10)
    }

    @Test func aLargePictureKeepsTheMarkAsItWas() {
        let spec = Watermark.Spec(lookName: "Seoul", camera: "iPhone 15 Pro")
        let layout = Watermark.layout(spec, in: CGRect(x: 0, y: 0, width: 4000, height: 3000))
        #expect(layout.size == 3000 * Watermark.textSize && layout.lines.count == 2)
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
