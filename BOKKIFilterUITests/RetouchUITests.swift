import XCTest

/// The Retouch screen (2026-12-01): its four tools, a spot healed, a stroke erased, Done puts the photo back in the editor;
/// and Upscale ×2 in the save options. Screenshots of each step are kept.
final class RetouchUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func waitEnabled(_ element: XCUIElement, timeout: TimeInterval = 30) {
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: element)
        waitForExpectations(timeout: timeout)
    }

    func testRetouchToolsChangeThePhoto() {
        let app = XCUIApplication.bokki()
        // The simulator finds no faces: the sample portrait's face box stands in.
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiRetouchFace", "0.37,0.53,0.18,0.16"]
        app.launch()
        app.openToolsDeck()
        let retouch = app.buttons["bokki.filter.retouch"]
        XCTAssertTrue(retouch.waitForExistence(timeout: 60))
        sleep(2)
        retouch.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.retouch.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 20))
        // Beauty first: two sliders, no reshaping.
        let smooth = app.sliders["bokki.filter.retouch.smooth"]
        XCTAssertTrue(smooth.waitForExistence(timeout: 30))
        waitEnabled(smooth)
        XCTAssertTrue(app.sliders["bokki.filter.retouch.brighten"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.retouch.tool.beauty"].isSelected)
        attach(app, "retouch-beauty-start")
        smooth.adjust(toNormalizedSliderPosition: 0.8)
        app.sliders["bokki.filter.retouch.brighten"].adjust(toNormalizedSliderPosition: 0.6)
        waitEnabled(app.buttons["bokki.filter.retouch.undo"], timeout: 10)
        sleep(2)
        attach(app, "retouch-beauty")
        // Spot: a tap heals.
        app.buttons["bokki.filter.retouch.tool.spot"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.retouch.spot-size"].waitForExistence(timeout: 5))
        // On the cheek, as a blemish would be (on a hairline the fill mixes hair and skin).
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.43, dy: 0.42)).tap()
        sleep(3)
        attach(app, "retouch-spot")
        // Erase: a stroke is filled when the finger lifts.
        app.buttons["bokki.filter.retouch.tool.erase"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.retouch.brush-size"].waitForExistence(timeout: 5))
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.75))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.8)))
        sleep(1)
        attach(app, "retouch-erase-working")
        waitEnabled(app.buttons["bokki.filter.retouch.done"], timeout: 120)
        attach(app, "retouch-erase")
        // Restore: the colour slider and Find Scratches.
        app.buttons["bokki.filter.retouch.tool.restore"].tap()
        let revive = app.sliders["bokki.filter.retouch.revive"]
        XCTAssertTrue(revive.waitForExistence(timeout: 5))
        revive.adjust(toNormalizedSliderPosition: 0.7)
        XCTAssertTrue(app.buttons["bokki.filter.retouch.scratches"].exists)
        sleep(2)
        attach(app, "retouch-restore")
        // Undo takes back the last step.
        app.buttons["bokki.filter.retouch.undo"].tap()
        sleep(1)
        attach(app, "retouch-undo")
        app.buttons["bokki.filter.retouch.done"].tap()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: canvas)
        waitForExpectations(timeout: 120)
        XCTAssertTrue(retouch.waitForExistence(timeout: 10))
        sleep(1)
        attach(app, "retouch-done")
    }

    func testUpscaleIsASaveSize() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 60))
        options.tap()
        let upscale = app.buttons["bokki.filter.options.photo.upscale2x"]
        for _ in 0..<8 where !upscale.isHittable { app.swipeUp() }
        XCTAssertTrue(upscale.waitForExistence(timeout: 10))
        // Settings are kept between launches: start from the default.
        app.buttons["bokki.filter.options.photo.source"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.options.photo.source"].isSelected)
        upscale.tap()
        XCTAssertTrue(upscale.isSelected)
        attach(app, "options-upscale")
        app.buttons["bokki.filter.options.photo.source"].tap()
    }
}
