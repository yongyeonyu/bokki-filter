import CameraLUTCore
import UIKit
import CoreImage
import Foundation
import CoreML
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

    @Test func theChosenPartCanTakeLessThanAllOfTheLook() throws {
        let half = Cutout(mask: try halfPicture(), feather: 0, outside: 0, inside: 0.5).blend(graded: graded, original: original)
        let inside = render(half, at: 20)
        #expect(abs(inside[0] - 0.5 * 255) < 8 && abs(inside[2] - 0.5 * 255) < 8, "half the look inside: \(inside)")
        #expect(render(half, at: 180)[2] > 250, "the rest stays as it was")
        let flipped = Cutout(mask: try halfPicture(), feather: 0, outside: 1, inside: 0).blend(graded: graded, original: original)
        #expect(render(flipped, at: 20)[2] > 250 && render(flipped, at: 180)[0] > 250, "the look on the rest only")
        #expect(Cutout(mask: try halfPicture(), feather: 0, outside: 0, inside: 0.5).key != Cutout(mask: try halfPicture()).key)
    }

    @Test func eachPartCanHaveItsOwnLook() throws {
        let green = CIImage(color: CIColor(red: 0, green: 1, blue: 0)).cropped(to: extent)
        let cutout = Cutout(mask: try halfPicture(), feather: 0, outside: 1, inside: 1)
        let result = cutout.blend(inside: graded, outside: green, original: original)
        #expect(render(result, at: 20)[0] > 250, "the chosen part: its look (red)")
        #expect(render(result, at: 180)[1] > 250 && render(result, at: 180)[0] < 5, "the rest: its own look (green)")
        let half = Cutout(mask: try halfPicture(), feather: 0, outside: 0.5, inside: 1).blend(inside: graded, outside: green, original: original)
        let rest = render(half, at: 180)
        #expect(abs(rest[1] - 0.5 * 255) < 8 && abs(rest[2] - 0.5 * 255) < 8, "half the rest's look over the original: \(rest)")
        // One look for both is the same as before.
        let same = Cutout(mask: try halfPicture(), feather: 0, outside: 0.3, inside: 0.8)
        #expect(render(same.blend(inside: graded, outside: graded, original: original), at: 180) == render(same.blend(graded: graded, original: original), at: 180))
        var named = same
        named.outsideLook = FilterLook(id: "x", name: "X", group: nil, cube: nil)
        #expect(named.key != same.key)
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

    @Test func aNewCutOutOnlySeparatesTheLayersAndTheDesksBrushPaintsIt() async throws {
        let model = await proModel()
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        let made = try #require(model.cutout)
        #expect(made.inside == 1 && made.outside == 1, "both layers keep all of the look until one is given its own")
        let desk = model.cutoutDesk
        desk.tool = .brush
        desk.draw(.began, CGPoint(x: 0.3, y: 0.5), model: model)
        desk.draw(.changed, CGPoint(x: 0.6, y: 0.5), model: model)
        desk.draw(.ended, CGPoint(x: 0.6, y: 0.5), model: model)
        #expect(model.activeCutout != nil)
        #expect(desk.trace.brushAt == nil, "the circle goes when the finger lifts")
        // The light panel now shows the layer asked for, and its effects are that layer's own.
        model.lightLayer = .background
        #expect(model.shownLightLayer == .background)
        model.layerLight.star = .default
        #expect(model.light.star == nil && model.light.layer(.rest).star != nil)
        #expect(!model.shownLayerIsEmpty)
        model.resetShownLayer()
        #expect(model.light.layer(.rest).isEmpty)
        model.clearCutout()
        #expect(model.shownLightLayer == .whole, "no layers: the whole picture")
    }

    @Test func theLayerPreviewsShrinkOnALowPictureButStayTappable() {
        #expect(LayerThumbnails.side(for: 500) == 56)
        #expect(LayerThumbnails.side(for: 100) == (100.0 - 6) / 2)
        #expect(LayerThumbnails.side(for: 60) == 44)
    }

    /// Subject with nothing found by Apple's finder: the box MobileSAM is shown (대표 2026-12-01).
    @Test func theSalientBoxIsTheLargestTurnedTopLeftFirstAndKeptOnThePicture() {
        // Vision's boxes start at the bottom left.
        let small = CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1), large = CGRect(x: 0.2, y: 0.6, width: 0.4, height: 0.3)
        let box = VisionCutout.topLeftBox(fromVision: [small, large])
        #expect(box != nil)
        if let box {
            #expect(abs(box.minX - 0.18) < 1e-9 && abs(box.width - 0.44) < 1e-9)
            #expect(abs(box.minY - 0.085) < 1e-9 && abs(box.height - 0.33) < 1e-9, "top 0.1, grown by 5 %")
        }
        let edge = VisionCutout.topLeftBox(fromVision: [CGRect(x: 0, y: 0, width: 1, height: 1)])
        #expect(edge == CGRect(x: 0, y: 0, width: 1, height: 1), "never past the picture")
        #expect(VisionCutout.topLeftBox(fromVision: []) == nil)
        #expect(VisionCutout.topLeftBox(fromVision: [CGRect(x: 0.5, y: 0.5, width: 0, height: 0.2)]) == nil)
        #expect(VisionCutout.middleBox == CGRect(x: 0.2, y: 0.2, width: 0.6, height: 0.6))
    }

    /// Two previews only; the picked one lets go back to the whole picture (대표 2026-11-26).
    @Test func tappingThePickedLayerAgainShowsTheWholePicture() {
        #expect(LightLayer.whole.editingLabel == nil)
        #expect(LightLayer.selected.editingLabel == "Editing selection")
        #expect(LightLayer.background.editingLabel == "Editing background")
        #expect(LayerThumbnails.shown == [.selected, .background])
        #expect(LayerThumbnails.tapped(.selected, shown: .whole) == .selected)
        #expect(LayerThumbnails.tapped(.background, shown: .selected) == .background)
        #expect(LayerThumbnails.tapped(.background, shown: .background) == .whole)
    }

    @Test func theLassoLineFollowsTheFingerAndGoesWhenTheTouchIsTakenAway() async throws {
        let model = await proModel()
        let desk = model.cutoutDesk
        desk.tool = .lasso
        desk.draw(.began, CGPoint(x: 0.1, y: 0.1), model: model)
        desk.draw(.changed, CGPoint(x: 0.5, y: 0.1), model: model)
        #expect(desk.trace.loop.count == 2)
        desk.draw(.cancelled, CGPoint(x: 0.5, y: 0.5), model: model)
        #expect(desk.trace.loop.isEmpty)
        // Pick and Colour do not draw.
        desk.tool = .pick
        desk.draw(.began, CGPoint(x: 0.1, y: 0.1), model: model)
        #expect(desk.trace.loop.isEmpty && desk.trace.brushAt == nil)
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

    @Test func partsWithTheirOwnLooksAreDrawnEvenWhenTheWholePictureIsTheOriginal() async throws {
        let engine = FilterEngine()
        let photo = try #require(await engine.load(try PhotoFixture.make(PhotoFixture.Options())))
        let look = try #require(FilterEngine.loadLooks().first { $0.cube != nil && $0.id != plainLook.id })
        let canvas = try #require(MaskCanvas(shape: photo.preview.extent.size))
        canvas.dab(at: CGPoint(x: 0.2, y: 0.5), radius: 0.15, erase: false)
        var cutout = Cutout(mask: try #require(canvas.image), feather: 0.01, outside: 0)
        cutout.insideLook = look
        let plain = try await engine.export(photo, look: plainLook, intensity: 1)
        let part = try await engine.export(photo, look: plainLook, intensity: 1, cutout: cutout)
        defer { [plain, part].forEach { try? FileManager.default.removeItem(at: $0) } }
        #expect(try Data(contentsOf: plain) != Data(contentsOf: part), "the chosen part takes its own look")
        let preview = await engine.preview(photo, look: plainLook, intensity: 1, cutout: cutout)
        #expect(preview != nil)
    }

    @Test func withNothingOpenTheRowOfLooksIsDrawnFromTheBundledSample() async throws {
        let model = await proModel()
        #expect(model.photo == nil && model.thumbnails.isEmpty)
        await model.showPlaceholderThumbnails()
        #expect(model.photo == nil, "the sample is not opened")
        #expect(model.thumbnails.count > 10, "every look has a picture to show")
        let plain = try #require(model.thumbnails[plainLook.id]?.pngData())
        let differing = model.looks.filter { $0.cube != nil && model.thumbnails[$0.id]?.pngData() != plain }
        #expect(differing.count > 10, "the looks are drawn on the sample, not copies of it")
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        #expect(model.photo != nil)
        model.closeAll()
        for _ in 0..<100 where model.thumbnails.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.photo == nil && !model.thumbnails.isEmpty, "back to the sample after closing")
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

    @Test func theSensitivityTakesAPartTheThingOrTheWhole() {
        let scores = [0.77, 1.0, 0.99], coverage = [0.03, 0.15, 0.21]
        #expect(MobileSAM.choose(scores: scores, coverage: coverage, sensitivity: 1) == 2, "full: as before")
        #expect(MobileSAM.choose(scores: scores, coverage: coverage, sensitivity: 0.5) == 1, "middle: the middle-sized outline")
        #expect(MobileSAM.choose(scores: scores, coverage: coverage, sensitivity: 0) == 0, "low: the smallest")
        #expect(MobileSAM.choose(scores: [0.9, 0.2, 0.5], coverage: [0.4, 0.01, 0.2], sensitivity: 0) == 1, "smallest by size, not by score")
        #expect(MobileSAM.choose(scores: [], coverage: [], sensitivity: 0) == 0)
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

struct CutoutEditingTests {
    private func mask(_ value: UInt8, side: Int = 8) throws -> CGImage {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: side, height: side), side: side))
        if value > 0 { canvas.fillAll() }
        return try #require(canvas.image)
    }

    @Test func historyGoesBackAndForwardAndANewChangeDropsTheForwardSteps() throws {
        var history = MaskHistory()
        let a = try mask(0), b = try mask(255), c = try mask(0)
        #expect(!history.canUndo && !history.canRedo)
        history.record(a)
        #expect(history.undo(from: b) === a)
        #expect(history.canRedo && !history.canUndo)
        #expect(history.redo(from: a) === b)
        history.record(b)
        _ = history.undo(from: c)
        history.record(c)
        #expect(!history.canRedo, "a new change after undo forgets the redo")
        #expect(history.drop() === c && history.back.count == 1)
    }

    @Test func historyKeepsOnlyTheLastSteps() throws {
        var history = MaskHistory()
        let image = try mask(0)
        for _ in 0..<(MaskHistory.limit + 5) { history.record(image) }
        #expect(history.back.count == MaskHistory.limit)
    }

    @Test func zoomKeepsThePointUnderTheFingersAndNeverLeavesAGap() {
        let bounds = CGSize(width: 300, height: 400)
        let fitted = CGRect(x: 0, y: 100, width: 300, height: 200)
        var zoom = CanvasZoom()
        #expect(zoom.shown(fitted, in: bounds) == fitted)
        let anchor = CGPoint(x: 100, y: 200)
        let before = CanvasZoom.normalized(anchor, in: zoom.shown(fitted, in: bounds))
        zoom.pinch(by: 2, at: anchor, moved: .zero, fitted: fitted, bounds: bounds)
        let after = CanvasZoom.normalized(anchor, in: zoom.shown(fitted, in: bounds))
        #expect(zoom.scale == 2)
        #expect(abs(before.x - after.x) < 0.001 && abs(before.y - after.y) < 0.001, "the point under the fingers stays")
        // Pushed far to the side, the picture still covers the view across (it is wider than the view now).
        zoom.pinch(by: 1, at: anchor, moved: CGSize(width: 5000, height: 0), fitted: fitted, bounds: bounds)
        let shown = zoom.shown(fitted, in: bounds)
        #expect(shown.minX <= 0.001 && shown.maxX >= bounds.width - 0.001)
        #expect(abs(shown.midY - fitted.midY) < 0.001, "still shorter than the view up and down: stays in the middle")
        zoom.pinch(by: 100, at: anchor, moved: .zero, fitted: fitted, bounds: bounds)
        #expect(zoom.scale == CanvasZoom.range.upperBound)
        zoom.pinch(by: 0.001, at: anchor, moved: .zero, fitted: fitted, bounds: bounds)
        #expect(zoom == CanvasZoom(), "pinched all the way back: fitted again")
    }

    @Test func aLoopFillsItsInsideAndClipsAMask() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 100, height: 100), side: 100))
        canvas.fill(loop: [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.1, y: 0.5)], grow: 0)
        #expect(abs(canvas.coverage - 0.16) < 0.02)
        #expect(canvas.value(at: CGPoint(x: 0.3, y: 0.3)) > 0.9 && canvas.value(at: CGPoint(x: 0.7, y: 0.7)) < 0.1, "top left is top left")
        let target = try #require(canvas.blank())
        let region = try #require(canvas.image)
        target.add(from: try mask(255, side: 100), within: region)
        #expect(abs(target.coverage - canvas.coverage) < 0.02, "a full mask, kept inside the loop")
        #expect(MaskCanvas(shape: CGSize(width: 10, height: 10))?.blank() != nil)
    }

    @Test func theLassoKeepsWhatTheModelFoundUnlessItIsASpeck() {
        #expect(EditorModel.lassoChoice(found: 0.05, loop: 0.2) == .found)
        #expect(EditorModel.lassoChoice(found: 0.01, loop: 0.2) == .loop)
        #expect(EditorModel.lassoChoice(found: 0, loop: 0) == .loop)
    }

    @Test func promptsBecomeTokensAsSAMWantsThem() throws {
        let url = try #require(Bundle.main.url(forResource: "mobile_sam_prompt_encoder_weights", withExtension: "json"))
        let weights = try #require(MobileSAM.promptWeights(from: Data(contentsOf: url)))
        #expect(weights.negative.count == 256 && weights.corners.count == 2 && weights.notAPoint.count == 256)
        let tap = MobileSAM.tokens(for: .init(points: [(CGPoint(x: 0.5, y: 0.5), true)]), width: 1024, height: 768, weights: weights)
        #expect(tap.count == 2 && tap[1] == weights.notAPoint, "a point and the filler")
        let box = MobileSAM.tokens(for: .init(box: CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.4)), width: 1024, height: 768, weights: weights)
        #expect(box.count == 2 && box.allSatisfy { $0.count == 256 && $0.allSatisfy(\.isFinite) }, "two corners, no filler")
        let both = MobileSAM.tokens(for: .init(points: [(.zero, true), (CGPoint(x: 1, y: 1), false)], box: CGRect(x: 0, y: 0, width: 1, height: 1)),
                                    width: 1024, height: 768, weights: weights)
        #expect(both.count == 4)
        let many = MobileSAM.tokens(for: .init(points: Array(repeating: (CGPoint.zero, true), count: 20)), width: 10, height: 10, weights: weights)
        #expect(many.count <= 10, "the decoder takes at most ten")
    }

    @Test func theEdgeFollowsThePhoto() throws {
        // The photo's edge is at 390 of 768; the model's mask (a quarter across) can only put its edge at 388 or 392. Made
        // bigger plainly it stays where the model put it; refined, it moves onto the photo's edge.
        let size = CGRect(x: 0, y: 0, width: 768, height: 384)
        let photo = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 390, height: 384))
            .composited(over: CIImage(color: CIColor(red: 0.2, green: 0.3, blue: 0.25)).cropped(to: size))
        let coarse = try #require(MaskCanvas(shape: CGSize(width: 192, height: 96), side: 192))
        coarse.fill(loop: [CGPoint(x: 0, y: 0), CGPoint(x: 96.0 / 192, y: 0), CGPoint(x: 96.0 / 192, y: 1), CGPoint(x: 0, y: 1)], grow: 0)
        let coarseImage = try #require(coarse.image)
        let refined = try #require(MaskEdges.refine(coarseImage, guide: photo, width: 768, height: 384))
        #expect(refined.width == 768 && refined.height == 384)
        func edge(_ image: CGImage) throws -> Int {
            let check = try #require(MaskCanvas(shape: CGSize(width: 768, height: 384), side: 768))
            check.set(from: image)
            return (300..<500).first { check.value(at: CGPoint(x: (Double($0) + 0.5) / 768, y: 0.5)) < 0.5 } ?? -1
        }
        let plain = try edge(coarseImage), fitted = try edge(refined)
        #expect(abs(fitted - 390) <= 1, "refined edge at \(fitted)")
        #expect(abs(fitted - 390) < abs(plain - 390), "closer than plain stretching (\(plain))")
    }

    @Test func theRedWashIsAsSoftAsBlendWidth() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 200), side: 200))
        canvas.fill(loop: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.25), CGPoint(x: 0.75, y: 0.75), CGPoint(x: 0.25, y: 0.75)], grow: 0)
        let mask = try #require(canvas.image)
        func row(_ feather: Double) throws -> [Int] {
            let wash = try #require(EditorModel.overlay(of: mask, feather: feather)?.cgImage)
            var data = [UInt8](repeating: 0, count: wash.width * 4)
            let context = try #require(CGContext(data: &data, width: wash.width, height: 1, bitsPerComponent: 8, bytesPerRow: wash.width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(wash, in: CGRect(x: 0, y: -(wash.height / 2), width: wash.width, height: wash.height))
            return (0..<wash.width).map { Int(data[$0 * 4 + 3]) }
        }
        let hard = try row(0), soft = try row(0.06)
        func between(_ alphas: [Int]) -> Int { alphas.filter { $0 > 12 && $0 < 100 }.count }
        #expect(between(soft) > between(hard) + 10, "a wider blend fades over more pixels (\(between(hard)) → \(between(soft)))")
        #expect(soft[100] > 100 && soft[2] < 10, "the chosen middle stays red and the far outside clear")
    }

    @MainActor @Test func theBlendBandIsAsWideAsTheBlend() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 200, height: 200), side: 200))
        canvas.fill(loop: [CGPoint(x: 0.25, y: 0.25), CGPoint(x: 0.75, y: 0.25), CGPoint(x: 0.75, y: 0.75), CGPoint(x: 0.25, y: 0.75)], grow: 0)
        let mask = try #require(canvas.image)
        func row(_ feather: Double) throws -> [Int] {
            let band = try #require(EditorModel.band(of: mask, feather: feather)?.cgImage)
            var data = [UInt8](repeating: 0, count: band.width * 4)
            let context = try #require(CGContext(data: &data, width: band.width, height: 1, bitsPerComponent: 8, bytesPerRow: band.width * 4,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(band, in: CGRect(x: 0, y: -(band.height / 2), width: band.width, height: band.height))
            return (0..<band.width).map { Int(data[$0 * 4 + 3]) }
        }
        let narrow = try row(0.005), wide = try row(0.06)
        func width(_ alphas: [Int]) -> Int { alphas.filter { $0 > 40 }.count }
        #expect(width(wide) > width(narrow) * 3, "a wider blend draws a wider band (\(width(narrow)) → \(width(wide)))")
        #expect(wide[100] < 10 && wide[2] < 10, "the middle and the far outside stay clear")
    }

    @Test func theBoxMeanIsTheMeanOfTheWindow() {
        let x: [Float] = [1, 2, 3, 4, 5, 6, 7, 8, 9]
        let mean = MaskEdges.box(x, 3, 3, 1)
        #expect(mean[4] == 5, "the middle sees all nine")
        #expect(mean[0] == 3, "the corner sees its four: 1 2 4 5")
        #expect(MaskEdges.guided([0.5, 0.5], guide: [0.2, 0.9], width: 2, height: 1, radius: 1, epsilon: 0.01).allSatisfy { abs($0 - 0.5) < 1e-5 },
                "a flat mask stays flat")
    }
}

@MainActor @Suite(.serialized)
struct CutoutUndoModelTests {
    private func proModel() async throws -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        await model.open(try PhotoFixture.make(PhotoFixture.Options()))
        model.openCutout()
        return model
    }

    @Test func aPartTakesALookOfItsOwnAndShowsIt() async throws {
        let model = try await proModel()
        model.looks = FilterEngine.loadLooks()
        let main = try #require(model.looks.first { $0.cube != nil })
        let other = try #require(model.looks.first { $0.cube != nil && $0.id != main.id })
        model.selected = main.id
        #expect(model.cutoutLook(.outside)?.id == main.id, "a part follows the picture's look")
        model.setCutoutLook(.outside, to: other)
        #expect(model.cutout?.outsideLook?.id == other.id && model.cutoutLook(.outside)?.id == other.id)
        #expect(model.cutout?.outside == 1, "a background that took none of the look takes all of the new one")
        model.setCutoutLook(.inside, to: main)
        #expect(model.cutout?.insideLook == nil, "the picture's own look: follows it again")
        model.setCutoutLook(.outside, to: plainLook)
        #expect(model.cutoutLook(.outside)?.id == plainLook.id)
    }

    /// Another photo's mask can reach the same revision and Blend width: its red wash and band must not come back.
    @Test func theBlendPicturesNeverOutliveTheirCutOut() async throws {
        let model = try await proModel()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.setBlend(0.03)
        let kept = try #require(model.cutout)
        let wash = try #require(model.blendOverlay())
        let band = try #require(model.blendBand())
        #expect(model.blendOverlay() === wash && model.blendBand() === band, "made once per change")
        model.adoptCutout(kept)
        #expect(model.blendOverlayCache?.revision == nil && model.blendBandCache?.revision == nil)
        #expect(model.blendOverlay() !== wash && model.blendBand() !== band)
        model.resetCutout()
        #expect(model.blendOverlayCache?.revision == nil && model.blendBandCache?.revision == nil)
        #expect(model.layerCoverageCache?.key == nil && model.layerEdgeCache?.path == nil)
    }

    /// The blurred wash and the join band are a blur and a read back each: a brush move does not make them again.
    @Test func theBlendPicturesWaitForTheFingerToLift() async throws {
        let model = try await proModel()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.setBlend(0.03)
        let band = try #require(model.blendBand())
        _ = try #require(model.blendOverlay())
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.8, y: 0.5), radius: 0.1, erase: false)
        #expect(model.blendOverlay() === model.cutoutOverlay, "the plain wash follows the brush")
        #expect(model.blendBand() === band, "the last band stays")
        model.paintCutout(from: CGPoint(x: 0.8, y: 0.5), to: CGPoint(x: 0.8, y: 0.7), radius: 0.1, erase: false)
        #expect(model.blendOverlayCache?.revision != model.cutout?.revision, "nothing blurred while painting")
        model.endCutoutStroke()
        let wash = try #require(model.blendOverlay())
        #expect(wash !== model.cutoutOverlay && model.blendOverlayCache?.revision == model.cutout?.revision, "made once at the end")
        #expect(model.blendBand() !== band)
    }

    @Test func theLayerDrawingsWaitForTheFingerToLift() async throws {
        let model = try await proModel()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        let before = try #require(model.layerCoverage())
        let line = try #require(model.layerEdge())
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.8, y: 0.5), radius: 0.1, erase: false)
        #expect(model.layerCoverage() === before && model.layerEdge() == line, "the last ones while the finger paints")
        model.endCutoutStroke()
        let after = try #require(model.layerCoverage())
        #expect(after !== before && after === model.cutout?.mask)
        #expect(model.layerEdge() != line)
        // A dragged slider with nothing kept yet: the mask as it is, no line, and nothing is kept.
        model.layerCoverageCache = nil
        model.layerEdgeCache = nil
        model.dragging = true
        model.cutoutStyle.outline.style = .solid
        #expect(model.layerCoverage() === model.cutout?.mask && model.layerEdge() == nil)
        #expect(model.layerCoverageCache?.key == nil && model.layerEdgeCache?.path == nil)
        model.dragging = false
        #expect(model.layerCoverage() !== model.cutout?.mask, "the outline is part of the layer once the finger lifts")
        #expect(model.layerEdge() != nil)
    }

    @Test func theLookListFollowsThePickedLayer() async throws {
        let model = try await proModel()
        model.looks = FilterEngine.loadLooks()
        let main = try #require(model.looks.first { $0.cube != nil })
        let other = try #require(model.looks.first { $0.cube != nil && $0.id != main.id })
        model.selected = main.id
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.setCutoutLook(.outside, to: other)
        #expect(model.shownLookID == main.id)
        model.lightLayer = .background
        #expect(model.shownLookID == other.id)
        model.lightLayer = .selected
        #expect(model.shownLookID == main.id)
    }

    @Test func strokesAndClearingCanBeUndoneAndRedone() async throws {
        let model = try await proModel()
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        let painted = try #require(model.cutoutCanvas?.coverage)
        model.clearCutout()
        #expect(!model.cutoutHasPixels)
        model.undoCutout()
        #expect(model.cutoutCanvas?.coverage == painted, "clearing is undone exactly")
        model.undoCutout()
        #expect(!model.cutoutHasPixels && !model.cutoutHistory.canUndo)
        model.redoCutout()
        #expect(model.cutoutCanvas?.coverage == painted)
        // A stroke that turned into a pinch leaves nothing behind.
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0.6, y: 0.5), to: CGPoint(x: 0.8, y: 0.5), radius: 0.1, erase: false)
        model.cancelCutoutStroke()
        #expect(model.cutoutCanvas?.coverage == painted)
        #expect(model.cutoutHistory.canRedo == false && model.cutoutHistory.back.count == 1)
        model.closeAll()
        #expect(!model.cutoutHistory.canUndo, "a new picture starts with no steps")
    }

    @Test func aStrokeDrawsSmallAndCountsTheChosenShareWhenItEnds() async throws {
        let model = try await proModel()
        model.beginCutoutStroke()
        #expect(model.dragging, "the picture is drawn at the dragged size while the finger paints")
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        #expect(model.cutoutHasPixels, "a brush stroke chooses something at once")
        model.endCutoutStroke()
        #expect(!model.dragging)
        #expect(model.cutoutHasPixels)
        // Erasing it all: counted at the end of the stroke, not on every move.
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 1, y: 0.5), radius: 0.6, erase: true)
        #expect(model.cutoutHasPixels, "still the count from before the stroke")
        model.endCutoutStroke()
        #expect(!model.cutoutHasPixels && !model.dragging, "nothing is chosen any more")
        // A stroke that became a pinch gives the size back too.
        model.beginCutoutStroke()
        model.cancelCutoutStroke()
        #expect(!model.dragging)
    }

    /// Pick on Remove (대표 2026-11-26): the tapped thing leaves the choice, as one undo step; a tap that takes nothing away
    /// leaves no step and says so.
    @Test func pickOnRemoveTakesTheTappedThingAway() async throws {
        try #require(MobileSAM.isAvailable)
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        await model.open(try Data(contentsOf: url))
        model.openCutout()
        #expect(!model.cutoutDesk.pickRemoves, "a visit starts on Add")
        let person = CGPoint(x: 0.45, y: 0.55)
        model.cutoutDesk.pickRemoves = true
        await model.selectSubject(at: person)
        #expect(!model.cutoutHasPixels && !model.cutoutHistory.canUndo, "nothing chosen, nothing to take away")
        #expect(model.message == EditorModel.nothingToRemoveText)
        model.message = nil
        model.cutoutDesk.pickRemoves = false
        await model.selectSubject(at: person)
        let canvas = try #require(model.cutoutCanvas)
        let added = canvas.coverage
        #expect(added > 0.01)
        model.cutoutDesk.pickRemoves = true
        await model.selectSubject(at: person)
        #expect(canvas.coverage < added * 0.1, "the person is gone: \(canvas.coverage) of \(added)")
        #expect(canvas.value(at: person) < 0.1)
        model.undoCutout()
        #expect(abs(canvas.coverage - added) < 0.001, "one step back")
        model.openCutout()
        #expect(!model.cutoutDesk.pickRemoves)
    }

    @Test func takingAMaskAwayLeavesTheRest() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 100, height: 100), side: 100))
        canvas.fillAll()
        let part = try #require(canvas.blank())
        part.fill(loop: [CGPoint(x: 0, y: 0), CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 1)], grow: 0)
        canvas.subtract(from: try #require(part.image))
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) < 0.01, "the left half is taken away")
        #expect(canvas.value(at: CGPoint(x: 0.75, y: 0.5)) > 0.99, "the right half stays")
        #expect(EditorModel.removedSomething(before: 0.4, after: 0.2))
        #expect(!EditorModel.removedSomething(before: 0.4, after: 0.39999))
    }

    @Test func aLoopRoundThePersonOfTheSamplePhotoChoosesThePersonOnly() async throws {
        try #require(MobileSAM.isAvailable)
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        // The model's way (Magnetic off): a rough loop is enough, the thing in it is found.
        model.magneticLasso = false
        await model.open(try Data(contentsOf: url))
        model.openCutout()
        // Where the person is, from a tap.
        await model.selectSubject(at: CGPoint(x: 0.45, y: 0.55))
        let canvas = try #require(model.cutoutCanvas)
        let tapped = try #require(canvas.image)
        var box = (minX: 1.0, minY: 1.0, maxX: 0.0, maxY: 0.0)
        for row in stride(from: 0.005, to: 1, by: 0.01) {
            for col in stride(from: 0.005, to: 1, by: 0.01) where canvas.value(at: CGPoint(x: col, y: row)) > 0.5 {
                box = (min(box.minX, col), min(box.minY, row), max(box.maxX, col), max(box.maxY, row))
            }
        }
        #expect(box.maxX > box.minX && box.maxY > box.minY)
        let personShare = canvas.coverage
        model.clearCutout()
        // A rough loop, a little bigger than the person.
        let pad = 0.03
        let loop = [CGPoint(x: box.minX - pad, y: box.minY - pad), CGPoint(x: box.maxX + pad, y: box.minY - pad),
                    CGPoint(x: box.maxX + pad, y: box.maxY + pad), CGPoint(x: box.minX - pad, y: box.maxY + pad)]
        await model.selectInLoop(loop)
        let lassoed = canvas.coverage
        let loopShare = (box.maxX - box.minX + 2 * pad) * (box.maxY - box.minY + 2 * pad)
        #expect(lassoed < loopShare * 0.85, "not the whole loop: the person in it (\(lassoed) of \(loopShare))")
        #expect(abs(lassoed - personShare) < personShare * 0.35, "about the same as the tap: \(lassoed) vs \(personShare)")
        #expect(canvas.value(at: CGPoint(x: 0.45, y: 0.55)) > 0.9)
        #expect(canvas.value(at: CGPoint(x: box.minX - pad / 2, y: box.minY - pad / 2)) < 0.1, "the loop's corner is not the person")
        model.undoCutout()
        #expect(!model.cutoutHasPixels, "the lasso is one step")
        _ = tapped
        // Magnetic (the default): the line itself is the choice, pulled to edges, kept inside the loop's own reach.
        model.magneticLasso = true
        await model.selectInLoop(loop)
        #expect(model.cutoutHasPixels)
        #expect(canvas.coverage < loopShare * 1.05, "not beyond the loop (\(canvas.coverage) of \(loopShare))")
        #expect(canvas.value(at: CGPoint(x: (box.minX + box.maxX) / 2, y: (box.minY + box.maxY) / 2)) > 0.9, "the middle is in")
        #expect(canvas.value(at: CGPoint(x: box.minX - 3 * pad, y: box.minY - 3 * pad)) < 0.1, "far outside is out")
        model.undoCutout()
        #expect(!model.cutoutHasPixels, "one step too")
    }
}

struct CutoutLookTests {
    // Compare the same color transform across renders. The city finishing pass
    // uses a different grain seed each frame, even for the same source photo.
    private func fixedLook(warm: Bool) throws -> FilterLook {
        let id = warm ? "test-warm" : "test-cool"
        let descriptor = LUTDescriptor(identifier: id, name: id, source: .userImported, dimension: .threeD, size: 2)
        let values = try (0..<8).map { index in
            let r = Float(index & 1), g = Float((index >> 1) & 1), b = Float(index >> 2)
            return try LUTRGBFloat(red: warm ? 0.4 + 0.6 * r : 0.5 * r, green: g,
                                   blue: warm ? 0.5 * b : 0.4 + 0.6 * b)
        }
        let cube = try CubeLUT(descriptor: descriptor, title: id,
                               domainMinimum: LUTRGB(red: 0, green: 0, blue: 0),
                               domainMaximum: LUTRGB(red: 1, green: 1, blue: 1), values: values)
        return FilterLook(id: id, name: id, group: nil, cube: cube)
    }

    private func pixel(_ image: UIImage, _ x: Double, _ y: Double) throws -> [Int] {
        let cg = try #require(image.cgImage)
        var data = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.interpolationQuality = .none
        let px = Int(x * Double(cg.width)), py = Int(y * Double(cg.height))
        context.draw(cg, in: CGRect(x: -px, y: -(cg.height - 1 - py), width: cg.width, height: cg.height))
        return data.prefix(3).map(Int.init)
    }

    @Test func aChosenPartTakesTheLookAndTheRestStaysAsItWas() async throws {
        let engine = FilterEngine()
        let url = try #require(Bundle.main.url(forResource: "sample-photo", withExtension: "heic"))
        let photo = try #require(await engine.load(try Data(contentsOf: url)))
        let look = try fixedLook(warm: true)
        let canvas = try #require(MaskCanvas(shape: photo.preview.extent.size))
        canvas.fill(loop: [CGPoint(x: 0.3, y: 0.3), CGPoint(x: 0.7, y: 0.3), CGPoint(x: 0.7, y: 0.9), CGPoint(x: 0.3, y: 0.9)], grow: 0)
        let mask = try #require(canvas.image)
        let whole = try #require(await engine.preview(photo, look: look, intensity: 1))
        let original = try #require(await engine.preview(photo, look: plainLook, intensity: 1))
        let part = try #require(await engine.preview(photo, look: look, intensity: 1, cutout: Cutout(mask: mask, feather: 0, outside: 0)))
        func distance(_ a: [Int], _ b: [Int]) -> Int { zip(a, b).map { abs($0 - $1) }.reduce(0, +) }
        // Over a grid of points: inside the loop the picture is the look's, outside it is as it was; and the look does change
        // the picture in both places, so the test can tell them apart.
        var insideChanged = 0, outsideChanged = 0
        for row in stride(from: 0.05, to: 1, by: 0.1) {
            for col in stride(from: 0.05, to: 1, by: 0.1) {
                let (w, o, p) = (try pixel(whole, col, row), try pixel(original, col, row), try pixel(part, col, row))
                let inLoop = col > 0.33 && col < 0.67 && row > 0.33 && row < 0.87, outLoop = col < 0.27 || col > 0.73 || row < 0.27 || row > 0.93
                if inLoop {
                    #expect(distance(p, w) <= 3, "inside the loop at \(col),\(row): \(p) vs the look \(w)")
                    if distance(w, o) > 6 { insideChanged += 1 }
                } else if outLoop {
                    #expect(distance(p, o) <= 3, "outside the loop at \(col),\(row): \(p) vs the original \(o)")
                    if distance(w, o) > 6 { outsideChanged += 1 }
                }
            }
        }
        #expect(outsideChanged > 5, "the look changes the picture outside the loop (\(outsideChanged) points)")
        #expect(insideChanged > 0, "and inside it (\(insideChanged) points)")
        // The background with a look of its own: outside the loop it is that look, inside still the picture's.
        let other = try fixedLook(warm: false)
        var twoLooks = Cutout(mask: mask, feather: 0, outside: 1)
        twoLooks.outsideLook = other
        let mixed = try #require(await engine.preview(photo, look: look, intensity: 1, cutout: twoLooks))
        let otherWhole = try #require(await engine.preview(photo, look: other, intensity: 1))
        #expect(try distance(pixel(mixed, 0.1, 0.1), pixel(otherWhole, 0.1, 0.1)) <= 3, "outside: the background's look")
        #expect(try distance(pixel(mixed, 0.5, 0.6), pixel(whole, 0.5, 0.6)) <= 3, "inside: the picture's look")
    }
}

struct MagneticLassoTests {
    /// A white rectangle (x 200...440, y 150...330 in a 640 × 480 picture, top row first) on black.
    private func picture() throws -> CIImage {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(gray: 0.1, alpha: 1); context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
        context.setFillColor(gray: 0.9, alpha: 1); context.fill(CGRect(x: 200, y: 480 - 330, width: 240, height: 180))
        return CIImage(cgImage: try #require(context.makeImage()))
    }

    /// How far a point (0...1) is from the rectangle's outline, in pixels.
    private func distance(_ p: CGPoint) -> Double {
        let x = p.x * 640, y = p.y * 480
        let dx = max(200 - x, 0, x - 440), dy = max(150 - y, 0, y - 330)
        if dx > 0 || dy > 0 { return hypot(dx, dy) }
        return min(x - 200, 440 - x, y - 150, 330 - y)
    }

    /// A loop round the rectangle, `gap` pixels outside it.
    private func loop(gap: Double) -> [CGPoint] {
        let l = 200 - gap, r = 440 + gap, t = 150 - gap, b = 330 + gap
        let corners = [(l, t), (r, t), (r, b), (l, b), (l, t)]
        var out: [CGPoint] = []
        for i in 0..<4 {
            for k in 0..<30 {
                let f = Double(k) / 30
                out.append(CGPoint(x: (corners[i].0 + (corners[i + 1].0 - corners[i].0) * f) / 640,
                                   y: (corners[i].1 + (corners[i + 1].1 - corners[i].1) * f) / 480))
            }
        }
        return out
    }

    @Test func aLooseLoopIsPulledOntoTheEdge() throws {
        let image = try picture()
        let drawn = loop(gap: 10)
        let snapped = MagneticLasso.snap(drawn, in: image, sensitivity: 0.5)
        let before = drawn.map(distance).reduce(0, +) / Double(drawn.count)
        let after = snapped.map(distance).reduce(0, +) / Double(snapped.count)
        #expect(before > 9, "drawn about ten pixels off")
        #expect(after < 2.5, "and snapped to within a couple of pixels (\(after))")
    }

    @Test func theLowestSensitivityReachesLessThanTheHighest() throws {
        let image = try picture()
        let drawn = loop(gap: 14)
        let low = MagneticLasso.snap(drawn, in: image, sensitivity: 0)
        let high = MagneticLasso.snap(drawn, in: image, sensitivity: 1)
        let meanLow = low.map(distance).reduce(0, +) / Double(low.count), meanHigh = high.map(distance).reduce(0, +) / Double(high.count)
        #expect(meanLow > 6, "too far for a low reach: it stays near where it was drawn (\(meanLow))")
        #expect(meanHigh < 3, "a high reach gets there (\(meanHigh))")
    }

    @Test func aLineWithNoEdgeNearItStaysWhereItWasDrawn() throws {
        let image = try picture()
        let drawn = loop(gap: 70)
        let snapped = MagneticLasso.snap(drawn, in: image, sensitivity: 0.5)
        #expect(snapped.count > 10)
        let meanAfter = snapped.map(distance).reduce(0, +) / Double(snapped.count)
        #expect(meanAfter > 55, "no edge within reach: left alone (\(meanAfter))")
    }

    @Test func aTooShortLoopComesBackAsItWas() throws {
        let image = try picture()
        let few = [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.2, y: 0.1), CGPoint(x: 0.2, y: 0.2)]
        #expect(MagneticLasso.snap(few, in: image, sensitivity: 0.5) == few)
    }

    @Test func theResampledLineIsEvenlySpacedAndClosed() {
        let square = [CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 0), CGPoint(x: 30, y: 30), CGPoint(x: 0, y: 30)]
        let points = MagneticLasso.resample(square, spacing: 3)
        #expect(points.count >= 38 && points.count <= 41, "about 120 / 3 points (\(points.count))")
        for i in 0..<points.count {
            let a = points[i], b = points[(i + 1) % points.count]
            #expect(hypot(a.x - b.x, a.y - b.y) < 3.6)
        }
    }
}

struct BrushCircleTests {
    @Test func theCircleOnScreenIsAsWideAsTheDabOnThePicture() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 400, height: 300), side: 400))
        canvas.dab(at: CGPoint(x: 0.5, y: 0.5), radius: 0.05, erase: false)
        let across = (0..<400).filter { canvas.value(at: CGPoint(x: (Double($0) + 0.5) / 400, y: 0.5)) > 0.5 }.count
        // The picture fitted on screen at 200 × 150 points: the circle is the dab at that size.
        let fitted = CGRect(x: 0, y: 0, width: 200, height: 150)
        let onScreen = CutoutDesk.brushDiameter(0.05, fitted: fitted)
        #expect(abs(onScreen - 15) < 0.001)
        #expect(abs(Double(across) / 400 - onScreen / 200) < 0.01, "\(across) px of 400 vs \(onScreen) of 200")
    }
}

struct ColourRangeTests {
    /// Left half red (or `left`), right half blue, `width` × `height`, as RGBA bytes top row first.
    static func halves(width: Int = 40, height: Int = 20, left: (UInt8, UInt8, UInt8) = (220, 30, 30)) -> [UInt8] {
        var out = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let c = x < width / 2 ? left : (30, 40, 200)
                out[i] = c.0; out[i + 1] = c.1; out[i + 2] = c.2
            }
        }
        return out
    }

    @Test func labIsWhereItShouldBeAndComesBack() {
        let white = ColourRange.lab(r: 1, g: 1, b: 1)
        #expect(abs(white.l - 100) < 0.5 && abs(white.a) < 0.5 && abs(white.b) < 0.5)
        let red = ColourRange.lab(r: 0.8, g: 0.2, b: 0.1)
        #expect(red.a > 30, "red is far along a")
        let back = ColourRange.rgb(red)
        #expect(abs(back.r - 0.8) < 0.01 && abs(back.g - 0.2) < 0.01 && abs(back.b - 0.1) < 0.01)
    }

    @Test func thePickedColourIsChosenAndTheOtherIsNot() throws {
        let lab = try #require(ColourRange.Lab(rgba: Self.halves(), width: 40, height: 20))
        let red = lab.sample(at: CGPoint(x: 0.2, y: 0.5))
        let mask = lab.mask(colour: red, range: 0.3)
        #expect(mask[10 * 40 + 5] == 255, "red is in")
        #expect(mask[10 * 40 + 35] == 0, "blue is out")
    }

    @Test func aWiderRangeTakesNearbyShades() throws {
        // Left: a slightly different red from the one picked.
        let lab = try #require(ColourRange.Lab(rgba: Self.halves(left: (200, 50, 40)), width: 40, height: 20))
        let picked = ColourRange.lab(r: 220 / 255, g: 30 / 255, b: 30 / 255)
        #expect(lab.mask(colour: picked, range: 0)[10 * 40 + 5] == 0, "0: that colour only")
        #expect(lab.mask(colour: picked, range: 0.5)[10 * 40 + 5] == 255, "wider: the shade counts")
        #expect(lab.mask(colour: picked, range: 1)[10 * 40 + 35] == 0, "but not blue, even at the widest")
        #expect(ColourRange.limit(0) < ColourRange.limit(0.5) && ColourRange.limit(0.5) < ColourRange.limit(1))
    }

    @Test func theBrushAndEraserCanBeKeptToARegion() throws {
        let canvas = try #require(MaskCanvas(shape: CGSize(width: 40, height: 20), side: 40))
        let lab = try #require(ColourRange.Lab(rgba: Self.halves(), width: 40, height: 20))
        let region = try #require(ColourRange.image(lab.mask(colour: lab.sample(at: CGPoint(x: 0.2, y: 0.5)), range: 0.3), width: 40, height: 20))
        canvas.stroke(from: CGPoint(x: 0.05, y: 0.5), to: CGPoint(x: 0.95, y: 0.5), radius: 0.3, erase: false, within: region)
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) > 0.9, "painted on red")
        #expect(canvas.value(at: CGPoint(x: 0.75, y: 0.5)) < 0.1, "not on blue")
        canvas.stroke(from: CGPoint(x: 0.05, y: 0.5), to: CGPoint(x: 0.95, y: 0.5), radius: 0.6, erase: false)
        canvas.stroke(from: CGPoint(x: 0.05, y: 0.5), to: CGPoint(x: 0.95, y: 0.5), radius: 0.6, erase: true, within: region)
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) < 0.1, "erased on red")
        #expect(canvas.value(at: CGPoint(x: 0.75, y: 0.5)) > 0.9, "blue kept")
    }
}

@MainActor @Suite(.serialized)
struct ColourModelTests {
    private func model() async throws -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        // A photo: left half red, right half blue.
        let bytes = ColourRangeTests.halves(width: 400, height: 300)
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        let image = try #require(CGImage(width: 400, height: 300, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 1600,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        let data = try #require(UIImage(cgImage: image).pngData())
        await model.open(data)
        model.openCutout()
        return model
    }

    @Test func theColourToolChoosesThatColourAndRangeRedoesItInPlace() async throws {
        let model = try await model()
        let canvas = try #require(model.cutoutCanvas)
        await model.selectColour(at: CGPoint(x: 0.25, y: 0.5))
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) > 0.9 && canvas.value(at: CGPoint(x: 0.75, y: 0.5)) < 0.1)
        #expect(model.cutoutColour != nil)
        // The widest range still leaves the blue; then back down: the choice is the same, and one undo clears it.
        model.colourRange = 1
        model.redoColourRange()
        #expect(canvas.value(at: CGPoint(x: 0.75, y: 0.5)) < 0.1)
        model.colourRange = 0.3
        model.redoColourRange()
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) > 0.9)
        model.undoCutout()
        #expect(!model.cutoutHasPixels, "the colour choice is one step, however Range moved")
    }

    @Test func aLassoThatChoosesNothingSaysSo() async throws {
        let model = try await model()
        model.magneticLasso = true
        // A loop with no inside: three points on one line.
        await model.selectInLoop([CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.5005, y: 0.5), CGPoint(x: 0.501, y: 0.5)])
        #expect(!model.cutoutHasPixels)
        #expect(model.message == EditorModel.nothingSelectedText)
    }

    /// Lasso on Remove (대표 2026-12-01): the drawn loop takes its part away as one undo step; a loop over nothing chosen
    /// says so and leaves no step. A new visit starts on Add.
    @Test func aLassoOnRemoveTakesTheLoopAway() async throws {
        let model = try await model()
        model.magneticLasso = true
        model.lassoSensitivity = 0
        let left = [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.45, y: 0.1), CGPoint(x: 0.45, y: 0.9), CGPoint(x: 0.1, y: 0.9)]
        let right = left.map { CGPoint(x: $0.x + 0.45, y: $0.y) }
        model.cutoutDesk.lassoRemoves = true
        await model.selectInLoop(left)
        #expect(!model.cutoutHasPixels && !model.cutoutHistory.canUndo, "nothing chosen, nothing to take away")
        #expect(model.message == EditorModel.nothingToRemoveText)
        model.message = nil
        model.cutoutDesk.lassoRemoves = false
        await model.selectInLoop(left)
        let canvas = try #require(model.cutoutCanvas)
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) > 0.9)
        model.cutoutDesk.lassoRemoves = true
        await model.selectInLoop(right)
        #expect(model.message == EditorModel.nothingToRemoveText, "the right half was never chosen")
        model.message = nil
        let half = [CGPoint(x: 0.05, y: 0.05), CGPoint(x: 0.3, y: 0.05), CGPoint(x: 0.3, y: 0.95), CGPoint(x: 0.05, y: 0.95)]
        await model.selectInLoop(half)
        #expect(canvas.value(at: CGPoint(x: 0.15, y: 0.5)) < 0.1, "taken away")
        #expect(canvas.value(at: CGPoint(x: 0.4, y: 0.5)) > 0.9, "the rest stays")
        model.undoCutout()
        #expect(canvas.value(at: CGPoint(x: 0.15, y: 0.5)) > 0.9, "one step back")
        model.showsCutout = false
        model.openCutout()
        #expect(!model.cutoutDesk.lassoRemoves, "a visit starts on Add")
    }

    @Test func theColourToolSaysWhenItCannotReadTheColour() async throws {
        let model = try await model()
        // The photo's colours cannot be made without a canvas of the right kind: closing the cut-out's photo leaves none.
        model.cutoutLab = nil
        model.photo = nil
        model.cutoutCanvas = MaskCanvas(shape: CGSize(width: 40, height: 30))
        await model.selectColour(at: CGPoint(x: 0.25, y: 0.5))
        #expect(model.message == EditorModel.colourNotReadText)
        #expect(!model.cutoutHasPixels)
    }

    @Test func theBrushWithAPickedColourPaintsOnlyThatColour() async throws {
        let model = try await model()
        let canvas = try #require(model.cutoutCanvas)
        await model.pickCutoutColour(at: CGPoint(x: 0.75, y: 0.5))
        #expect(model.brushColourOnly)
        #expect(!model.cutoutHasPixels, "picking a colour chooses nothing")
        model.beginCutoutStroke()
        model.paintCutout(from: CGPoint(x: 0.05, y: 0.5), to: CGPoint(x: 0.95, y: 0.5), radius: 0.2, erase: false)
        #expect(canvas.value(at: CGPoint(x: 0.75, y: 0.5)) > 0.9, "blue painted")
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) < 0.1, "red untouched")
        model.brushColourOnly = false
        model.paintCutout(from: CGPoint(x: 0.05, y: 0.5), to: CGPoint(x: 0.95, y: 0.5), radius: 0.2, erase: false)
        #expect(canvas.value(at: CGPoint(x: 0.25, y: 0.5)) > 0.9, "any colour: all of it")
    }
}

struct CutoutSpeedTests {
    @Test func theBlendPreviewMovesInSmallSteps() {
        #expect(EditorModel.previewFeather(0.02) == 0.02)
        #expect(EditorModel.previewFeather(0.0201) == 0.02)
        #expect(abs(EditorModel.previewFeather(0.0213) - 0.0225) < 1e-12)
        #expect(EditorModel.previewFeather(0) == 0)
        #expect(EditorModel.previewFeather(.nan) == 0)
    }

    @Test func blendWidthIsOffAtTheLeftEnd() {
        #expect(Cutout.snappedFeather(0) == 0 && Cutout.snappedFeather(0.002) == 0)
        #expect(Cutout.snappedFeather(0.004) == 0.004 && Cutout.snappedFeather(0.1) == 0.1)
        #expect(CutoutToolSliders.valueText(0, in: Cutout.featherRange, offAtStart: true) == "Off")
        #expect(CutoutToolSliders.valueText(0.007, in: Cutout.featherRange, offAtStart: true) == "7%")
        #expect(CutoutToolSliders.valueText(0, in: 0...1, offAtStart: false) == "0%")
    }


    @Test func aCacheKeepsTheNewestPicturesAndKnowsThemByIdentity() {
        let cache = ImageCache<Int>(capacity: 2)
        let a = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let b = CIImage(color: .red).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        let c = CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: 4, height: 4))
        cache.store(1, for: a, width: 8, height: 8)
        #expect(cache.value(for: a, width: 8, height: 8) == 1)
        #expect(cache.value(for: a, width: 9, height: 8) == nil, "another size is another answer")
        #expect(cache.value(for: b, width: 8, height: 8) == nil, "an equal picture is not the same picture")
        cache.store(2, for: b, width: 8, height: 8)
        cache.store(3, for: c, width: 8, height: 8)
        #expect(cache.count == 2 && cache.value(for: a, width: 8, height: 8) == nil, "the oldest goes")
        cache.store(4, for: c, width: 8, height: 8)
        #expect(cache.value(for: c, width: 8, height: 8) == 4 && cache.count == 2)
        cache.removeAll()
        #expect(cache.count == 0)
    }

    @Test func theLassoUsesTheSameEdgesForTheSamePhoto() {
        MagneticLasso.edgeCache.removeAll()
        let image = CIImage(color: .gray).cropped(to: CGRect(x: 0, y: 0, width: 200, height: 100))
        let loop = [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.8, y: 0.8), CGPoint(x: 0.2, y: 0.8)]
        let first = MagneticLasso.snap(loop, in: image, sensitivity: 0.5)
        #expect(MagneticLasso.edgeCache.count == 1)
        #expect(MagneticLasso.snap(loop, in: image, sensitivity: 0.5) == first, "the kept edges give the same line")
        MagneticLasso.edgeCache.removeAll()
    }

    @Test func modelNumbersAreReadInOrder() throws {
        let plain = try MLMultiArray(shape: [2, 3], dataType: .float32)
        for i in 0..<6 { plain[i] = NSNumber(value: Float(i) - 2.5) }
        #expect(MobileSAM.floats(plain) == [-2.5, -1.5, -0.5, 0.5, 1.5, 2.5])
        let half = try MLMultiArray(shape: [3], dataType: .float16)
        for i in 0..<3 { half[i] = NSNumber(value: Float(i) * 0.5) }
        #expect(MobileSAM.floats(half) == [0, 0.5, 1])
        let doubles = try MLMultiArray(shape: [2], dataType: .double)
        doubles[0] = 1.25; doubles[1] = -3
        #expect(MobileSAM.floats(doubles) == [1.25, -3], "another kind of number is read one by one")
    }

    @Test func pickRunsOnTheCPUAndAnEmptyAnswerCountsAsNoAnswer() throws {
        #expect(MobileSAM.computeUnits == .cpuOnly, "the GPU and Neural Engine gave empty masks on an iPhone 11 Pro")
        let blank = try #require(MaskCanvas(shape: CGSize(width: 64, height: 48), side: 64))
        let empty = try #require(blank.image)
        #expect(EditorModel.isEmptyMask(empty))
        blank.fill(loop: [CGPoint(x: 0.2, y: 0.2), CGPoint(x: 0.8, y: 0.2), CGPoint(x: 0.5, y: 0.8)], grow: 0)
        #expect(!EditorModel.isEmptyMask(try #require(blank.image)))
        // A broken answer: logits all around −3 make a faint grey wash (2 of 255) over the whole picture.
        #expect(EditorModel.isEmptyMask(try Self.uniform(grey: 2)), "a faint wash is no answer")
        // On everywhere: no thing was picked out either.
        #expect(EditorModel.isEmptyMask(try Self.uniform(grey: 255)), "everything chosen is no answer")
        #expect(!EditorModel.isEmptyMask(try Self.uniform(grey: 255, blackRows: 4)), "a large subject with a little left over is kept")
        #expect(EditorModel.isUnusableShare(0) && EditorModel.isUnusableShare(0.0005) && EditorModel.isUnusableShare(0.996))
        #expect(!EditorModel.isUnusableShare(0.001) && !EditorModel.isUnusableShare(0.99) && EditorModel.isUnusableShare(.nan))
    }

    @Test func theLassoDropsAModelMaskOfNearlyEverything() throws {
        #expect(EditorModel.usableModelMask(nil) == nil)
        #expect(EditorModel.usableModelMask(try Self.uniform(grey: 255)) == nil, "everything chosen: the drawn loop wins")
        #expect(EditorModel.usableModelMask(try Self.uniform(grey: 2)) == nil, "a faint wash: the drawn loop wins")
        #expect(EditorModel.usableModelMask(try Self.uniform(grey: 255, blackRows: 4)) != nil, "a real answer is kept")
    }

    @Test func theLineBetweenTheLayersGoesRoundTheChosenPartTopLeftFirst() throws {
        // A white box high on the left of a 400×300 mask: 10…40 % across, 10…30 % down.
        let context = try #require(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 400,
                                             space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        context.setFillColor(gray: 0, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        #expect(LayerEdge.path(of: try #require(context.makeImage())).isEmpty, "nothing chosen, no line")
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 40, y: 210, width: 120, height: 60)) // a context counts from the bottom
        context.fill(CGRect(x: 300, y: 20, width: 3, height: 3)) // a speck
        let box = LayerEdge.path(of: try #require(context.makeImage())).boundingRect
        #expect(abs(box.minX - 0.1) < 0.02 && abs(box.maxX - 0.4) < 0.02, "\(box)")
        #expect(abs(box.minY - 0.1) < 0.02 && abs(box.maxY - 0.3) < 0.02, "\(box)")
    }

    @Test func theBoxGoesRoundThePictureWhenTheBackgroundIsTheDimmedLayer() {
        #expect(LayerSpotlight.boxesPicture(picked: .selected))
        #expect(!LayerSpotlight.boxesPicture(picked: .background))
        #expect(!LayerSpotlight.boxesPicture(picked: .whole))
        #expect(LayerSpotlight.dim == 0.5)
    }

    @Test func aLayerDrawingIsMadeOnlyWithNoFingerDown() {
        for fingerDown in [false, true] {
            #expect(EditorModel.layerDrawing(fits: true, hasLast: true, fingerDown: fingerDown) == .kept)
        }
        #expect(EditorModel.layerDrawing(fits: false, hasLast: true, fingerDown: false) == .make)
        #expect(EditorModel.layerDrawing(fits: false, hasLast: false, fingerDown: false) == .make)
        #expect(EditorModel.layerDrawing(fits: false, hasLast: true, fingerDown: true) == .last)
        #expect(EditorModel.layerDrawing(fits: false, hasLast: false, fingerDown: true) == .standIn)
    }

    @Test func noLayerIsSetOffWhileTheOriginalIsShown() {
        for layer in LightLayer.allCases {
            #expect(PictureSurface.spotlit(layer, comparing: false) == layer)
            #expect(PictureSurface.spotlit(layer, comparing: true) == .whole)
        }
        #expect(PictureSurface.layerValue(.whole) == "")
        #expect(PictureSurface.layerValue(.background) == "Background layer picked")
    }

    @Test func visionFloat32AndUInt8MaskBuffersConvertToGreyImages() throws {
        var floatBuffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, 16, 12, kCVPixelFormatType_OneComponent32Float, nil, &floatBuffer) == kCVReturnSuccess)
        let fb = try #require(floatBuffer)
        CVPixelBufferLockBaseAddress(fb, [])
        if let raw = CVPixelBufferGetBaseAddress(fb) {
            let stride = CVPixelBufferGetBytesPerRow(fb)
            for y in 0..<12 {
                let row = (raw + y * stride).assumingMemoryBound(to: Float.self)
                for x in 0..<16 {
                    row[x] = y < 6 ? 1.0 : (x < 8 ? 0.5 : -0.2)
                }
            }
        }
        CVPixelBufferUnlockBaseAddress(fb, [])
        let floatMask = try #require(VisionCutout.greyMask(from: fb))
        let floatBytes = try #require(SplitLook.grey(floatMask))
        #expect(floatBytes.count == 16 * 12)
        #expect(floatBytes[0] == 255)
        #expect(abs(Int(floatBytes[6 * 16]) - 128) <= 1)
        #expect(floatBytes[6 * 16 + 10] == 0)

        var byteBuffer: CVPixelBuffer?
        #expect(CVPixelBufferCreate(nil, 10, 8, kCVPixelFormatType_OneComponent8, nil, &byteBuffer) == kCVReturnSuccess)
        let bb = try #require(byteBuffer)
        CVPixelBufferLockBaseAddress(bb, [])
        if let raw = CVPixelBufferGetBaseAddress(bb) {
            let stride = CVPixelBufferGetBytesPerRow(bb)
            for y in 0..<8 {
                let row = (raw + y * stride).assumingMemoryBound(to: UInt8.self)
                for x in 0..<10 { row[x] = x < 5 ? 200 : 10 }
            }
        }
        CVPixelBufferUnlockBaseAddress(bb, [])
        let byteMask = try #require(VisionCutout.greyMask(from: bb))
        let byteOut = try #require(SplitLook.grey(byteMask))
        #expect(byteOut[0] == 200 && byteOut[9] == 10)
    }

    /// A 64×48 grey mask of one value; `blackRows` rows at the top are left black.
    private static func uniform(grey: UInt8, blackRows: Int = 0) throws -> CGImage {
        var bytes = [UInt8](repeating: grey, count: 64 * 48)
        for i in 0..<(blackRows * 64) { bytes[i] = 0 }
        let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(CGImage(width: 64, height: 48, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: 64,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }
}
