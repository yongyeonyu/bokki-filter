import CoreGraphics
import CoreTransferable
import Foundation
import SwiftUI
import UIKit
import Testing
@testable import BOKKIFilter

struct EditorLayoutTests {
    @Test @MainActor func onlySuccessfulSavesGetTheCheckmark() {
        let model = EditorModel()
        defer { model.statusTask?.cancel() }
        model.showStatus("Saved", saved: true)
        #expect(model.showsSaveCheck)
        model.showStatus("Partial", failed: true, saved: true)
        #expect(!model.showsSaveCheck)
        model.showStatus("Advice")
        #expect(!model.showsSaveCheck)
    }

    @Test @MainActor func formulaTabOnlySuppressesTheRedundantMark() throws {
        let look = try #require(FilterEngine.loadLooks().first { $0.usesColorFormula })
        #expect(LookBadges(look: look, tileWidth: 52).showsFormula)
        #expect(!LookBadges(look: look, tileWidth: 52, inFormulaGroup: true).showsFormula)
        #expect(look.stationLabel.contains("Algorithmic color"))
    }

    private func mode(_ width: CGFloat, _ height: CGFloat) -> EditorLayoutMode {
        EditorLayoutMode.mode(for: CGSize(width: width, height: height))
    }

    @Test func phonesAreStackedInPortraitAndLandscapeBesideTheirSide() {
        #expect(mode(402, 874) == .stacked)    // iPhone 17 Pro
        #expect(mode(440, 956) == .stacked)    // iPhone Pro Max
        #expect(mode(375, 667) == .stacked)    // iPhone SE
        #expect(mode(874, 402) == .landscape)
        #expect(mode(956, 440) == .landscape)
        #expect(mode(667, 375) == .landscape)
    }

    @Test func theDuoFollowsItsSizeNotItsName() {
        #expect(mode(466, 678) == .stacked)    // folded, cover screen
        #expect(mode(678, 466) == .landscape)  // folded on its side
        #expect(mode(626, 890) == .stacked)    // unfolded, portrait: one column at a readable width
        #expect(mode(890, 626) == .wide)       // unfolded on its side: picture and panel
    }

    /// Render the actual badge modifier at iPad portrait, landscape and layer picker widths.
    /// A white tile makes the dark PRO capsule measurable without relying on photo content.
    @Test @MainActor func proStaysInTheLowerRightAcrossTabletTiles() throws {
        let looks = FilterEngine.loadLooks()
        let examples = try ["Tokyo", "Kyoto", "Manila", "Porto"].map { name in
            try #require(looks.first { $0.name == name })
        }
        let portrait = EditorMetrics.make(size: CGSize(width: 1024, height: 1366), typeScale: 1)
        let landscape = EditorMetrics.make(size: CGSize(width: 1366, height: 1024), typeScale: 1)
        let widths = [(portrait.thumbnail * 0.96).rounded(), (landscape.thumbnail * 0.96).rounded(), 52]
        for width in widths {
            for look in examples {
                let tile = Color.white.frame(width: width, height: (width * 1.24).rounded())
                    .modifier(LookBadges(look: look, tileWidth: width))
                let renderer = ImageRenderer(content: tile)
                renderer.scale = 2
                let image = try #require(renderer.cgImage)
                // Sample the last 24pt, below the type badge and clear of the function mark.
                let region = CGRect(x: image.width - 48, y: image.height - 32, width: 48, height: 32)
                let crop = try #require(image.cropping(to: region))
                var grey = [UInt8](repeating: 255, count: 48 * 32)
                grey.withUnsafeMutableBytes { bytes in
                    let context = CGContext(data: bytes.baseAddress, width: 48, height: 32,
                                            bitsPerComponent: 8, bytesPerRow: 48,
                                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)
                    context?.draw(crop, in: CGRect(x: 0, y: 0, width: 48, height: 32))
                }
                #expect((grey.filter { $0 < 150 }.count > 100) == ProLooks.isPro(look), "Badge on \(look.name) at \(width)")
            }
        }
    }

    @Test func iPadsAndTheirWindows() {
        #expect(mode(834, 1194) == .stacked)   // 11-inch portrait
        #expect(mode(1194, 834) == .wide)
        #expect(mode(1032, 1376) == .stacked)  // 13-inch portrait
        #expect(mode(1376, 1032) == .wide)
        #expect(mode(768, 1024) == .stacked)
        #expect(mode(1024, 768) == .wide)
        // Split View and Slide Over
        #expect(mode(320, 1024) == .stacked)   // Slide Over
        #expect(mode(507, 1024) == .stacked)   // a third
        #expect(mode(678, 1024) == .stacked)   // a half, portrait
        #expect(mode(694, 834) == .stacked)    // a half, landscape (narrower than 700)
        #expect(mode(981, 1024) == .wide)      // two thirds of a 13-inch
        #expect(mode(1000, 480) == .landscape) // a short Stage Manager window
    }

    /// The name row is as tall for one name as for a cut-out's Selected and Background, so the picture keeps its size.
    @Test func theNameRowHasOneHeightForBothLayouts() {
        let normal = LookSign.nameRowHeight(nameSize: 30, chipSize: 12)
        let tall = LookSign.nameRowHeight(nameSize: 60, chipSize: 24)
        #expect(normal >= 44)
        // The two-look button: the part title, the look name at 0.66 of the name size, and 8pt of padding.
        #expect(normal >= 12 * 1.2 + 30 * 0.66 * 1.2 + 8)
        #expect(tall > normal)
    }

    @Test func theGraphsFoldWhenAskedButNeverUnderTheLightPanel() {
        #expect(EditorModel.hidesGraphs(folded: true, light: false))
        #expect(!EditorModel.hidesGraphs(folded: false, light: false))
        #expect(!EditorModel.hidesGraphs(folded: true, light: true))
    }

    @Test @MainActor func deckDefaultsToLooksWithGraphsFoldedAndResetsOnClose() {
        let model = EditorModel()
        #expect(model.deckTab == .looks)
        #expect(model.foldsGraphs)
        #expect(model.hidesGraphs)
        #expect(!model.hasActiveTools)

        model.deckTab = .tools
        model.foldsGraphs = false
        #expect(!model.hidesGraphs)
        #expect(model.hasActiveTools)

        model.closeAll()
        #expect(model.deckTab == .looks)
        #expect(model.foldsGraphs)
        #expect(model.hidesGraphs)
    }

    @Test func aDegenerateSizeIsStacked() {
        #expect(mode(0, 0) == .stacked)
        #expect(mode(-1, 100) == .stacked)
    }

    @Test func modeChangesAtTheThresholds() {
        #expect(mode(600, 499) == .landscape)
        #expect(mode(600, 500) == .stacked)
        #expect(mode(700, 700) == .wide)
        #expect(mode(699, 600) == .stacked)
        #expect(mode(700, 825) == .stacked)     // 0.848 is just under the 0.85 ratio
        #expect(mode(700, 800) == .wide)
    }

    @Test func graphsCollapseBeforeTheControlsScroll() {
        let tall = EditorMetrics.make(size: CGSize(width: 402, height: 874), typeScale: 1)
        #expect(tall.showsScopes && !tall.scrollsControls)
        let duoCover = EditorMetrics.make(size: CGSize(width: 466, height: 678), typeScale: 1)
        #expect(duoCover.showsScopes && !duoCover.scrollsControls)
        let short = EditorMetrics.make(size: CGSize(width: 320, height: 560), typeScale: 1)
        #expect(!short.showsScopes && !short.scrollsControls)
        let large = EditorMetrics.make(size: CGSize(width: 320, height: 560), typeScale: 1.6)
        #expect(!large.showsScopes)
        let tiny = EditorMetrics.make(size: CGSize(width: 320, height: 420), typeScale: 1.6)
        #expect(tiny.scrollsControls)
    }

    @Test func thumbnailsFollowTextSizeAndHeightAndStayTouchable() {
        let normal = EditorMetrics.make(size: CGSize(width: 402, height: 874), typeScale: 1)
        #expect(normal.thumbnail == 62)
        #expect(normal.carouselHeight == 102)
        #expect(normal.stationWidth == 82)
        let largeText = EditorMetrics.make(size: CGSize(width: 402, height: 874), typeScale: 1.5)
        #expect(largeText.thumbnail > normal.thumbnail)
        #expect(largeText.carouselHeight > normal.carouselHeight)
        let shortScreen = EditorMetrics.make(size: CGSize(width: 320, height: 500), typeScale: 1)
        #expect(shortScreen.thumbnail < normal.thumbnail)
        #expect(shortScreen.thumbnail >= 44)
        let pad = EditorMetrics.make(size: CGSize(width: 834, height: 1194), typeScale: 1)
        #expect(pad.thumbnail == 72)
    }

    @Test func sideColumnsHaveAComfortableWidth() {
        let phone = EditorMetrics.make(size: CGSize(width: 874, height: 402), typeScale: 1)
        #expect(phone.mode == .landscape)
        #expect((44...50).contains(phone.thumbnail))
        #expect((300...400).contains(phone.panelWidth))
        for width in [890, 1024, 1194, 1376, 2000] as [CGFloat] {
            let wide = EditorMetrics.make(size: CGSize(width: width, height: 800), typeScale: 1)
            #expect(wide.mode == .wide)
            #expect((360...440).contains(wide.panelWidth))
        }
        let stacked = EditorMetrics.make(size: CGSize(width: 834, height: 1194), typeScale: 1)
        #expect(stacked.contentWidth == 640)
    }

    @Test func pinnedControlsNeedHeightAndNormalText() {
        #expect(EditorMetrics.make(size: CGSize(width: 1194, height: 834), typeScale: 1).pinsControls)
        #expect(!EditorMetrics.make(size: CGSize(width: 890, height: 626), typeScale: 1).pinsControls)
        #expect(!EditorMetrics.make(size: CGSize(width: 1194, height: 834), typeScale: 1.6).pinsControls)
    }
}

@Suite struct BatchPeekTests {
    @Test func theNeighboursAreUpToTwoOnEachSideNearestFirst() {
        let middle = BatchPeek.neighbours(position: 5, count: 10)
        #expect(middle.before == [4, 3])
        #expect(middle.after == [6, 7])
        let first = BatchPeek.neighbours(position: 0, count: 3)
        #expect(first.before.isEmpty)
        #expect(first.after == [1, 2])
        let last = BatchPeek.neighbours(position: 9, count: 10)
        #expect(last.before == [8, 7])
        #expect(last.after.isEmpty)
    }

    @Test func oneItemOrAWrongPositionHasNoNeighbours() {
        #expect(BatchPeek.neighbours(position: 0, count: 1).before.isEmpty)
        #expect(BatchPeek.neighbours(position: 0, count: 1).after.isEmpty)
        #expect(BatchPeek.neighbours(position: 4, count: 3).after.isEmpty)
    }

    @Test @MainActor func cornerThumbnailStepAvailabilityRespectsBoundariesAndBusyStates() {
        let model = EditorModel()
        let urlA = URL(fileURLWithPath: "/tmp/a.jpg")
        let urlB = URL(fileURLWithPath: "/tmp/b.jpg")
        let urlC = URL(fileURLWithPath: "/tmp/c.jpg")
        model.batch = [.file(urlA), .file(urlB), .file(urlC)]

        model.batchPosition = 0
        #expect(!model.canStepItem(-1))
        #expect(model.canStepItem(1))

        model.batchPosition = 1
        #expect(model.canStepItem(-1))
        #expect(model.canStepItem(1))

        model.exporting = true
        #expect(!model.canStepItem(-1))
        #expect(!model.canStepItem(1))
        model.exporting = false

        model.batchPosition = 2
        #expect(model.canStepItem(-1))
        #expect(!model.canStepItem(1))
    }

    @Test func thePreviewsGoBesideATallPictureBelowAWideOneAndOverOneThatFillsTheSpace() {
        let bounds = CGSize(width: 400, height: 500)
        #expect(BatchPeek.placement(rect: CGRect(x: 90, y: 0, width: 220, height: 500), bounds: bounds) == .beside)
        #expect(BatchPeek.placement(rect: CGRect(x: 0, y: 100, width: 400, height: 260), bounds: bounds) == .below)
        #expect(BatchPeek.placement(rect: CGRect(x: 0, y: 0, width: 400, height: 480), bounds: bounds) == .over)
        #expect(BatchPeek.placement(rect: CGRect(x: 30, y: 0, width: 340, height: 500), bounds: bounds) == .over)
    }

    /// A picked movie is handed over as a file; its card is the first frame of it, turned upright and small.
    @Test func aPickedMovieGivesASmallFirstFrame() async throws {
        let url = try #require(Bundle.main.url(forResource: "sample-video", withExtension: "mp4"))
        let provider = try #require(NSItemProvider(contentsOf: url))
        let still: MovieStill = try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadTransferable(type: MovieStill.self) { continuation.resume(with: $0) }
        }
        let frame = try await MovieStill.firstFrame(of: url, pixels: MovieStill.pixels)
        #expect(still.image.width == frame.width && still.image.height == frame.height)
        #expect(max(still.image.width, still.image.height) <= MovieStill.pixels)
        #expect(still.image.height > still.image.width, "the sample is a portrait movie")
        #expect(FileManager.default.fileExists(atPath: url.path), "reading the frame leaves the movie where it is")
    }

    @Test func aFileThatIsNoMovieGivesNoFrame() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("peek-\(UUID().uuidString).mp4")
        try Data("not a movie".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: (any Error).self) { _ = try await MovieStill.firstFrame(of: url, pixels: MovieStill.pixels) }
    }

    /// The panels' text follows the person's size, from smaller than Large up to xxxLarge and no further; the name and value
    /// columns grow by a fifth at most so the sliders keep their room (2026-11-29).
    @Test func panelTextFollowsTheTextSizeUpToACap() {
        #expect(PanelType.scale(.large) == 1)
        #expect(PanelType.scale(.xSmall) < 1)
        #expect(PanelType.scale(.xLarge) > 1)
        #expect(PanelType.scale(.xxxLarge) == PanelType.cap)
        for size in [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5] {
            #expect(PanelType.scale(size) == PanelType.cap, "\(size) stops at xxxLarge")
        }
        let sizes = DynamicTypeSize.allCases
        for (a, b) in zip(sizes, sizes.dropFirst()) { #expect(PanelType.scale(a) <= PanelType.scale(b), "never smaller for a larger size") }
        #expect(PanelType.column(104, .large) == 104)
        #expect(PanelType.column(104, .accessibility5) == (104 * PanelType.columnCap).rounded())
        #expect(PanelType.column(42, .xSmall) < 42)
    }
}
