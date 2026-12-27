import XCTest

/// Text, stickers, drawing, frames (the Decorate panel) and the collage maker, with screenshots to look at.
final class DecorateUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func openDecorate(_ app: XCUIApplication) {
        app.openToolsDeck()
        let decorate = app.buttons["bokki.filter.decorate"]
        XCTAssertTrue(decorate.waitForExistence(timeout: 60))
        sleep(2)
        decorate.tap()
        XCTAssertTrue(app.buttons["bokki.filter.decor.done"].waitForExistence(timeout: 10))
    }

    func testTextStickersDrawingAndFrames() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        openDecorate(app)
        let picture = app.images["bokki.filter.picture"]
        XCTAssertTrue(picture.waitForExistence(timeout: 10))
        // Text: a new box, typed into at once.
        app.buttons["bokki.filter.decor.addText"].tap()
        let field = app.textFields["bokki.filter.decor.text"].exists ? app.textFields["bokki.filter.decor.text"] : app.textViews["bokki.filter.decor.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.typeText("Hello Busan")
        app.buttons["bokki.filter.decor.style.label"].tap()
        app.buttons["bokki.filter.decor.colour.yellow"].tap()
        let words = app.descendants(matching: .any).matching(identifier: "bokki.filter.decor.item").firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 5))
        XCTAssertEqual(words.label, "Text: Hello Busan")
        attach(app, "decor-text")
        // Move the words up by dragging them. The keyboard is up and the picture smaller than before, so the target is taken
        // from where the picture is now.
        let before = words.frame.midY
        let shown = picture.frame
        words.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.3, thenDragTo: app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: words.frame.midX, dy: shown.minY + shown.height * 0.15)), withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertLessThan(words.frame.midY, before - 20, "the words moved up")
        // Stickers.
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Stickers"].tap()
        app.buttons["bokki.filter.decor.sticker.heart"].tap()
        app.buttons["bokki.filter.decor.sticker.speech"].tap()
        let items = app.descendants(matching: .any).matching(identifier: "bokki.filter.decor.item")
        XCTAssertEqual(items.count, 3)
        XCTAssertTrue(app.buttons["bokki.filter.decor.delete"].exists)
        attach(app, "decor-stickers")
        app.buttons["bokki.filter.decor.delete"].tap()
        XCTAssertEqual(items.count, 2, "the picked sticker was deleted")
        // Drawing: a neon line across the photo, then undo and draw again.
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Draw"].tap()
        app.buttons["bokki.filter.decor.brush.neon"].tap()
        let pad = app.descendants(matching: .any)["bokki.filter.decor.pad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.75))
            .press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.6)))
        let undo = app.buttons["bokki.filter.decor.undo"]
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertFalse(undo.isEnabled)
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.8))
            .press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.65)))
        XCTAssertTrue(undo.isEnabled)
        attach(app, "decor-draw")
        // Frames, the shot-info card last.
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Frame"].tap()
        for frame in ["white", "polaroid", "film", "shotInfo"] {
            app.buttons["bokki.filter.decor.frame.\(frame)"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.decor.frame.\(frame)"].isSelected)
            sleep(1)
            attach(app, "decor-frame-\(frame)")
        }
        XCTAssertTrue(app.staticTexts["bokki.filter.decor.shotInfo"].exists)
        // Done: the panel goes, the decorated photo stays, and the tool shows it is in use.
        app.buttons["bokki.filter.decor.done"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.decorate"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.images["bokki.filter.picture"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["bokki.filter.decor.surface"].exists)
        attach(app, "decor-done")
    }

    func testTheSampleDecorationDrawsOnThePhoto() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoDecor", "-BokkiDemoFrame", "polaroid"]
        app.launch()
        app.openToolsDeck()
        XCTAssertTrue(app.buttons["bokki.filter.decorate"].waitForExistence(timeout: 60))
        sleep(3)
        attach(app, "decor-sample-polaroid")
        openDecorate(app)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "bokki.filter.decor.item").count, 2)
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Frame"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.decor.frame.polaroid"].isSelected)
        app.buttons["bokki.filter.decor.reset"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.decor.frame.none"].isSelected)
        attach(app, "decor-sample-reset-frame")
    }

    /// The frosted poster (stage 1): one tile on the Frame tab, one word under it, the photo on top and the poster below.
    func testFrostedPosterTileAndWord() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        openDecorate(app)
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Frame"].tap()
        let frosted = app.buttons["bokki.filter.decor.frame.frosted"]
        XCTAssertTrue(frosted.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["bokki.filter.decor.frame.frostedWord"].exists, "no word field until the tile is chosen")
        app.buttons["bokki.filter.decor.frame.polaroid"].tap()
        frosted.tap()
        XCTAssertTrue(frosted.isSelected)
        XCTAssertFalse(app.buttons["bokki.filter.decor.frame.polaroid"].isSelected, "one choice on the Frame tab")
        let word = app.textFields["bokki.filter.decor.frame.frostedWord"]
        XCTAssertTrue(word.waitForExistence(timeout: 5))
        XCTAssertEqual(word.value as? String, "BLOOM")
        sleep(4)
        attach(app, "decor-frosted-bloom")
        // A new word.
        word.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        sleep(1)
        word.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "SEOUL")
        XCTAssertEqual(word.value as? String, "SEOUL")
        app.keyboards.buttons["done"].firstMatch.tapIfThere()
        sleep(4)
        attach(app, "decor-frosted-seoul")
        // None takes it away.
        app.buttons["bokki.filter.decor.frame.none"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.decor.frame.none"].isSelected)
        XCTAssertFalse(word.exists)
        frosted.tap()
        XCTAssertEqual(app.textFields["bokki.filter.decor.frame.frostedWord"].value as? String, "SEOUL", "the word is kept")
        app.buttons["bokki.filter.decor.done"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.decorate"].waitForExistence(timeout: 5))
        sleep(3)
        attach(app, "decor-frosted-done")
    }

    func testWithoutProDecorateSaysSo() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "notStarted", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let decorate = app.buttons["bokki.filter.decorate"]
        XCTAssertTrue(decorate.waitForExistence(timeout: 60))
        decorate.tap()
        // The one-line notice shows for a moment, so it is checked first.
        let status = app.descendants(matching: .any)["bokki.filter.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 2))
        XCTAssertTrue(status.label.contains("Text, stickers, drawing and frames are part of PRO."), status.label)
        attach(app, "decor-locked")
        XCTAssertFalse(app.buttons["bokki.filter.decor.done"].exists)
    }

    func testEmojiHandwritingMoveAndNLEInspector() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        let save = app.buttons["bokki.filter.share"]
        guard save.waitForExistence(timeout: 60), save.wait(for: \.isEnabled, toEqual: true, timeout: 90) else {
            return XCTFail("The demo photo did not open")
        }
        openDecorate(app)

        // Emoji tab: add first preset emoji, duplicate, flip, center.
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Emoji"].tap()
        let firstEmoji = app.buttons["bokki.filter.decor.emoji.0"]
        XCTAssertTrue(firstEmoji.waitForExistence(timeout: 5))
        firstEmoji.tap()
        XCTAssertTrue(app.buttons["bokki.filter.decor.duplicate"].waitForExistence(timeout: 5))
        app.buttons["bokki.filter.decor.flip"].tap()
        app.buttons["bokki.filter.decor.duplicate"].tap()
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "bokki.filter.decor.item").count, 2)

        // Draw tab: draw a handwriting stroke, switch to Move mode, and drag the handwriting segment.
        app.segmentedControls["bokki.filter.decor.tab"].buttons["Draw"].tap()
        let pad = app.descendants(matching: .any)["bokki.filter.decor.pad"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        let moveMode = app.buttons["bokki.filter.decor.drawMode.move"]
        XCTAssertTrue(moveMode.waitForExistence(timeout: 5))
        moveMode.tap()
        let items = app.descendants(matching: .any).matching(identifier: "bokki.filter.decor.item")
        XCTAssertEqual(items.count, 3)
        attach(app, "decor-nle-emoji-handwriting")
        app.buttons["bokki.filter.decor.done"].tap()
    }

    func testVideoDecorateAndSegmentTimeline() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoSlate"]
        app.launch()
        let qrHint = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Use Trim to remove the QR.")).firstMatch
        XCTAssertTrue(qrHint.waitForExistence(timeout: 90))
        openDecorate(app)

        let tabs = app.segmentedControls["bokki.filter.decor.tab"]
        XCTAssertEqual(tabs.buttons.allElementsBoundByIndex.map(\.label), ["Text", "Emoji", "Stickers", "Draw"],
                       "video Decorate hides Frame tab")

        tabs.buttons["Emoji"].tap()
        let firstEmoji = app.buttons["bokki.filter.decor.emoji.0"]
        XCTAssertTrue(firstEmoji.waitForExistence(timeout: 5))
        firstEmoji.tap()

        let timeline = app.descendants(matching: .any)["bokki.filter.decor.timeline"]
        XCTAssertTrue(timeline.waitForExistence(timeout: 5))
        let startHandle = app.descendants(matching: .any)["bokki.filter.decor.timeline.start"]
        XCTAssertTrue(startHandle.waitForExistence(timeout: 5))
        startHandle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: timeline.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        XCTAssertTrue(app.buttons["bokki.filter.decor.timeline.full"].waitForExistence(timeout: 5),
                      "trimming segment timing reveals Full clip reset button")
        attach(app, "decor-nle-video-timeline")
        app.buttons["bokki.filter.decor.done"].tap()
    }

    func testCollageLayoutsLooksAndStyle() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoCollage", "4"]
        app.launch()
        let picture = app.images["bokki.filter.collage.picture"]
        XCTAssertTrue(picture.waitForExistence(timeout: 90))
        sleep(2)
        XCTAssertTrue(app.buttons["bokki.filter.collage.save"].isEnabled)
        attach(app, "collage-grid")
        for index in 1..<4 {
            app.buttons["bokki.filter.collage.layout.\(index)"].tap()
            sleep(1)
            attach(app, "collage-layout-\(index)")
        }
        app.buttons["bokki.filter.collage.ratio.9:16"].tap()
        app.buttons["bokki.filter.collage.layout.0"].tap()
        // Style: wider spacing, round corners, a pink background.
        app.segmentedControls["bokki.filter.collage.tab"].buttons["Style"].tap()
        app.sliders["bokki.filter.collage.spacing"].adjust(toNormalizedSliderPosition: 0.9)
        app.sliders["bokki.filter.collage.corners"].adjust(toNormalizedSliderPosition: 0.5)
        app.buttons["bokki.filter.collage.background.pink"].tap()
        sleep(1)
        attach(app, "collage-style")
        // Look: tap the first photo and give it Original.
        app.segmentedControls["bokki.filter.collage.tab"].buttons["Look"].tap()
        picture.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.25)).tap()
        let original = app.buttons["bokki.filter.collage.look.original"]
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        original.tap()
        XCTAssertTrue(original.isSelected)
        sleep(2)
        attach(app, "collage-look")
        // Freestyle.
        app.segmentedControls["bokki.filter.collage.tab"].buttons["Layout"].tap()
        app.buttons["bokki.filter.collage.freestyle"].tap()
        sleep(1)
        attach(app, "collage-freestyle")
        app.buttons["bokki.filter.collage.cancel"].tap()
        XCTAssertFalse(picture.waitForExistence(timeout: 2))
    }
}

private extension XCUIElement {
    func tapIfThere() { if exists && isHittable { tap() } }
}
