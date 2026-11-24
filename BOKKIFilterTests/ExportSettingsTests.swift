import CoreGraphics
import Foundation
import Testing
@testable import BOKKIFilter

struct ExportSettingsTests {
    private func settings(_ resolution: ExportSettings.VideoResolution = .source, size: ExportSettings.VideoSize = .source,
                          mode: ExportSettings.ScaleMode = .fit) -> ExportSettings {
        ExportSettings(videoResolution: resolution, videoSize: size, scaleMode: mode)
    }

    private let uhd = CGSize(width: 3840, height: 2160)
    private let portrait4K = CGSize(width: 2160, height: 3840)

    // MARK: Defaults

    @Test func defaultsChangeNothing() {
        let plain = ExportSettings()
        #expect(!plain.changesPixels)
        #expect(!plain.changesVideo)
        #expect(plain.outputSize(source: uhd) == uhd)
        #expect(plain.photoOutputSize(for: CGSize(width: 4032, height: 3024)) == CGSize(width: 4032, height: 3024))
        #expect(settings(.hd720).changesPixels)
        #expect(settings(size: .low).changesVideo)
        #expect(ExportSettings(photoLongEdge: .px2048).changesPixels)
        #expect(!ExportSettings(photoLongEdge: .px2048).changesVideo)
        #expect(!ExportSettings(scaleMode: .fill).changesPixels)
    }

    @Test func codableRoundTrip() throws {
        let value = ExportSettings(videoResolution: .fhd1080, videoSize: .targetMegabytes(25.5), scaleMode: .fill, photoLongEdge: .px2048)
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(ExportSettings.self, from: data) == value)
    }

    // MARK: Resolution

    @Test(arguments: [
        (ExportSettings.VideoResolution.uhd4K, 3840.0, 2160.0), (.qhd1440, 2560, 1440), (.fhd1080, 1920, 1080),
        (.hd720, 1280, 720), (.sd480, 854, 480),
    ])
    func presetsOnALandscapeSource(preset: ExportSettings.VideoResolution, width: Double, height: Double) {
        let source = CGSize(width: 5120, height: 2880)
        #expect(settings(preset).outputSize(source: source) == CGSize(width: width, height: height))
    }

    @Test(arguments: [
        (ExportSettings.VideoResolution.qhd1440, 1440.0, 2560.0), (.fhd1080, 1080, 1920), (.hd720, 720, 1280), (.sd480, 480, 854),
    ])
    func presetsAreTurnedForAPortraitSource(preset: ExportSettings.VideoResolution, width: Double, height: Double) {
        #expect(settings(preset).outputSize(source: portrait4K) == CGSize(width: width, height: height))
    }

    @Test func aPortraitMovieStoredSidewaysKeepsItsStoredOrientation() {
        // A phone's portrait movie: 1920x1080 pixels with a quarter turn.
        let turn = CGAffineTransform(rotationAngle: .pi / 2)
        let stored = CGSize(width: 1920, height: 1080)
        #expect(ExportSettings.isQuarterTurn(turn))
        #expect(settings(.hd720).outputSize(source: stored, transform: turn) == CGSize(width: 1280, height: 720))
        #expect(settings(.sd480).outputSize(source: stored, transform: turn) == CGSize(width: 854, height: 480))
        // The turn the other way, too.
        #expect(settings(.sd480).outputSize(source: stored, transform: CGAffineTransform(rotationAngle: -.pi / 2)) == CGSize(width: 854, height: 480))
        #expect(!ExportSettings.isQuarterTurn(CGAffineTransform(rotationAngle: .pi)))
    }

    @Test func aPresetIsNeverAnUpscale() {
        let hd = CGSize(width: 1920, height: 1080)
        #expect(settings(.uhd4K).outputSize(source: hd) == hd)
        #expect(settings(.qhd1440).outputSize(source: hd) == hd)
        #expect(settings(.fhd1080).outputSize(source: hd) == hd)
        #expect(settings(.hd720).outputSize(source: hd) == CGSize(width: 1280, height: 720))
        let small = CGSize(width: 640, height: 360)
        #expect(settings(.sd480).outputSize(source: small) == small)
        let tall = CGSize(width: 1080, height: 1920)
        #expect(settings(.uhd4K).outputSize(source: tall) == tall)
        // Odd sources keep their own size when nothing is asked for.
        #expect(settings(.source).outputSize(source: CGSize(width: 1919, height: 1081)) == CGSize(width: 1919, height: 1081))
    }

    @Test func aSourceOfAnotherShapeGetsThePresetFrame() {
        // 4:3 into 1080: the frame stays 1920x1080; the picture sits inside it.
        let source = CGSize(width: 4032, height: 3024)
        #expect(settings(.fhd1080).outputSize(source: source) == CGSize(width: 1920, height: 1080))
    }

    @Test func outputDimensionsAreEven() {
        for preset in ExportSettings.VideoResolution.allCases {
            for source in [CGSize(width: 5000, height: 3333), CGSize(width: 3333, height: 5000), CGSize(width: 4096, height: 2160)] {
                let size = settings(preset).outputSize(source: source)
                if preset != .source {
                    #expect(Int(size.width) % 2 == 0 && Int(size.height) % 2 == 0)
                }
            }
        }
    }

    // MARK: Scale modes

    private func place(_ source: CGSize, _ output: CGSize, _ mode: ExportSettings.ScaleMode) -> CGRect {
        let t = settings(mode: mode).scaleTransform(from: source, to: output)
        return CGRect(x: t.tx, y: t.ty, width: source.width * t.a, height: source.height * t.d)
    }

    @Test func fitLeavesBars() {
        let output = CGSize(width: 1920, height: 1080)
        let box = place(CGSize(width: 4000, height: 3000), output, .fit)
        #expect(box == CGRect(x: 240, y: 0, width: 1440, height: 1080))
        let tall = place(CGSize(width: 1000, height: 2000), output, .fit)
        #expect(tall == CGRect(x: 690, y: 0, width: 540, height: 1080))
        #expect(settings(mode: .fit).letterboxes(from: CGSize(width: 4000, height: 3000), to: output))
    }

    @Test func fillCoversTheFrameAndCropsTheCentre() {
        let output = CGSize(width: 1920, height: 1080)
        let box = place(CGSize(width: 4000, height: 3000), output, .fill)
        #expect(box == CGRect(x: 0, y: -180, width: 1920, height: 1440))
        #expect(box.contains(CGRect(origin: .zero, size: output)))
        #expect(!settings(mode: .fill).letterboxes(from: CGSize(width: 4000, height: 3000), to: output))
    }

    @Test func stretchPullsTheWholePictureOverTheFrame() {
        let output = CGSize(width: 1920, height: 1080)
        let t = settings(mode: .stretch).scaleTransform(from: CGSize(width: 4000, height: 3000), to: output)
        #expect(t.tx == 0 && t.ty == 0)
        #expect(abs(t.a - 0.48) < 1e-9 && abs(t.d - 0.36) < 1e-9)
    }

    @Test func theSameShapeIgnoresTheMode() {
        let source = CGSize(width: 3840, height: 2160), output = CGSize(width: 1920, height: 1080)
        for mode in ExportSettings.ScaleMode.allCases {
            let t = settings(mode: mode).scaleTransform(from: source, to: output)
            #expect(t == CGAffineTransform(scaleX: 0.5, y: 0.5))
            #expect(!settings(mode: mode).letterboxes(from: source, to: output))
        }
        // 1280x720 into 854x480 is the same shape within a hair: no bar, no crop.
        let t = settings(mode: .fit).scaleTransform(from: CGSize(width: 1280, height: 720), to: CGSize(width: 854, height: 480))
        #expect(t.tx == 0 && t.ty == 0 && abs(t.a * 1280 - 854) < 1e-9 && abs(t.d * 720 - 480) < 1e-9)
        #expect(settings().scaleTransform(from: source, to: source) == .identity)
    }

    // MARK: Data rate

    private func rate(_ value: ExportSettings, source: CGSize = CGSize(width: 1920, height: 1080), output: CGSize? = nil,
                      sourceRate: Double = 20_000_000, fps: Double = 30, duration: Double = 60, audio: Double = 128_000) -> Int {
        value.videoBitrate(sourceSize: source, outputSize: output ?? source, sourceBitrate: sourceRate, frameRate: fps,
                           duration: duration, audioBitrate: audio)
    }

    @Test func sourceKeepsTheSourceRate() {
        #expect(rate(settings()) == 20_000_000)
        // Above the bounds the file's own rate still stands.
        #expect(rate(settings(), sourceRate: 150_000_000) == 150_000_000)
    }

    @Test func presetsAreBitsPerPixel() {
        let pixels = 1920.0 * 1080
        #expect(rate(settings(size: .low)) == Int((pixels * 30 * 0.045).rounded()))
        #expect(rate(settings(size: .mid)) == Int((pixels * 30 * 0.075).rounded()))
        #expect(rate(settings(size: .high)) == Int((pixels * 30 * 0.115).rounded()))
        // Frame rate is clamped to 1...120.
        #expect(rate(settings(size: .mid), fps: 240) == Int((pixels * 120 * 0.075).rounded()))
        #expect(rate(settings(size: .mid), fps: 0.2) == rate(settings(size: .mid), fps: 1))
        #expect(rate(settings(size: .mid), fps: 1) == 300_000)
        // A preset counts the output's pixels.
        let hd = CGSize(width: 1280, height: 720)
        #expect(rate(settings(.hd720, size: .high), output: hd) == Int((1280.0 * 720 * 30 * 0.115).rounded()))
    }

    @Test func presetsStayInsideTheBounds() {
        #expect(rate(settings(size: .low), source: CGSize(width: 64, height: 64), fps: 1) == 300_000)
        #expect(rate(settings(size: .high), source: CGSize(width: 7680, height: 4320), fps: 120) == 120_000_000)
    }

    @Test func aNewSizeScalesTheSourceRateByPixels() {
        let output = CGSize(width: 960, height: 540)
        #expect(rate(settings(.hd720), output: output) == 5_000_000)
        #expect(rate(settings(.hd720), output: CGSize(width: 3840, height: 2160)) == 80_000_000)
        // Tiny and huge results are held inside the bounds.
        #expect(rate(settings(.sd480), output: CGSize(width: 96, height: 54), sourceRate: 1_000_000) == 300_000)
        #expect(rate(settings(.uhd4K), output: CGSize(width: 7680, height: 4320), sourceRate: 100_000_000) == 120_000_000)
    }

    @Test func anUnknownSourceRateUsesThePixelRule() {
        let expected = Int((1920.0 * 1080 * 30 * 0.115).rounded())
        #expect(rate(settings(), sourceRate: 0) == expected)
        #expect(rate(settings(), sourceRate: -5) == expected)
        // Unknown frame rate counts as 30.
        #expect(rate(settings(), sourceRate: 0, fps: 0) == expected)
    }

    @Test func targetSizeIsTheBudgetOverTheDurationLessTheSound() {
        // 50 MB of 8,000,000 bits over 100 s is 4,000,000 bit/s; 95% of it is video and container, less 128,000 of sound.
        #expect(rate(settings(size: .targetMegabytes(50)), duration: 100) == 3_672_000)
        #expect(rate(settings(size: .targetMegabytes(50)), duration: 100, audio: 0) == 3_800_000)
        // Clamps: a tiny target and a huge one.
        #expect(rate(settings(size: .targetMegabytes(0.5)), duration: 600) == 300_000)
        #expect(rate(settings(size: .targetMegabytes(5000)), duration: 10) == 120_000_000)
        // A target the sound alone would eat still gets the floor.
        #expect(rate(settings(size: .targetMegabytes(1)), duration: 600, audio: 256_000) == 300_000)
        // No duration or no target: the mid preset.
        #expect(rate(settings(size: .targetMegabytes(50)), duration: 0) == rate(settings(size: .mid)))
        #expect(rate(settings(size: .targetMegabytes(0)), duration: 10) == rate(settings(size: .mid)))
        #expect(rate(settings(size: .targetMegabytes(.infinity)), duration: 10) == rate(settings(size: .mid)))
        #expect(rate(settings(size: .targetMegabytes(.nan)), duration: 10) == rate(settings(size: .mid)))
        #expect(rate(settings(size: .targetMegabytes(-3)), duration: 10) == rate(settings(size: .mid)))
        #expect(rate(settings(size: .targetMegabytes(50)), duration: .infinity) == rate(settings(size: .mid)))
    }

    // MARK: Photos

    @Test func photoLongEdge() {
        let photo = CGSize(width: 4032, height: 3024)
        #expect(ExportSettings(photoLongEdge: .px4096).photoOutputSize(for: photo) == photo)
        #expect(ExportSettings(photoLongEdge: .px2048).photoOutputSize(for: photo) == CGSize(width: 2048, height: 1536))
        #expect(ExportSettings(photoLongEdge: .px1080).photoOutputSize(for: photo) == CGSize(width: 1080, height: 810))
        let tall = CGSize(width: 3024, height: 4032)
        #expect(ExportSettings(photoLongEdge: .px2048).photoOutputSize(for: tall) == CGSize(width: 1536, height: 2048))
        let small = CGSize(width: 800, height: 600)
        #expect(ExportSettings(photoLongEdge: .px1080).photoOutputSize(for: small) == small)
        #expect(ExportSettings(photoLongEdge: .px2048).photoOutputSize(for: CGSize(width: 2048, height: 100)) == CGSize(width: 2048, height: 100))
    }

    @Test func aPhotoReservesTwiceItsSource() {
        #expect(ExportFiles.photoBytesToReserve(sourceBytes: 3_000_000) == 6_000_000)
        #expect(ExportFiles.photoBytesToReserve(sourceBytes: -1) == 0)
    }

    @Test func roomNeededGrowsWithTheFile() {
        #expect(ExportFiles.roomNeeded(forBytes: 0) == 100_000_000)
        #expect(ExportFiles.roomNeeded(forBytes: 1_000_000_000) == 1_300_000_000)
        #expect(ExportFiles.roomNeeded(forBytes: -5) == 100_000_000)
    }
}
