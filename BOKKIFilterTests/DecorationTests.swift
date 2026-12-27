import AVFoundation
import CoreGraphics
import CoreImage
import CoreMedia
import Foundation
import ImageIO
import Testing
@testable import BOKKIFilter

/// Words, stickers, drawing and frames: the arithmetic that puts them on the screen and on the saved photo.
struct DecorationTests {
    @Test func movieReusesOnlyTheCurrentVisibleStack() throws {
        #expect(Decoration.itemLimit <= UInt64.bitWidth)
        var item = DecorItem(content: .sticker(.star), size: 0.3, colour: .white)
        item.timeRange = DecorTimeRange(start: 1, end: 3)
        var later = DecorItem(content: .sticker(.square), size: 0.4, colour: .white)
        later.timeRange = DecorTimeRange(start: 2, end: 4)
        var compositor = try #require(VideoDecorCompositor(decoration: Decoration(items: [item, later]),
                                                            uprightSize: CGSize(width: 320, height: 180)))
        let empty = try compositor.overlay(at: 0)
        let firstImage = try compositor.overlay(at: 1)
        let first = try #require(firstImage)
        let same = try compositor.overlay(at: 1.5)
        let bothImage = try compositor.overlay(at: 2.5)
        let both = try #require(bothImage)
        let lastImage = try compositor.overlay(at: 3.5)
        let last = try #require(lastImage)
        let after = try compositor.overlay(at: 5)
        #expect(empty == nil && after == nil)
        #expect(first === same)
        #expect(first !== both && both !== last)
    }

    // MARK: Frames

    @Test func noFrameKeepsThePhotoAsItIs() {
        let layout = FrameLayout.make(photo: CGSize(width: 400, height: 300), frame: nil)
        #expect(layout.canvas == CGSize(width: 400, height: 300))
        #expect(layout.photo == CGRect(x: 0, y: 0, width: 400, height: 300))
    }

    @Test func framesAddMarginsFromTheShortSideAndNeverScaleThePhoto() {
        let photo = CGSize(width: 4000, height: 3000)
        for style in FrameStyle.allCases {
            let layout = FrameLayout.make(photo: photo, frame: style)
            #expect(layout.photo.size == photo)
            let m = style.margins
            func px(_ share: Double) -> Double { (3000 * share).rounded() }
            #expect(abs(Double(layout.photo.minX) - px(m.left)) < 0.001)
            #expect(abs(Double(layout.photo.minY) - px(m.top)) < 0.001)
            #expect(abs(Double(layout.canvas.width) - (4000 + px(m.left) + px(m.right))) < 0.001)
            #expect(abs(Double(layout.canvas.height) - (3000 + px(m.top) + px(m.bottom))) < 0.001)
        }
        // A Polaroid's chin is the deepest edge.
        let polaroid = FrameLayout.make(photo: photo, frame: .polaroid)
        #expect(polaroid.canvas.height - polaroid.photo.maxY > polaroid.photo.minY * 3)
    }

    @Test func aScaledLayoutKeepsItsProportions() {
        let layout = FrameLayout.make(photo: CGSize(width: 1000, height: 1500), frame: .shotInfo)
        let small = layout.scaled(0.25)
        #expect(abs(small.canvas.width - layout.canvas.width * 0.25) < 0.001)
        #expect(abs(small.photo.minY - layout.photo.minY * 0.25) < 0.001)
        #expect(abs(small.photo.height - 375) < 0.001)
    }

    // MARK: Placing items

    @Test func unitPointsMapToPixelsAndBack() {
        let photo = CGRect(x: 40, y: 60, width: 800, height: 600)
        let p = DecorGeometry.point(CGPoint(x: 0.25, y: 0.5), in: photo)
        #expect(p == CGPoint(x: 240, y: 360))
        let back = DecorGeometry.unit(p, in: photo)
        #expect(abs(back.x - 0.25) < 1e-9 && abs(back.y - 0.5) < 1e-9)
        #expect(DecorGeometry.length(0.1, in: photo) == 60)
    }

    /// The same item lands in the same place, at the same share of the photo, on the screen's small picture and on the file.
    @Test func overlayTransformScalesWithTheOutput() {
        let full = FrameLayout.make(photo: CGSize(width: 4032, height: 3024), frame: .polaroid)
        let screen = full.scaled(390.0 / full.canvas.width)
        let item = DecorItem(content: .sticker(.star), center: CGPoint(x: 0.3, y: 0.7), size: 0.2, rotation: 0.5, colour: .white)
        let k = screen.canvas.width / full.canvas.width
        let corner = CGPoint(x: 10, y: -5)
        let onFile = corner.applying(DecorGeometry.transform(center: item.center, rotation: item.rotation, in: full.photo))
        let onScreen = CGPoint(x: corner.x * k, y: corner.y * k)
            .applying(DecorGeometry.transform(center: item.center, rotation: item.rotation, in: screen.photo))
        #expect(abs(onScreen.x - onFile.x * k) < 0.01)
        #expect(abs(onScreen.y - onFile.y * k) < 0.01)
        #expect(abs(DecorGeometry.length(item.size, in: screen.photo) - DecorGeometry.length(item.size, in: full.photo) * k) < 0.01)
    }

    @Test func theCornerHandleSizesAndTurns() {
        let c = CGPoint(x: 100, y: 100)
        let bigger = DecorGeometry.handleChange(center: c, start: CGPoint(x: 150, y: 100), now: CGPoint(x: 200, y: 100))
        #expect(abs(bigger.scale - 2) < 1e-9 && abs(bigger.rotation) < 1e-9)
        let turned = DecorGeometry.handleChange(center: c, start: CGPoint(x: 150, y: 100), now: CGPoint(x: 100, y: 150))
        #expect(abs(turned.scale - 1) < 1e-9 && abs(turned.rotation - .pi / 2) < 1e-9)
        // A finger on the middle changes nothing.
        let still = DecorGeometry.handleChange(center: c, start: c, now: CGPoint(x: 300, y: 300))
        #expect(still.scale == 1 && still.rotation == 0)
    }

    @Test func sizesStayInRange() {
        #expect(DecorGeometry.pinched(0.1, by: 2) == 0.2)
        #expect(DecorGeometry.pinched(0.1, by: 100) == DecorItem.sizeRange.upperBound)
        #expect(DecorGeometry.pinched(0.1, by: 0.001) == DecorItem.sizeRange.lowerBound)
        #expect(DecorGeometry.pinched(0.1, by: .nan) == 0.1)
        #expect(DecorGeometry.clampedCenter(CGPoint(x: 5, y: -5)) == CGPoint(x: 1.2, y: -0.2))
    }

    @Test func touchingATurnedItem() {
        let t = CGAffineTransform(translationX: 100, y: 100).rotated(by: .pi / 4)
        let size = CGSize(width: 100, height: 20)
        #expect(DecorGeometry.contains(CGPoint(x: 100, y: 100), size: size, transform: t))
        // Along the turned long side, not along the screen's x.
        #expect(DecorGeometry.contains(CGPoint(x: 130, y: 130), size: size, transform: t))
        #expect(!DecorGeometry.contains(CGPoint(x: 140, y: 100), size: size, transform: t))
    }

    @Test func newThingsDoNotLandOnEachOther() {
        let first = DecorDesk.freeSpot(after: [])
        #expect(first == CGPoint(x: 0.5, y: 0.5))
        let second = DecorDesk.freeSpot(after: [first])
        #expect(second != first)
        #expect(DecorDesk.freeSpot(after: [first, second]) != second)
    }

    @Test func brushSizesGrowWithTheSlider() {
        let widths = stride(from: 0.0, through: 1.0, by: 0.1).map(DoodleStroke.width(forSlider:))
        #expect(zip(widths, widths.dropFirst()).allSatisfy { $0 < $1 })
        #expect(widths.first == 0.004)
        #expect(abs((widths.last ?? 0) - 0.054) < 1e-9)
        #expect(DoodleStroke.width(forSlider: .nan) == DoodleStroke.width(forSlider: 0.3))
    }

    @Test func longerWordsHaveAWiderBox() {
        let photo = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        func box(_ s: String, _ style: TextStyle = .plain) -> CGSize {
            DecorRenderer.box(of: DecorItem(content: .text(s, font: .classic, style: style), size: 0.1, colour: .white), photo: photo)
        }
        #expect(box("Hello Busan").width > box("Hi").width)
        #expect(box("Two\nlines").height > box("One").height * 1.5)
        #expect(box("Hi", .label).width > box("Hi").width)
        let arrow = DecorRenderer.box(of: DecorItem(content: .sticker(.arrow), size: 0.2, colour: .white), photo: photo)
        #expect(arrow == CGSize(width: 200, height: 124))
    }

    // MARK: Values from a file

    @Test func aDecorationSurvivesBeingWrittenAndRead() throws {
        var deco = Decoration()
        deco.items = [DecorItem(content: .text("Hi", font: .script, style: .outline), center: CGPoint(x: 0.2, y: 0.3), size: 0.1,
                                rotation: 0.4, colour: DecorColor.swatches[3]),
                      DecorItem(content: .sticker(.thought), size: 0.3, colour: .white)]
        deco.strokes = [DoodleStroke(brush: .highlighter, colour: .black, width: 0.02, points: [.zero, CGPoint(x: 1, y: 1)])]
        deco.frame = .film
        let read = try JSONDecoder().decode(Decoration.self, from: JSONEncoder().encode(deco))
        #expect(read == deco)
    }

    @Test func numbersFromAFileAreKeptInRange() {
        var deco = Decoration()
        deco.items = [DecorItem(content: .text(String(repeating: "a", count: 999), font: .classic, style: .plain),
                                center: CGPoint(x: CGFloat.nan, y: 3), size: 99, rotation: .infinity,
                                colour: DecorColor(red: 7, green: -1, blue: Double.nan))]
        deco.strokes = [DoodleStroke(brush: .pen, colour: .white, width: 5, points: [CGPoint(x: 9, y: CGFloat.nan), CGPoint(x: 0.5, y: 0.5)]),
                        DoodleStroke(brush: .pen, colour: .white, width: 0.01, points: [])]
        let clean = deco.sanitized
        let item = clean.items[0]
        #expect(item.text?.count == DecorItem.textLimit)
        #expect(item.center == CGPoint(x: 0.5, y: 0.5))
        #expect(item.size == DecorItem.sizeRange.upperBound)
        #expect(item.rotation == 0)
        #expect(item.colour == DecorColor(red: 1, green: 0, blue: 1))
        #expect(clean.strokes.count == 1)
        #expect(clean.strokes[0].width == 0.08)
        #expect(clean.strokes[0].points == [CGPoint(x: 0.5, y: 0.5)])
    }

    @Test func emptyMeansNothingToDraw() {
        #expect(Decoration().isEmpty)
        var framed = Decoration()
        framed.frame = .white
        #expect(!framed.isEmpty)
    }

    // MARK: Shot info

    private func exif(make: String? = "SONY", model: String? = "ILCE-7M4", lens: String? = "FE 35mm F1.8",
                      focal: Double? = 35, aperture: Double? = 1.8, shutter: Double? = 1.0 / 250, iso: Int? = 100) -> [String: Any] {
        var e: [String: Any] = [:], t: [String: Any] = [:]
        if let make { t[kCGImagePropertyTIFFMake as String] = make }
        if let model { t[kCGImagePropertyTIFFModel as String] = model }
        if let lens { e[kCGImagePropertyExifLensModel as String] = lens }
        if let focal { e[kCGImagePropertyExifFocalLength as String] = focal }
        if let aperture { e[kCGImagePropertyExifFNumber as String] = aperture }
        if let shutter { e[kCGImagePropertyExifExposureTime as String] = shutter }
        if let iso { e[kCGImagePropertyExifISOSpeedRatings as String] = [iso] }
        e[kCGImagePropertyExifDateTimeOriginal as String] = "2026:11:30 23:59:58"
        return [kCGImagePropertyExifDictionary as String: e, kCGImagePropertyTIFFDictionary as String: t]
    }

    @Test func shotInfoReadsTheCameraLensAndExposure() {
        let properties = exif()
        let info = ShotInfo.read(properties, date: StampDate.captured(properties))
        #expect(info.camera == "SONY ILCE-7M4")
        #expect(info.lens == "FE 35mm F1.8")
        #expect(info.exposure == "35mm  f/1.8  1/250s  ISO 100")
        // The camera's own clock: the last day of November, not the next day somewhere else.
        #expect(info.date == "2026.11.30")
        #expect(!info.isEmpty)
    }

    @Test func shotInfoPrefersTheFullFrameFocalLength() {
        var properties = exif(make: "Apple", model: "iPhone 17 Pro", focal: 6.86)
        var e = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        e[kCGImagePropertyExifFocalLenIn35mmFilm as String] = 24
        properties[kCGImagePropertyExifDictionary as String] = e
        let info = ShotInfo.read(properties, date: nil)
        #expect(info.camera == "iPhone 17 Pro")
        #expect(info.exposure.hasPrefix("24mm  f/1.8"))
        #expect(info.date == "")
    }

    @Test func shotInfoWithoutDetailsIsEmpty() {
        let info = ShotInfo.read([:], date: nil)
        #expect(info.isEmpty)
        #expect(ShotInfo.read(exif(make: nil, model: nil, lens: nil, focal: nil, aperture: nil, shutter: nil, iso: nil), date: nil).isEmpty)
        // Only what is known is written.
        #expect(ShotInfo.exposureLine(focal: nil, aperture: 8, shutter: nil, iso: 400) == "f/8  ISO 400")
    }

    @Test func cameraNamesDoNotRepeatTheMaker() {
        #expect(ShotInfo.cameraName(make: "Canon", model: "Canon EOS R5") == "Canon EOS R5")
        #expect(ShotInfo.cameraName(make: "NIKON CORPORATION", model: "NIKON Z 6_2") == "NIKON Z 6_2")
        #expect(ShotInfo.cameraName(make: "FUJIFILM", model: "X-T5") == "FUJIFILM X-T5")
        #expect(ShotInfo.cameraName(make: "Apple", model: "iPhone 17 Pro") == "iPhone 17 Pro")
        #expect(ShotInfo.cameraName(make: "Leica", model: "") == "Leica")
    }

    @Test func shutterAndApertureRead() {
        #expect(ShotInfo.shutterText(1.0 / 125) == "1/125s")
        #expect(ShotInfo.shutterText(1.0 / 3) == "0.3s")
        #expect(ShotInfo.shutterText(2) == "2s")
        #expect(ShotInfo.trimmed(1.8) == "1.8")
        #expect(ShotInfo.trimmed(8.0) == "8")
        #expect(ShotInfo.trimmed(2.79) == "2.8")
    }

    // MARK: Drawing

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: 4)
        let ctx = CGContext(data: &out, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        // Image row y from the top lands on the 1×1 bitmap.
        ctx.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
        return out
    }

    @Test func theOverlayLeavesThePhotoClearAndPaintsTheFrame() throws {
        var deco = Decoration()
        deco.frame = .white
        let layout = FrameLayout.make(photo: CGSize(width: 200, height: 100), frame: .white)
        let image = try #require(DecorRenderer.overlay(deco, layout: layout, info: .none))
        #expect(image.width == Int(layout.canvas.width) && image.height == Int(layout.canvas.height))
        #expect(pixel(image, 1, 1) == [255, 255, 255, 255])
        #expect(pixel(image, Int(layout.photo.midX), Int(layout.photo.midY))[3] == 0)
    }

    @Test func aStickerIsDrawnWhereItIsPlacedAtAnySize() throws {
        var deco = Decoration()
        deco.items = [DecorItem(content: .sticker(.square), center: CGPoint(x: 0.25, y: 0.25), size: 0.3, colour: DecorColor.swatches[2])]
        deco.items[0].content = .sticker(.heart)
        let full = FrameLayout.make(photo: CGSize(width: 800, height: 600), frame: nil)
        for layout in [full, full.scaled(0.5)] {
            let image = try #require(DecorRenderer.overlay(deco, layout: layout, info: .none))
            let c = DecorGeometry.point(CGPoint(x: 0.25, y: 0.28), in: layout.photo)
            let middle = pixel(image, Int(c.x), Int(c.y))
            #expect(middle[3] == 255)
            #expect(middle[0] > 200 && middle[1] < 120)
            // Far from it: nothing.
            #expect(pixel(image, Int(layout.canvas.width) - 3, Int(layout.canvas.height) - 3)[3] == 0)
        }
    }

    @Test func drawingStaysOnThePhoto() throws {
        var deco = Decoration()
        deco.frame = .film
        deco.strokes = [DoodleStroke(brush: .pen, colour: DecorColor.swatches[5], width: 0.05,
                                     points: [CGPoint(x: -0.1, y: 0.5), CGPoint(x: 1.1, y: 0.5)])]
        let layout = FrameLayout.make(photo: CGSize(width: 300, height: 200), frame: .film)
        let image = try #require(DecorRenderer.overlay(deco, layout: layout, info: .none))
        let y = Int(layout.photo.midY)
        let onPhoto = pixel(image, Int(layout.photo.midX), y)
        #expect(onPhoto[1] > 150 && onPhoto[3] == 255)
        // The film's black edge beside the photo is not painted green.
        let edge = pixel(image, Int(layout.photo.minX / 2), y)
        #expect(edge[1] < 40)
    }

    @Test func theSavedPhotoTakesTheFrameRoundIt() throws {
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: CGRect(x: 0, y: 0, width: 400, height: 300))
        var deco = Decoration()
        deco.frame = .polaroid
        let out = DecorRenderer.applied(deco, to: red, info: .none)
        let layout = FrameLayout.make(photo: CGSize(width: 400, height: 300), frame: .polaroid)
        #expect(out.extent == CGRect(origin: .zero, size: layout.canvas))
        let context = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
        let cg = try #require(context.createCGImage(out, from: out.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)))
        let middle = pixel(cg, Int(layout.photo.midX), Int(layout.photo.midY))
        #expect(middle[0] > 240 && middle[1] < 15)
        let chin = pixel(cg, Int(layout.canvas.width / 2), Int(layout.canvas.height) - 10)
        #expect(chin[0] > 240 && chin[1] > 240 && chin[2] > 230)
        // Nothing to draw: the picture is handed back as it was.
        #expect(DecorRenderer.applied(Decoration(), to: red, info: .none).extent == red.extent)
    }

    @Test func theSavedPhotoKeepsAnOffsetPictureInPlace() {
        let image = CIImage(color: .blue).cropped(to: CGRect(x: 50, y: 70, width: 100, height: 100))
        var deco = Decoration()
        deco.frame = .white
        let out = DecorRenderer.applied(deco, to: image, info: .none)
        #expect(out.extent.origin == .zero)
        #expect(out.extent.width == 108)
    }

    @Test func shotInfoCardDrawsWithAndWithoutDetails() throws {
        var deco = Decoration()
        deco.frame = .shotInfo
        let layout = FrameLayout.make(photo: CGSize(width: 600, height: 400), frame: .shotInfo)
        let properties = exif()
        for info in [ShotInfo.read(properties, date: StampDate.captured(properties)), .none] {
            let image = try #require(DecorRenderer.overlay(deco, layout: layout, info: info))
            // Some dark print in the card under the photo.
            var dark = 0
            for x in stride(from: 0, to: Int(layout.canvas.width), by: 2) {
                for y in stride(from: Int(layout.photo.maxY), to: Int(layout.canvas.height), by: 2) where pixel(image, x, y)[0] < 100 { dark += 1 }
            }
            #expect(dark > 20)
        }
    }

    // MARK: The saved file

    @Test func aDecoratedExportIsTheFramedSizeWithTheShotInfo() async throws {
        let engine = FilterEngine()
        let data = try PhotoFixture.make(PhotoFixture.Options(width: 200, height: 100))
        let photo = try #require(await engine.load(data))
        var deco = Decoration()
        deco.frame = .shotInfo
        deco.items = [DecorItem(content: .sticker(.star), center: CGPoint(x: 0.25, y: 0.5), size: 0.5, colour: DecorColor.swatches[4])]
        let made = try await engine.exportWithFacts(photo, look: plainLook, intensity: 1, decor: deco)
        defer { try? FileManager.default.removeItem(at: made.url) }
        let layout = FrameLayout.make(photo: CGSize(width: 200, height: 100), frame: .shotInfo)
        #expect(made.facts.size == layout.canvas)
        let file = try #require(EncodedPhoto(try Data(contentsOf: made.url)))
        #expect(file.width == Int(layout.canvas.width) && file.height == Int(layout.canvas.height))
        // The card is white, the star yellow, and the right half of the photo still blue.
        let card = try #require(file.color(atX: 0.5, y: 0.97))
        #expect(card.r > 235 && card.g > 235 && card.b > 235)
        let star = try #require(file.color(atX: (layout.photo.minX + 50) / layout.canvas.width, y: layout.photo.midY / layout.canvas.height))
        #expect(star.r > 200 && star.g > 170 && star.b < 120)
        let blue = try #require(file.color(atX: (layout.photo.minX + 170) / layout.canvas.width, y: layout.photo.midY / layout.canvas.height))
        #expect(blue.b > 180 && blue.r < 80)
        // An untouched photo is still handed back as it came.
        let plain = try await engine.exportWithFacts(photo, look: plainLook, intensity: 1)
        defer { try? FileManager.default.removeItem(at: plain.url) }
        #expect(plain.facts.isOriginal)
    }

    // MARK: The desk

    @MainActor @Test func newItemsNeverExceedTheProjectLimit() {
        let desk = DecorDesk()
        for _ in 0..<Decoration.itemLimit { desk.addSticker(.star) }
        let full = desk.decoration
        desk.addText()
        desk.addEmoji("🙂")
        desk.addSticker(.square)
        #expect(full.items.count == Decoration.itemLimit)
        #expect(desk.decoration == full)
    }

    @MainActor @Test func emptyWordsGoWhenTheKeyboardDoes() {
        let desk = DecorDesk()
        desk.addText()
        #expect(desk.decoration.items.count == 1)
        #expect(desk.selected != nil)
        #expect(desk.wantsTyping)
        desk.dropEmptyText()
        #expect(desk.decoration.items.isEmpty && desk.selected == nil)
        desk.addText()
        desk.setText("Busan")
        desk.setFont(.marker)
        desk.setStyle(.label)
        desk.setColour(DecorColor.swatches[4])
        desk.dropEmptyText()
        let item = desk.decoration.items[0]
        #expect(item.content == .text("Busan", font: .marker, style: .label))
        #expect(item.colour == DecorColor.swatches[4])
    }

    @MainActor @Test func aSecondAddTextDropsTheEmptyFirst() {
        let desk = DecorDesk()
        desk.addText()
        let first = desk.selected
        desk.addText()
        #expect(desk.decoration.items.count == 1, "the first, still empty, went")
        #expect(desk.selected != first)
        desk.setText("Seoul")
        desk.addText()
        #expect(desk.decoration.items.count == 2, "words with letters stay")
        #expect(desk.decoration.items[0].text == "Seoul")
    }

    @MainActor @Test func pickingBringsToTheFrontAndDeleteForgets() {
        let desk = DecorDesk()
        desk.tab = .stickers
        desk.addSticker(.heart)
        desk.addSticker(.star)
        let heart = desk.decoration.items[0].id
        desk.pick(heart)
        #expect(desk.decoration.items.last?.id == heart)
        desk.delete(heart)
        #expect(desk.selected == nil && desk.decoration.items.count == 1)
    }

    @MainActor @Test func drawingCreatesMovableHandwritingSegmentsAndUndoTakesTheLastStrokeAway() {
        let desk = DecorDesk()
        desk.mediaCanvasSize = CGSize(width: 1600, height: 900)
        desk.tab = .draw
        desk.setColour(DecorColor.swatches[6])
        desk.beginStroke(at: CGPoint(x: 0.1, y: 0.2))
        desk.extendStroke(to: CGPoint(x: 0.1, y: 0.2)) // duplicate point ignored
        desk.extendStroke(to: CGPoint(x: 0.3, y: 0.2))
        #expect(desk.shown.strokes.count == 1)
        #expect(desk.decoration.items.isEmpty)
        desk.endStroke()
        #expect(desk.decoration.items.count == 1)
        #expect(desk.decoration.items[0].isDrawing)
        #expect(desk.decoration.items[0].colour == DecorColor.swatches[6])

        // A consecutive stroke merges into the same untransformed handwriting segment so a word moves together.
        desk.beginStroke(at: CGPoint(x: 0.32, y: 0.2))
        desk.extendStroke(to: CGPoint(x: 0.5, y: 0.3))
        desk.endStroke()
        #expect(desk.decoration.items.count == 1)
        if case .drawing(let strokes, _) = desk.decoration.items[0].content {
            #expect(strokes.count == 2)
            #expect(strokes[0].offsets.count == 2)
        } else {
            Issue.record("Expected .drawing segment")
        }

        // Moving/rotating seals that segment so the next stroke becomes an independent segment; Undo pops one stroke at a time.
        let id = desk.decoration.items[0].id
        desk.commitTransform(id, center: CGPoint(x: 0.6, y: 0.5), size: 1.4, rotation: .pi / 4)
        desk.beginStroke(at: CGPoint(x: 0.15, y: 0.7))
        desk.extendStroke(to: CGPoint(x: 0.25, y: 0.75))
        desk.endStroke()
        #expect(desk.decoration.items.count == 2)

        desk.undoStroke()
        #expect(desk.decoration.items.count == 1)
        desk.undoStroke()
        #expect(desk.decoration.items.count == 1)
        desk.undoStroke()
        #expect(desk.decoration.items.isEmpty)
    }

    @Test func magneticSnapAlignsToCenterAndCardinalAngles() {
        let photo = CGRect(x: 0, y: 0, width: 400, height: 600)
        let nearCenter = DecorSnap.position(CGPoint(x: 0.51, y: 0.495), in: photo, thresholdPoints: 6)
        #expect(nearCenter.snappedX && nearCenter.snappedY)
        #expect(nearCenter.center == CGPoint(x: 0.5, y: 0.5))

        let offCenter = DecorSnap.position(CGPoint(x: 0.6, y: 0.3), in: photo, thresholdPoints: 6)
        #expect(!offCenter.snappedX && !offCenter.snappedY)
        #expect(offCenter.center == CGPoint(x: 0.6, y: 0.3))

        let near90 = DecorSnap.angle(.pi / 2 + 0.03)
        #expect(near90.snappedDegrees == 90)
        #expect(abs(near90.radians - .pi / 2) < 1e-9)

        let freeAngle = DecorSnap.angle(0.35)
        #expect(freeAngle.snappedDegrees == nil)
        #expect(abs(freeAngle.radians - 0.35) < 1e-9)
    }

    @MainActor @Test func nleOperationsEmojiDuplicateFlipLayerOrderOpacityAndLegacyDecode() throws {
        // Legacy DecorItem JSON without opacity / isFlippedX / timeRange must decode cleanly with defaults.
        let legacyJSON = """
        {"id":"11111111-2222-3333-4444-555555555555","content":{"sticker":{"_0":"star"}},"center":[0.4,0.6],"size":0.25,"rotation":0.1,"colour":{"red":1,"green":1,"blue":1}}
        """
        let decodedLegacy = try JSONDecoder().decode(DecorItem.self, from: Data(legacyJSON.utf8))
        #expect(decodedLegacy.opacity == 1.0 && !decodedLegacy.isFlippedX && decodedLegacy.timeRange == nil)

        let desk = DecorDesk()
        desk.addEmoji("🔥", defaultTimeRange: DecorTimeRange(start: 0.5, end: 2.5))
        let emojiID = try #require(desk.selected)
        #expect(desk.selectedItem?.isEmoji == true)
        #expect(desk.selectedItem?.isVisible(at: 1.2) == true)
        #expect(desk.selectedItem?.isVisible(at: 3.0) == false)

        desk.toggleFlipX(emojiID)
        desk.setOpacity(emojiID, 0.55)
        #expect(desk.selectedItem?.isFlippedX == true)
        #expect(abs((desk.selectedItem?.opacity ?? 0) - 0.55) < 1e-9)

        desk.duplicate(emojiID)
        let dupID = try #require(desk.selected)
        #expect(dupID != emojiID && desk.decoration.items.count == 2)
        #expect(desk.canMoveLayer(dupID, forward: false) && !desk.canMoveLayer(dupID, forward: true))
        desk.moveLayer(dupID, forward: false)
        #expect(desk.decoration.items.first?.id == dupID)

        desk.centerAndStraighten(dupID)
        #expect(desk.selectedItem?.center == CGPoint(x: 0.5, y: 0.5) && desk.selectedItem?.rotation == 0)

        // Tight per-item GPU sprite renders non-empty pixels for emoji, text, sticker, and handwriting.
        for item in desk.decoration.items {
            let sprite = try #require(DecorRenderer.itemSprite(item, shortSidePoints: 320, displayScale: 2))
            #expect(sprite.image.width > 10 && sprite.image.height > 10)
        }
    }

    @Test func videoExportCompositesTimedNLEDecorationsOnlyInsideTimeRange() async throws {
        var spec = TestClip.Spec()
        spec.seconds = 2
        spec.audio = false
        spec.noise = 0
        let clip = try await TestClip.make(spec)
        defer { ExportFiles.discard(clip) }

        var deco = Decoration()
        // Big yellow burst in dead center visible ONLY during 0.0...0.6s (absent at t >= 1.2s).
        deco.items = [
            DecorItem(
                content: .sticker(.burst),
                center: CGPoint(x: 0.5, y: 0.5),
                size: 0.75,
                colour: DecorColor(red: 1, green: 0.9, blue: 0.1),
                timeRange: DecorTimeRange(start: 0.0, end: 0.6)
            )
        ]

        let exported = try await VideoFilter.export(clip, look: plainLook, intensity: 0, decor: deco)
        defer { if !exported.isOriginal { ExportFiles.discard(exported.url) } }
        #expect(!exported.isOriginal)

        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: exported.url))
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime.zero
        generator.requestedTimeToleranceAfter = CMTime.zero

        let early = try await generator.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image
        let late = try await generator.image(at: CMTime(seconds: 1.4, preferredTimescale: 600)).image
        let earlyMid = pixel(early, early.width / 2, early.height / 2)
        let lateMid = pixel(late, late.width / 2, late.height / 2)
        let earlyRG = Int(earlyMid[0]) + Int(earlyMid[1])
        let lateRG = Int(lateMid[0]) + Int(lateMid[1])
        // At 0.2s the bright yellow burst covers the center; at 1.4s the timed overlay has exited.
        #expect(earlyRG > lateRG + 60)
    }

    @MainActor @Test func resetClearsOnlyTheShownTab() {
        let desk = DecorDesk()
        desk.addText(); desk.setText("A")
        desk.addSticker(.star)
        desk.decoration.frame = .white
        desk.tab = .stickers
        desk.resetTab()
        #expect(desk.decoration.items.count == 1 && desk.decoration.items[0].isText)
        #expect(desk.decoration.frame == .white)
        desk.tab = .frame
        #expect(!desk.tabIsEmpty)
        desk.resetTab()
        #expect(desk.tabIsEmpty)
        let before = desk.revision
        desk.reset()
        #expect(desk.decoration.isEmpty && desk.revision > before)
    }
}
