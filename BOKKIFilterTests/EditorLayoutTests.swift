import CoreGraphics
import Testing
@testable import BOKKIFilter

struct EditorLayoutTests {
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
