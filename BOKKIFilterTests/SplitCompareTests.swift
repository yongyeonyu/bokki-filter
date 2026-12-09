import CoreImage
import Foundation
import Testing
@testable import BOKKIFilter

struct SplitCompareTests {
    @Test func theLineStartsInTheMiddle() {
        #expect(SplitCompare.start == 0.5)
        #expect(SplitPosition().fraction == 0.5)
    }

    @Test func theLineGoesEdgeToEdge() {
        #expect(SplitCompare.clamped(-1) == 0)
        #expect(SplitCompare.clamped(0) == 0)
        #expect(SplitCompare.clamped(0.5) == 0.5)
        #expect(SplitCompare.clamped(1) == 1)
        #expect(SplitCompare.clamped(7) == 1)
        #expect(SplitCompare.clamped(.nan) == 0)
    }

    @Test func leftRectCoversTheOriginalSide() {
        let extent = CGRect(x: 10, y: 20, width: 200, height: 100)
        let rect = SplitCompare.leftRect(fraction: 0.25, in: extent)
        #expect(rect == CGRect(x: 10, y: 20, width: 50, height: 100))
        #expect(SplitCompare.leftRect(fraction: 5, in: extent).width == 200)
    }

    @Test func dragMapsToAFraction() {
        #expect(SplitCompare.fraction(forDragAt: 50, width: 200) == 0.25)
        #expect(SplitCompare.fraction(forDragAt: -30, width: 200) == 0)
        #expect(SplitCompare.fraction(forDragAt: 999, width: 200) == 1)
        #expect(SplitCompare.fraction(forDragAt: 10, width: 0) == 0)
    }

    @Test func stepMovesByTenPercentAndStaysInRange() {
        #expect(abs(SplitCompare.step(0.5, by: 0.1) - 0.6) < 1e-9)
        #expect(abs(SplitCompare.step(0.5, by: -0.1) - 0.4) < 1e-9)
        #expect(SplitCompare.step(0.95, by: 0.1) == 1)
        #expect(SplitCompare.step(0.05, by: -0.1) == 0)
    }

    @Test func fittedRectCentresTheContent() {
        let wide = SplitCompare.fittedRect(content: CGSize(width: 400, height: 200), in: CGSize(width: 300, height: 300))
        #expect(wide == CGRect(x: 0, y: 75, width: 300, height: 150))
        let tall = SplitCompare.fittedRect(content: CGSize(width: 100, height: 200), in: CGSize(width: 300, height: 100))
        #expect(tall == CGRect(x: 125, y: 0, width: 50, height: 100))
        let up = SplitCompare.fittedRect(content: CGSize(width: 10, height: 10), in: CGSize(width: 100, height: 50))
        #expect(up == CGRect(x: 25, y: 0, width: 50, height: 50))
        #expect(SplitCompare.fittedRect(content: .zero, in: CGSize(width: 10, height: 10)) == .zero)
        #expect(SplitCompare.fittedRect(content: CGSize(width: 10, height: 10), in: .zero) == .zero)
    }

    @Test func positionSurvivesConcurrentUse() async {
        let position = SplitPosition()
        await withTaskGroup(of: Void.self) { group in
            for i in 0..<200 {
                group.addTask {
                    position.fraction = Double(i % 10) / 5   // some values outside 0...1
                    position.isOn = i.isMultiple(of: 2)
                    let value = position.fraction
                    #expect(value >= 0 && value <= 1)
                }
            }
        }
        position.fraction = 2
        #expect(position.fraction == 1)
        #expect(SplitPosition(fraction: -3).fraction == 0)
        #expect(SplitPosition().isOn && SplitPosition().fraction == 0.5, "always on, starting in the middle")
    }

    @Test func compositeShowsTheOriginalLeftAndGradedRight() {
        let extent = CGRect(x: 0, y: 0, width: 100, height: 50)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0)).cropped(to: extent)
        let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1)).cropped(to: extent)
        let result = SplitCompare.composite(original: red, graded: blue, fraction: 0.5, extent: extent)
        #expect(result.extent == extent)
        let context = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])
        func pixel(_ x: Int) -> [UInt8] {
            var rgba = [UInt8](repeating: 0, count: 4)
            context.render(result, toBitmap: &rgba, rowBytes: 4, bounds: CGRect(x: x, y: 25, width: 1, height: 1),
                           format: .RGBA8, colorSpace: nil)
            return rgba
        }
        let left = pixel(10)
        let right = pixel(90)
        #expect(left[0] > 200 && left[2] < 50)
        #expect(right[2] > 200 && right[0] < 50)
    }

    @Test func manyRedrawAsksFoldIntoOneMore() {
        var gate = RedrawGate()
        let first = gate.request(), second = gate.request(), third = gate.request()
        #expect(first, "the first ask starts a redraw")
        #expect(!second && !third)
        let again = gate.finished()
        #expect(again, "the asks that waited are one more redraw")
        let quiet = gate.finished()
        #expect(!quiet, "and then it is quiet")
        let later = gate.request()
        #expect(later, "a later ask starts again")
    }

    @Test func aRedrawWithNothingWaitingLeavesTheGateFree() {
        var gate = RedrawGate()
        let started = gate.request()
        let again = gate.finished()
        let next = gate.request()
        #expect(started && !again && next)
    }

    @Test func theBadgesStayClearOfTheCornerButtons() {
        let bounds = CGSize(width: 800, height: 600)
        // A picture that fills the width and reaches the top (a Duo spread): the badges move in beside the buttons.
        let wide = SplitCompare.captionCenters(rect: CGRect(x: 0, y: 0, width: 800, height: 450), bounds: bounds)
        #expect(wide.before.x - 30 >= SplitCompare.leadingButtons)
        #expect(wide.after.x + 28 <= bounds.width - SplitCompare.cornerButton)
        // A picture with room above it keeps its badges in its own corners.
        let inset = SplitCompare.captionCenters(rect: CGRect(x: 40, y: 100, width: 700, height: 400), bounds: bounds)
        #expect(inset.before == CGPoint(x: 76, y: 118))
        #expect(inset.after == CGPoint(x: 708, y: 118))
        // A picture inset from the sides but at the top is clear of the buttons too.
        let narrow = SplitCompare.captionCenters(rect: CGRect(x: 150, y: 0, width: 500, height: 450), bounds: bounds)
        #expect(narrow.before.x == 186 && narrow.after.x == 618)
        // A narrow area at the top has no room beside the buttons: the badges keep their corners and step below the buttons.
        let tight = SplitCompare.captionCenters(rect: CGRect(x: 0, y: 0, width: 240, height: 320), bounds: CGSize(width: 240, height: 400))
        #expect(tight.before == CGPoint(x: 36, y: 66) && tight.after == CGPoint(x: 208, y: 66))
    }

    @Test func theHandleStopsHalfATouchFromTheSidesButTheLineGoesToTheEdge() {
        #expect(SplitCompare.handleX(lineX: 0, width: 400) == 22, "a line at the left edge keeps its handle on the screen")
        #expect(SplitCompare.handleX(lineX: 400, width: 400) == 378)
        #expect(SplitCompare.handleX(lineX: 200, width: 400) == 200, "in the middle the handle is on the line")
        #expect(SplitCompare.handleX(lineX: 30, width: 400) == 30)
        #expect(SplitCompare.handleX(lineX: .nan, width: 400) == 200)
        #expect(SplitCompare.handleX(lineX: 5, width: 30) == 15, "an area too narrow for the inset: the middle")
        // The line itself still reaches both edges: one side can be shown whole.
        #expect(SplitCompare.fraction(forDragAt: -30, width: 200) == 0 && SplitCompare.fraction(forDragAt: 999, width: 200) == 1)
    }
}
