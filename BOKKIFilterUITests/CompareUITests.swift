import XCTest

final class CompareUITests: XCTestCase {
    func testTheSplitLineIsAlwaysThereAndMoves() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        let handle = app.descendants(matching: .any)["bokki.filter.compare.handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 60), "the line needs no button")
        XCTAssertFalse(app.buttons["bokki.filter.compare"].exists, "and the toolbar has no compare button")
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
    }

    func testClosingLeavesAPlusThatOpensThePickerAgain() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        let sample = app.buttons["bokki.filter.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        sample.tap()
        let close = app.buttons["bokki.filter.close"]
        XCTAssertTrue(close.waitForExistence(timeout: 90))
        XCTAssertTrue(app.staticTexts["3 items"].waitForExistence(timeout: 10))
        close.tap()
        let add = app.buttons["bokki.filter.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "a plus is left where the picture was")
        XCTAssertFalse(app.staticTexts["3 items"].exists, "the whole selection is gone")
        XCTAssertFalse(close.exists)
        add.tap()
        XCTAssertTrue(app.buttons["bokki.filter.add.photos"].waitForExistence(timeout: 5), "the plus offers the sources again")
    }
}
