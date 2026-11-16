import XCTest

final class CompareUITests: XCTestCase {
    func testTheSplitLineAppearsMovesAndGoes() {
        let app = XCUIApplication()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        let compare = app.buttons["bokki.filter.compare"]
        XCTAssertTrue(compare.waitForExistence(timeout: 60))
        compare.tap()
        let handle = app.descendants(matching: .any)["bokki.filter.compare.handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 10))
        XCTAssertTrue(handle.isHittable)
        let before = handle.frame.midX
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: handle.coordinate(withNormalizedOffset: CGVector(dx: 4, dy: 0.5)))
        // The accessibility frame can lag a moment behind the drag, most when the simulator is busy.
        var moved = false
        for _ in 0..<20 where !moved {
            moved = abs(handle.frame.midX - before) > 1
            if !moved { Thread.sleep(forTimeInterval: 0.25) }
        }
        XCTAssertTrue(moved, "the line followed the drag")
        compare.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.compare.handle"].waitForNonExistence(timeout: 5))
    }
}
