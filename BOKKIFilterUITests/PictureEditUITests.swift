import XCTest

/// Crop and Adjust (2026-12-01): the two buttons in the tool row open one panel under the picture.
final class PictureEditUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testCropFramesThePictureAndAdjustMovesItsSliders() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        app.openToolsDeck()
        let crop = app.buttons["bokki.filter.crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.adjust"].exists)
        sleep(2)
        let picture = app.descendants(matching: .any)["bokki.filter.picture"]
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        let before = picture.frame
        attach(app, "1-tools")

        // Crop: the panel takes the place of the looks; the box is on the picture.
        crop.tap()
        XCTAssertTrue(app.buttons["bokki.filter.picture.done"].waitForExistence(timeout: 5))
        let box = app.descendants(matching: .any)["bokki.filter.crop.box"]
        XCTAssertTrue(box.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.crop.ratio.original"].isSelected)
        XCTAssertFalse(app.buttons["bokki.filter.picture.reset"].isEnabled, "nothing to reset yet")
        attach(app, "2-crop-open")
        app.buttons["bokki.filter.crop.ratio.square"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.crop.ratio.square"].isSelected)
        let square = box.frame
        XCTAssertTrue(app.buttons["bokki.filter.picture.reset"].isEnabled)
        attach(app, "3-crop-square")
        // Drag a corner inward: the box stays square.
        let corner = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: square.maxX - 4, dy: square.maxY - 4))
        corner.press(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -60, dy: -60)))
        sleep(1)
        attach(app, "4-crop-dragged")
        app.buttons["bokki.filter.crop.rotate"].tap()
        app.buttons["bokki.filter.crop.flip"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.crop.flip"].isSelected)
        app.sliders["bokki.filter.crop.straighten"].adjust(toNormalizedSliderPosition: 0.6)
        sleep(2)
        attach(app, "5-crop-turned-straightened")
        app.buttons["bokki.filter.picture.done"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.crop"].waitForExistence(timeout: 5))
        sleep(3)
        let framed = picture.frame
        XCTAssertEqual(framed.width, framed.height, accuracy: 3, "the saved picture is square")
        // The portrait picture filled the height, so the square shows in its width.
        XCTAssertNotEqual(framed.width, before.width, accuracy: 3)
        attach(app, "6-cropped")

        // Adjust: Auto first, an icon per adjustment, one slider.
        app.buttons["bokki.filter.adjust"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.adjust.auto"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.adjust.exposure"].isSelected)
        app.buttons["bokki.filter.adjust.auto"].tap()
        sleep(2)
        attach(app, "7-adjust-auto")
        app.buttons["bokki.filter.adjust.contrast"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.adjust.contrast"].isSelected)
        let slider = app.sliders["bokki.filter.adjust.slider"]
        slider.adjust(toNormalizedSliderPosition: 0.85)
        XCTAssertNotEqual(app.buttons["bokki.filter.adjust.contrast"].value as? String, "Not changed")
        app.buttons["bokki.filter.adjust.vignette"].tap()
        slider.adjust(toNormalizedSliderPosition: 0.7)
        app.buttons["bokki.filter.adjust.grain"].tap()
        slider.adjust(toNormalizedSliderPosition: 0.5)
        sleep(2)
        attach(app, "8-adjust-sliders")
        // Reset is for the Adjust tab alone: the crop stays.
        app.buttons["bokki.filter.picture.reset"].tap()
        XCTAssertEqual(app.buttons["bokki.filter.adjust.contrast"].value as? String, "Not changed")
        XCTAssertFalse(app.buttons["bokki.filter.picture.reset"].isEnabled)
        app.buttons["bokki.filter.picture.done"].tap()
        sleep(2)
        XCTAssertEqual(picture.frame.width, picture.frame.height, accuracy: 3, "the crop stays after the adjustments are reset")
        attach(app, "9-done")
    }

    func testWithoutProTheToolsAreDimmedAndSaySo() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let crop = app.buttons["bokki.filter.crop"]
        XCTAssertTrue(crop.waitForExistence(timeout: 60))
        crop.tap()
        let status = app.descendants(matching: .any)["bokki.filter.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "Crop and rotate are part of PRO.")
        XCTAssertFalse(app.buttons["bokki.filter.picture.done"].exists)
        attach(app, "free-crop")
    }
}
