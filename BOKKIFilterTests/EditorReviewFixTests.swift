import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

/// Review findings of 2026-11-28: a cancelled open, a developed RAW saved untouched, the hexagon cells at the border, and a
/// deleted look still held by a batch's edits.
extension ProjectsDisk {
@MainActor @Suite(.serialized)
struct EditorReviewFixTests {
    private func sandbox() -> () -> Void {
        let saved = Projects.root
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("review-fix-test-\(UUID().uuidString)", isDirectory: true)
        Projects.root = root
        return { Projects.root = saved; try? FileManager.default.removeItem(at: root) }
    }

    private func model() async -> EditorModel {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = Store(clock: { now }, floor: .memory(),
                          entitlements: { Store.Entitlements(trialStart: nil, unlocked: true) }, trustedTime: { nil })
        await store.refreshEntitlements()
        let model = EditorModel(store: store, defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!)
        model.looks = FilterEngine.loadLooks() + [UserLooks.customLook]
        return model
    }

    private func photos(_ count: Int) throws -> [ImportedItem] {
        try (0..<count).map { _ in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("source-\(UUID().uuidString).jpg")
            try PhotoFixture.make(PhotoFixture.Options()).write(to: url)
            return .file(url)
        }
    }

    private func step(_ model: EditorModel, _ by: Int) async {
        model.stepItem(by)
        await model.previewTask?.value
    }

    private func separate(_ model: EditorModel) {
        model.openCutout()
        model.paintCutout(from: CGPoint(x: 0.2, y: 0.5), to: CGPoint(x: 0.4, y: 0.5), radius: 0.1, erase: false)
        model.showsCutout = false
    }

    // MARK: 1. A cancelled import does not leave its photo half shown

    @Test func aPhotoShownByACancelledImportIsDrawnWholeWithItsRow() async throws {
        let reference = await model()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        let plain = try #require(await reference.engine.load(data))
        await reference.show(plain)
        let expected = reference.thumbnails.count
        #expect(expected > 0)

        let model = await model()
        let loaded = try #require(await model.engine.load(data))
        // Cancelled before it even starts: the photo becomes the open one, so it must come out whole.
        let task = Task { await model.show(loaded) }
        task.cancel()
        await task.value
        #expect(model.photo != nil)
        #expect(model.original != nil, "the picture is not left blank")
        #expect(model.thumbnails.count == expected, "the row of looks is not left half drawn")
    }

    @Test func aNewerOpenStillStopsTheOneBefore() async throws {
        let model = await model()
        let data = try PhotoFixture.make(PhotoFixture.Options())
        let first = try #require(await model.engine.load(data))
        let token = model.openingSerial
        model.openingSerial += 1
        await model.show(first, token: token)
        #expect(model.photo == nil && model.original == nil)
    }

    // MARK: 2. A developed RAW is saved as it is on screen

    @Test func onlyARawDevelopedAsItOpensIsHandedBackAsTheFile() {
        #expect(FilterEngine.keepsRawFile(nil), "not a RAW")
        #expect(FilterEngine.keepsRawFile(.standard))
        var boosted = RawDevelopParams.standard
        boosted.boostAmount = 0.05
        #expect(!FilterEngine.keepsRawFile(boosted))
        var flat = RawDevelopParams.standard
        flat.boostAmount = 0
        #expect(!FilterEngine.keepsRawFile(flat))
        var same = RawDevelopParams.standard
        same.boostAmount = RawDevelopParams.defaultBoost
        #expect(FilterEngine.keepsRawFile(same))
    }

    // MARK: 3. Cell blurs hold the border on an odd canvas

    @Test(arguments: [BlurKind.pixel, .hexagon, .crystallize])
    func cellBlursLeaveNoClearPixelAtTheEdge(_ kind: BlurKind) {
        let canvas = CGRect(x: 0, y: 0, width: 37, height: 23)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        let flat = CIImage(color: CIColor(red: 0.5, green: 0.6, blue: 0.7)).cropped(to: canvas)
        let width = Int(canvas.width), height = Int(canvas.height)
        for strength in [0.4, 0.7, 1.0] {
            let out = kind.apply(to: flat, strength: strength, canvas: canvas)
            var data = [UInt8](repeating: 0, count: width * height * 4)
            context.render(out, toBitmap: &data, rowBytes: width * 4, bounds: canvas, format: .RGBA8, colorSpace: nil)
            var clear = 0
            for y in 0..<height {
                for x in 0..<width where x == 0 || y == 0 || x == width - 1 || y == height - 1 {
                    if data[(y * width + x) * 4 + 3] != 255 { clear += 1 }
                }
            }
            #expect(clear == 0, "\(kind.title) at \(strength): \(clear) edge pixels not opaque")
        }
    }

    // MARK: 4. A deleted look is not left on a batch's edits

    @Test func deletingALookTakesItOffEveryEditOfTheBatch() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(3))
        let looks = model.looks.filter { $0.cube != nil && $0.id != plainLook.id }
        let (a, b, c) = (looks[0], looks[1], looks[2])
        // Photo 1: its own look c, the outside b; the rest of the batch shares a.
        model.selected = a.id
        separate(model)
        model.setCutoutLook(.outside, to: b)
        model.selected = c.id
        await step(model, 1)
        await step(model, 1)
        // Photo 3 (open): the inside b, the shared a.
        model.selected = a.id
        separate(model)
        model.setCutoutLook(.inside, to: b)
        let first = model.batch[0].id
        #expect(model.sharedChoice?.lookID == a.id)
        #expect(model.photoEdits[first]?.cutout?.outsideLook?.id == b.id)

        model.remove(b)
        #expect(model.cutout?.insideLook?.id == plainLook.id)
        #expect(model.photoEdits[first]?.cutout?.outsideLook?.id == plainLook.id)
        #expect(model.photoEdits[first]?.choice.lookID == c.id, "another look is left alone")

        model.remove(a)
        #expect(model.selected == plainLook.id)
        #expect(model.sharedChoice?.lookID == plainLook.id)

        model.remove(c)
        #expect(model.photoEdits[first]?.choice.lookID == plainLook.id)
        let edits = model.batchEdits()
        let used = [edits.common.lookID] + edits.own.values.flatMap {
            [$0.choice.lookID, $0.cutout?.insideLook?.id, $0.cutout?.outsideLook?.id].compactMap { $0 }
        }
        #expect(!used.contains { [a.id, b.id, c.id].contains($0) })
    }

    @Test func aKeptEditWhoseLookIsGoneOpensWithThePlainOne() async throws {
        let undo = sandbox()
        defer { undo() }
        let model = await model()
        await model.open(items: try photos(2))
        let looks = model.looks.filter { $0.cube != nil && $0.id != plainLook.id }
        model.selected = looks[0].id
        separate(model)
        model.selected = looks[1].id
        await step(model, 1)
        let first = model.batch[0].id
        // Taken out of the list some other way than `remove` (a market look withdrawn, say).
        model.looks.removeAll { $0.id == looks[1].id }
        await step(model, -1)
        #expect(model.activeCutout != nil)
        #expect(model.selected == plainLook.id)
        #expect(model.batchEdits().own[first]?.choice.lookID == plainLook.id, "a save takes what is on screen")
    }
}
}
