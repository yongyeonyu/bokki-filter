import CameraLUTRender
import Testing
@testable import BOKKIFilter

/// The five formula looks are listed on iPhone 18 Pro and Pro Max only (대표 2026-12-01), as BOKKI CAM does.
struct HighPerformanceTests {
    @Test func onlyTheEighteenProGradesPerPixel() {
        for model in ["iPhone19,2", "iPhone19,3", "iPhone19,7"] { #expect(HighPerformance.grades(machine: model), "\(model)") }
        for model in ["iPhone12,3", "iPhone15,4", "iPhone16,2", "iPhone18,1", "iPhone19,4", "iPad16,4", "arm64", ""] {
            #expect(!HighPerformance.grades(machine: model), "\(model)")
        }
    }

    /// Read only (other suites load the looks at the same time): the list follows this phone.
    @Test func theFormulaLooksAreListedOnlyWhereTheyRun() {
        HighPerformance.install()
        let ids = ["shotguide-athens_white", "shotguide-edinburgh_black", "shotguide-london_grey", "shotguide-marseille_fold", "shotguide-seville_tiles"]
        let listed = Set(FilterEngine.loadLooks().map(\.id))
        let expected = HighPerformance.grades(machine: HighPerformance.machine)
        for id in ids { #expect(listed.contains(id) == expected, "\(id) on \(HighPerformance.machine)") }
    }
}
