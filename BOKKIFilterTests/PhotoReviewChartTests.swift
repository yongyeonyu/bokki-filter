import CameraLUTRender
import CameraMediaProcessing
import CoreImage
import Foundation
import Testing
import simd
@testable import BOKKIFilter

/// The reference shot on its worst days: held upside down, partly out of the frame, with glare on some patches, in a shape no
/// phone has. The rule that matters: a chart is either refused, or the matrix it gives is the one a clean shot gives.
struct PhotoReviewChartTests {
    private let size = SyntheticChart.landscapePhoto

    private func clean() throws -> [Double] {
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(), quad: SyntheticChart.landscapeQuad, size: size)
        return try ChartReference.fit(image: photo, properties: [:]).reference.matrix
    }

    private func distance(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).map { abs($0 - $1) }.max() ?? .infinity }

    @Test func aChartHeldUpsideDownGivesTheSameMatrix() throws {
        let q = SyntheticChart.landscapeQuad
        let turned = [q[2], q[3], q[0], q[1]]
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(), quad: turned, size: size)
        let fit = try ChartReference.fit(image: photo, properties: [:])
        #expect(distance(fit.reference.matrix, try clean()) < 0.05)
    }

    @Test func aChartTurnedAQuarterGivesTheSameMatrix() throws {
        let q = SyntheticChart.landscapeQuad
        for turn in 1...3 {
            let rotated = (0..<4).map { q[($0 + turn) % 4] }
            let photo = SyntheticChart.photo(of: SyntheticChart.screen(), quad: rotated, size: size)
            // A quarter turn of a wide screen is a tall quad squeezed into a wide frame: it may be refused, never wrong.
            if let fit = try? ChartReference.fit(image: photo, properties: [:]) {
                #expect(distance(fit.reference.matrix, try clean()) < 0.08, "turn \(turn)")
            }
        }
    }

    @Test func glareOnSomePatchesIsRefusedOrHarmless() throws {
        let reference = try clean()
        for count in [2, 5, 9] {
            // The first `count` patches are seen much lighter than the chart shows them: a reflection across the top rows.
            let glare = (0..<24).map { index -> SIMD3<Double> in
                let patch = ChartReference.patches[index]
                let code = SIMD3(patch.p3[0], patch.p3[1], patch.p3[2])
                return index < count ? SIMD3(min(code.x + 0.3, 0.97), min(code.y + 0.3, 0.97), min(code.z + 0.3, 0.97)) : code
            }
            let photo = SyntheticChart.photo(of: SyntheticChart.screen(patchCodes: glare), quad: SyntheticChart.landscapeQuad, size: size)
            if let fit = try? ChartReference.fit(image: photo, properties: [:]) {
                #expect(distance(fit.reference.matrix, reference) < 0.25, "\(count) patches with glare gave a matrix \(fit.reference.matrix)")
                #expect(fit.averageAfter <= ChartReference.maxAverageAfter)
            }
        }
    }

    @Test func aMarkerOutsideTheFrameIsRefusedOrHarmless() throws {
        let reference = try clean()
        let q = SyntheticChart.landscapeQuad
        for moved in 0..<4 {
            var quad = q
            // One corner of the screen is cut off by the edge of the frame.
            quad[moved] = CGPoint(x: moved == 0 || moved == 3 ? -120 : size.width + 120, y: moved < 2 ? -80 : size.height + 80)
            let photo = SyntheticChart.photo(of: SyntheticChart.screen(), quad: quad, size: size)
            if let fit = try? ChartReference.fit(image: photo, properties: [:]) {
                #expect(distance(fit.reference.matrix, reference) < 0.1, "corner \(moved) outside the frame")
            }
        }
    }

    @Test func aTinyChartFarAwayIsNotTrusted() throws {
        // The screen covers a few percent of the frame: the markers are there, the patches are mush.
        let quad = [CGPoint(x: 700, y: 450), CGPoint(x: 880, y: 455), CGPoint(x: 875, y: 540), CGPoint(x: 705, y: 535)]
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(), quad: quad, size: size)
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: photo, properties: [:]) }
    }

    @Test func aNearlySquareOrVeryWideScreenIsRefusedOrHarmless() throws {
        let reference = try clean()
        for aspect in [1.0, 3.2] {
            let photo = SyntheticChart.photo(of: SyntheticChart.screen(aspect: aspect), quad: SyntheticChart.landscapeQuad, size: size)
            if let fit = try? ChartReference.fit(image: photo, properties: [:]) {
                #expect(distance(fit.reference.matrix, reference) < 0.15, "aspect \(aspect)")
            }
        }
    }

    @Test func aReferenceShotInHDRRangeIsNotTrustedNorWrong() throws {
        // An HDR picture of the chart: whites far above 1 (the chart shown at HDR brightness, as a PQ photo has it).
        let bright = simd_double3x3(rows: [SIMD3(2.4, 0.2, 0.05), SIMD3(0.1, 2.6, 0.1), SIMD3(0.05, 0.3, 2.2)])
        let photo = SyntheticChart.photo(of: SyntheticChart.screen(camera: bright), quad: SyntheticChart.landscapeQuad, size: size)
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: photo, properties: [:]) }
    }

    @Test func aPictureWithNanOrEmptyExtentIsUnreadable() {
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: CIImage.empty(), properties: [:]) }
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(image: CIImage(color: .white), properties: [:]) }
        #expect(throws: ChartReference.Failure.self) { try ChartReference.fit(photoData: Data([1, 2, 3])) }
    }

    @Test func theSolutionForTooFewOrNonFiniteReadingsIsNil() {
        #expect(ChartReference.solve([]) == nil)
        let flat = [SIMD3<Double>](repeating: SIMD3(.nan, 0.5, 0.5), count: 24)
        #expect(ChartReference.solve(flat) == nil)
        let infinite = [SIMD3<Double>](repeating: SIMD3(.infinity, 0.5, 0.5), count: 24)
        #expect(ChartReference.solve(infinite) == nil)
    }
}
