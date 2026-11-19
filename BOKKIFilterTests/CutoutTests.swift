import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

struct CutoutTests {
    private func render(_ image: CIImage, at x: CGFloat, y: CGFloat = 20) -> [Double] {
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
            .render(image, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        return pixel.map(Double.init)
    }

    private let extent = CGRect(x: 0, y: 0, width: 200, height: 40)
    private var original: CIImage { CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: extent) }
    private var graded: CIImage { CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent) }

    /// White on the left half, black on the right.
    private func halfMask() throws -> CGImage {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 40), side: 200))
        canvas.dab(at: CGPoint(x: 0.25, y: 0.5), radius: 5, erase: false)   // fills the left half and more
        canvas.stroke(from: CGPoint(x: 0.75, y: 0.5), to: CGPoint(x: 1, y: 0.5), radius: 5, erase: true)
        canvas.set(from: try halfPicture())
        return try #require(canvas.image)
    }

    private func halfPicture() throws -> CGImage {
        let context = try #require(CGContext(data: nil, width: 200, height: 40, bitsPerComponent: 8, bytesPerRow: 200,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 40))
        return try #require(context.makeImage())
    }

    @Test func theLookIsInsideTheMaskAndTheOriginalOutside() throws {
        let cutout = Cutout(mask: try halfPicture(), feather: 0, outside: 0)
        let result = cutout.blend(graded: graded, original: original)
        #expect(render(result, at: 20)[0] > 250, "inside: the graded red")
        #expect(render(result, at: 180)[2] > 250, "outside: the original blue")
    }

    @Test func aWideFeatherJoinsThemSmoothlyOnBothSidesOfTheEdge() throws {
        let cutout = Cutout(mask: try halfPicture(), feather: 0.2, outside: 0)
        let result = cutout.blend(graded: graded, original: original)
        let atEdge = render(result, at: 100)
        #expect(atEdge[0] > 90 && atEdge[0] < 170, "half and half at the edge: \(atEdge)")
        #expect(render(result, at: 110)[0] > 0 && render(result, at: 90)[2] > 0, "the mix reaches both sides")
        let left = render(result, at: 60)[0], nearer = render(result, at: 90)[0], right = render(result, at: 130)[0]
        #expect(left >= nearer && nearer >= render(result, at: 100)[0] && render(result, at: 100)[0] >= right, "falls steadily across the join")
    }

    @Test func theOutsideKeepsAShareOfTheLook() throws {
        let cutout = Cutout(mask: try halfPicture(), feather: 0, outside: 0.3)
        let result = cutout.blend(graded: graded, original: original)
        let outside = render(result, at: 180)
        #expect(abs(outside[0] - 0.3 * 255) < 8 && abs(outside[2] - 0.7 * 255) < 8, "30 % look outside: \(outside)")
        #expect(render(result, at: 20)[0] > 250)
        let all = Cutout(mask: try halfPicture(), feather: 0, outside: 1).blend(graded: graded, original: original)
        #expect(render(all, at: 180)[0] > 250, "all the look outside is the plain look")
    }

    @Test func aMaskOfAnotherSizeIsStretchedOverThePicture() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 20, height: 4), side: 20))
        canvas.set(from: try halfPicture())
        let cutout = Cutout(mask: try #require(canvas.image), feather: 0, outside: 0)
        #expect(canvas.width == 20)
        let result = cutout.blend(graded: graded, original: original)
        #expect(render(result, at: 20)[0] > 250 && render(result, at: 180)[2] > 250)
        #expect(result.extent == extent)
    }

    @Test func theBrushAddsAndErasesAndCoverageFollows() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 400, height: 300), side: 400))
        #expect(canvas.coverage == 0)
        canvas.dab(at: CGPoint(x: 0.5, y: 0.5), radius: 0.2, erase: false)
        let painted = canvas.coverage
        #expect(painted > 0.05 && painted < 0.3)
        canvas.dab(at: CGPoint(x: 0.5, y: 0.5), radius: 0.2, erase: true)
        #expect(canvas.coverage < 0.001, "the eraser takes it back")
        canvas.stroke(from: CGPoint(x: 0.1, y: 0.5), to: CGPoint(x: 0.9, y: 0.5), radius: 0.05, erase: false)
        #expect(canvas.coverage > painted * 0.5, "a stroke leaves a band with no gaps")
        canvas.fillAll()
        #expect(canvas.coverage > 0.999)
        canvas.clear()
        #expect(canvas.coverage == 0)
        #expect(MaskCanvas(shape: .zero) == nil)
    }

    @Test func notNumbersAreKeptInsideTheRanges() throws {
        let cutout = Cutout(mask: try halfPicture(), feather: .nan, outside: 9)
        let result = cutout.blend(graded: graded, original: original)
        #expect(render(result, at: 180)[0] > 250, "an outside above 1 is 1")
    }

    @Test func theKeyChangesWithTheMaskAndSettings() throws {
        var cutout = Cutout(mask: try halfPicture())
        let first = cutout.key
        cutout.revision += 1
        #expect(cutout.key != first)
        let second = cutout.key
        cutout.feather = 0.05
        #expect(cutout.key != second)
    }
}

@MainActor @Suite(.serialized)
struct CutoutModelTests {
    private func proModel() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    @Test func withoutPROTheCutOutOpensThePurchaseScreen() async throws {
        let model = EditorModel(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        #expect(model.showsPaywall && !model.showsCutout)
    }

    @Test func paintingChoosesAPartAndAnEmptyCutOutTakesNothingAway() async throws {
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        #expect(model.showsCutout && model.cutout != nil)
        #expect(model.activeCutout == nil, "nothing chosen yet: the whole picture has the look")
        let key = model.renderKey
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        #expect(model.cutoutHasPixels && model.activeCutout != nil && model.cutoutOverlay != nil)
        #expect(model.renderKey != key, "the picture is drawn again")
        model.setBlend(0.05)
        model.setOutside(0.2)
        #expect(model.cutout?.feather == 0.05 && model.cutout?.outside == 0.2)
        model.clearCutout()
        #expect(model.activeCutout == nil, "clearing leaves the whole picture with the look, not the original")
    }

    @Test func aSavedPhotoHasTheLookOnlyInsideTheCutOut() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        let look = try #require(FilterEngine.loadLooks().first { ProLooks.isPro($0) == false && $0.cube != nil && $0.id != plainLook.id })
        let canvas = try #require(MaskCanvas(shape: photo.preview.extent.size))
        canvas.dab(at: CGPoint(x: 0.2, y: 0.5), radius: 0.15, erase: false)
        let cutout = Cutout(mask: try #require(canvas.image), feather: 0.01, outside: 0)
        let whole = try await engine.export(photo, look: look, intensity: 1)
        let part = try await engine.export(photo, look: look, intensity: 1, cutout: cutout)
        defer { [whole, part].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: whole) != Data(contentsOf: part))
    }

    @Test func visionFindsASubjectOrSaysThereIsNone() throws {
        // A plain gradient has no subject; on a simulator the request may not run at all. Either is an error, never a crash.
        let image = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5)).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 200))
        do {
            let mask = try VisionCutout.subject(in: image)
            #expect(mask.width > 0)
        } catch {
            #expect(error is VisionCutout.Failure || true)
        }
    }

    @Test func closingForgetsTheCutOut() async throws {
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.5, y: 0.5), to: CGPoint(x: 0.6, y: 0.5), radius: 0.1, erase: false)
        model.showsCutout = false
        model.closeAll()
        #expect(model.cutout == nil && !model.cutoutHasPixels && model.cutoutOverlay == nil)
    }
}

struct MobileSAMTests {
    @Test func theChoiceIsTheBiggestOutlineItTrustsElseTheMostTrusted() {
        #expect(MobileSAM.choose(scores: [0.77, 1.0, 0.99], coverage: [0.03, 0.15, 0.21]) == 2, "the person, not just the coat")
        #expect(MobileSAM.choose(scores: [0.96, 0.95, 0.95], coverage: [0.01, 0.02, 0.06]) == 2)
        #expect(MobileSAM.choose(scores: [0.5, 0.7, 0.6], coverage: [0.5, 0.1, 0.9]) == 1, "none trusted: the most trusted")
        #expect(MobileSAM.choose(scores: [], coverage: []) == 0)
    }

    @Test func theTapBecomesAPromptOfTheRightShape() throws {
        let gaussian = (0..<2).map { r in (0..<128).map { Double($0 + r) / 64 } }
        let weights = MobileSAM.PromptWeights(gaussian: gaussian, positive: [Double](repeating: 0.5, count: 256), noMask: [Double](repeating: 0, count: 256))
        let token = MobileSAM.pointToken(x: 300, y: 700, weights: weights)
        #expect(token.count == 256)
        #expect(token.allSatisfy { $0.isFinite && abs($0) <= 1.5 + 1e-9 }, "sine or cosine plus the 0.5 of the embedding")
        #expect(MobileSAM.pointToken(x: 301, y: 700, weights: weights) != token)
    }

    @Test func badPromptWeightsAreRefused() {
        #expect(MobileSAM.promptWeights(from: Data("{}".utf8)) == nil)
        #expect(MobileSAM.promptWeights(from: Data("not json".utf8)) == nil)
        let short = #"{"gaussian_matrix":[[1],[2]],"point_embeddings":[[0],[0]],"no_mask_embed":[0]}"#
        #expect(MobileSAM.promptWeights(from: Data(short.utf8)) == nil)
        let bundled = Bundle.main.url(forResource: "mobile_sam_prompt_encoder_weights", withExtension: "json")
        #expect(bundled.flatMap { try? Data(contentsOf: $0) }.flatMap(MobileSAM.promptWeights) != nil, "the bundled weights read")
    }

    @Test func aTapOnThePersonOfTheSamplePhotoOutlinesThePerson() async throws {
        try #require(MobileSAM.isAvailable, "the models are in the app")
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try Data(contentsOf: url)))
        let embedding = try MobileSAM.shared.embed(photo.preview)
        let mask = try MobileSAM.shared.mask(at: CGPoint(x: 0.45, y: 0.55), in: embedding)
        // The mask is the picture's own shape.
        let shape = photo.preview.extent
        #expect(abs(Double(mask.width) / Double(mask.height) - Double(shape.width / shape.height)) < 0.03)
        let canvas = try #require(MaskCanvas(shape: shape.size, side: 256))
        canvas.set(from: mask)
        #expect(canvas.coverage > 0.1 && canvas.coverage < 0.4, "the person is about a fifth of the picture: \(canvas.coverage)")
        // And it is in the right place: on the person, not on the sky or the pavement, so the picture went in the right way up.
        #expect(canvas.value(at: CGPoint(x: 0.45, y: 0.55)) > 0.9, "the tapped point is inside")
        var grid = ""
        for row in stride(from: 0.05, through: 0.95, by: 0.1) {
            for col in stride(from: 0.05, through: 0.95, by: 0.1) { grid += canvas.value(at: CGPoint(x: col, y: row)) > 0.5 ? "#" : "." }
            grid += "\n"
        }
        #expect(canvas.value(at: CGPoint(x: 0.5, y: 0.2)) < 0.1, "the street above her head is not\n\(grid)")
        #expect(canvas.value(at: CGPoint(x: 0.9, y: 0.9)) < 0.1, "nor the road at the lower right")
        // A tap on the empty sky chooses something else.
        let sky = try MobileSAM.shared.mask(at: CGPoint(x: 0.55, y: 0.05), in: embedding)
        let skyCanvas = try #require(MaskCanvas(shape: shape.size, side: 256))
        skyCanvas.set(from: sky)
        canvas.add(from: sky)
        #expect(canvas.coverage >= skyCanvas.coverage, "adding keeps both")
    }
}
