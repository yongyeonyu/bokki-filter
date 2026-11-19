import CameraLUTRender
import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

@MainActor
struct LightEffectsTests {
    @Test func offIsEmptyAndKeysChange() {
        #expect(LightEffects.off.isEmpty)
        var light = LightEffects.off
        let off = light.key
        light.streak = CameraLightStreak.default
        #expect(!light.isEmpty && light.key != off)
        let withTrail = light.key
        light.star = CameraStarlight.default
        #expect(light.key != withTrail)
        light.streak = CameraLightStreak(angleDegrees: 10, length: 0, intensity: 0)
        light.star = nil
        #expect(light.isEmpty, "a trail of no length is nothing")
    }

    @Test func sanitizingBringsValuesInsideWhatTheEngineTakes() {
        let wild = LightEffects(streak: CameraLightStreak(angleDegrees: 1000, length: 9, intensity: -4),
                                star: CameraStarlight(points: 5, angleDegrees: -50, length: 9, intensity: 9))
        let clean = wild.sanitized
        #expect((clean.streak?.length ?? 0) <= CameraLightStreak.maximumLength)
        #expect(CameraStarlight.allowedPoints.contains(clean.star?.points ?? 0))
        #expect((clean.star?.length ?? 0) <= CameraStarlight.maximumLength)
    }

    @Test func theEffectChangesAPhotoThatHasAnyBrightLightAndNothingElse() throws {
        let extent = CGRect(x: 0, y: 0, width: 400, height: 300)
        let dark = CIImage(color: CIColor(red: 0.02, green: 0.02, blue: 0.03)).cropped(to: extent)
        let lamp = CIImage(color: .white).cropped(to: CGRect(x: 190, y: 140, width: 20, height: 20))
        let scene = lamp.composited(over: dark)
        let light = LightEffects(streak: CameraLightStreak(angleDegrees: 0, length: 0.5, intensity: 1), star: nil)
        let context = CIContext()
        func level(_ image: CIImage, x: CGFloat) -> Double {
            var pixel = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: 150, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            return Double(pixel[0])
        }
        let lit = light.apply(to: scene, canvas: extent)
        #expect(level(lit, x: 260) > level(scene, x: 260) + 10, "the trail runs out of the lamp to the right")
        #expect(level(LightEffects.off.apply(to: scene, canvas: extent), x: 260) == level(scene, x: 260))
    }

    @Test func aSavedPhotoCarriesTheEffectAndIsNotThePassThroughOriginal() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        let plain = try await engine.export(photo, look: plainLook, intensity: 1)
        let lit = try await engine.export(photo, look: plainLook, intensity: 1,
                                          light: LightEffects(streak: CameraLightStreak(angleDegrees: 0, length: 0.5, intensity: 1), star: CameraStarlight.default))
        defer { [plain, lit].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: plain) != Data(contentsOf: lit))
    }

    @Test func lightEffectsAreProAndAskForThePurchaseWhenThereIsNone() {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        #expect(!model.store.hasPro)
        model.openLight()
        #expect(model.showsPaywall && !model.showsLight)
    }
}
