import XCTest

final class ExportUITests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"] + extra
        app.launch()
        return app
    }

    func testTheOptionsSheetOpens() {
        let app = launch()
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 60))
        options.tap()
        // The list draws what is on screen: the video choices first, the rest after a scroll.
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.hd720"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.source"].exists)
        let target = app.buttons["bokki.filter.options.size.target"]
        for _ in 0..<6 where !target.exists { app.swipeUp() }
        XCTAssertTrue(target.exists)
        let photoSize = app.buttons["bokki.filter.options.photo.px1080"]
        for _ in 0..<6 where !photoSize.isHittable { app.swipeUp() }
        XCTAssertTrue(photoSize.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.options.photo.px2048"].exists)
        photoSize.tap()
        XCTAssertTrue(photoSize.isSelected, "the choice is marked")
        // Back at the top the Done button is there; a swipe down that closes the sheet ends the same way.
        let done = app.buttons["bokki.filter.options.done"]
        for _ in 0..<3 where !done.exists { app.swipeDown() }
        if done.exists { done.tap() }
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["bokki.filter.options.photo.px1080"].exists, "the sheet is closed")
    }

    func testTheSaveMenuOffersPhotosFilesAndShare() {
        let app = launch()
        let save = app.buttons["bokki.filter.share"]
        XCTAssertTrue(save.waitForExistence(timeout: 60))
        // The button is there before the picture is open, and waits disabled until it is.
        let open = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [open], timeout: 60), .completed)
        // A tap saves to Photos; a press and hold opens the menu.
        save.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["bokki.filter.save.photos"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.save.files"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.save.share"].exists)
    }

    func testTheChooseMenuOffersPhotosAndFiles() {
        let app = XCUIApplication.bokki()
        app.launch()
        let choose = app.buttons["bokki.filter.add"]
        XCTAssertTrue(choose.waitForExistence(timeout: 15))
        choose.tap()
        XCTAssertTrue(app.buttons["bokki.filter.add.photos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.add.files"].exists)
    }

    func testTryASampleOpensTheEditor() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90), "the editor is open")
        XCTAssertTrue(app.staticTexts["3 items"].waitForExistence(timeout: 10), "the three samples are a batch")
    }
}
