import XCTest

/// The Match colors choices in the export options: there for a batch, absent for a single item.
final class OptionsUITests: XCTestCase {
    private func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.exists || !element.isHittable { app.swipeUp() }
    }

    func testABatchOffersMatchColorsAndMarksTheChoice() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 90), "the samples are a batch")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "batch-counter"
        shot.lifetime = .keepAlways
        add(shot)
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        let average = app.buttons["bokki.filter.options.match.average"]
        scrollTo(average, in: app)
        XCTAssertTrue(average.exists, "To the average is offered")
        XCTAssertTrue(app.buttons["bokki.filter.options.match.off"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.options.match.openItem"].exists)
        average.tap()
        XCTAssertTrue(average.isSelected, "the choice is marked")
        XCTAssertFalse(app.buttons["bokki.filter.options.match.off"].isSelected)
        // Put back what the next run starts from.
        app.buttons["bokki.filter.options.match.off"].tap()
    }

    func testASingleItemHasNoMatchColors() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 60))
        options.tap()
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.hd720"].waitForExistence(timeout: 10))
        // The photo size is the last section: once it is on screen the whole list has been passed.
        let photoSize = app.buttons["bokki.filter.options.photo.px1080"]
        scrollTo(photoSize, in: app)
        XCTAssertTrue(photoSize.exists)
        XCTAssertFalse(app.buttons["bokki.filter.options.match.average"].exists)
        XCTAssertFalse(app.buttons["bokki.filter.options.match.off"].exists)
    }
}
