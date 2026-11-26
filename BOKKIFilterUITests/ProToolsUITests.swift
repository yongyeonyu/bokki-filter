import XCTest

final class ProToolsUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheEditorShowsTheProToolsAndTheCutOutPaintsAPart() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.project.save"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.close"].exists)
        sleep(2)
        attach(app, "main")
        cutout.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        // Pick, the first tool, has its Sensitivity slider; Brush swaps it for the brush size.
        XCTAssertTrue(app.sliders["bokki.filter.cutout.sensitivity"].waitForExistence(timeout: 5))
        // Lasso: the Magnetic switch (on) and its own Sensitivity; Pick's slider is gone.
        // Every tool's settings take the same room: Blend width and the picture do not move when the tool changes.
        let blendAt = app.sliders["bokki.filter.cutout.blend"].frame.minY
        let pictureAt = canvas.frame
        for name in ["Lasso", "Colour", "Brush", "Erase"] {
            app.segmentedControls["bokki.filter.cutout.tool"].buttons[name].tap()
            XCTAssertEqual(app.sliders["bokki.filter.cutout.blend"].frame.minY, blendAt, accuracy: 1, "\(name): Blend width stays")
            XCTAssertEqual(canvas.frame.height, pictureAt.height, accuracy: 1, "\(name): the picture keeps its size")
        }
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Lasso"].tap()
        XCTAssertTrue(app.switches["bokki.filter.cutout.magnetic"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["bokki.filter.cutout.magnetic"].value as? String, "1")
        XCTAssertTrue(app.sliders["bokki.filter.cutout.lasso-sensitivity"].exists)
        XCTAssertFalse(app.sliders["bokki.filter.cutout.sensitivity"].exists)
        // Colour: a tap chooses that colour; Range is there.
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Colour"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.cutout.colour-range"].waitForExistence(timeout: 5))
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).tap()
        XCTAssertTrue(app.buttons["bokki.filter.cutout.clear"].waitForExistence(timeout: 5))
        let chosen = NSPredicate(format: "isEnabled == true")
        expectation(for: chosen, evaluatedWith: app.buttons["bokki.filter.cutout.clear"])
        waitForExpectations(timeout: 15)
        attach(app, "colour")
        app.buttons["bokki.filter.cutout.undo"].tap()
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Brush"].tap()
        XCTAssertFalse(app.sliders["bokki.filter.cutout.lasso-sensitivity"].exists)
        // The brush's colour menu: any colour, or the picked one.
        XCTAssertTrue(app.buttons["bokki.filter.cutout.brush-colour"].exists)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        let clear = app.buttons["bokki.filter.cutout.clear"]
        XCTAssertTrue(clear.isEnabled, "something is chosen")
        sleep(2)
        attach(app, "cutout")
        app.buttons["bokki.filter.cutout.done"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.cutout"].waitForExistence(timeout: 5))
    }

    /// The light panel by layer (2026-11-26): without separated layers only Whole works; after the Lasso separates them, the
    /// Background and Selected layers each take their own effects and look.
    func testEachLayerTakesItsOwnLookAndEffectsInTheLightPanel() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        XCTAssertEqual(tabs.buttons.element(boundBy: 0).label, "Cutout")
        XCTAssertEqual(tabs.buttons.element(boundBy: 1).label, "Filter", "Filter is left of Light")
        tabs.buttons["Cutout"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.light.cutout.lasso"].waitForExistence(timeout: 5), "no layers yet: the way to the Lasso")
        let whole = app.buttons["bokki.filter.layer.whole"]
        let selected = app.buttons["bokki.filter.layer.selected"]
        let background = app.buttons["bokki.filter.layer.background"]
        XCTAssertFalse(whole.exists, "no layers yet, no previews")
        app.buttons["bokki.filter.light.done"].tap()
        // Separate the layers with the Lasso: paint a part with the brush.
        app.buttons["bokki.filter.cutout"].tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        XCTAssertFalse(app.sliders["bokki.filter.cutout.inside"].exists, "the Lasso only separates the layers")
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Brush"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        XCTAssertTrue(app.buttons["bokki.filter.cutout.clear"].isEnabled, "something is chosen")
        app.buttons["bokki.filter.cutout.done"].tap()
        // The three previews sit on the picture; the Background gets stars of its own and another look.
        XCTAssertTrue(background.waitForExistence(timeout: 10))
        XCTAssertTrue(whole.isSelected)
        XCTAssertLessThan(whole.frame.maxY, selected.frame.maxY)
        XCTAssertLessThan(selected.frame.maxY, background.frame.maxY)
        XCTAssertGreaterThan(whole.frame.minY, app.buttons["bokki.filter.close"].frame.midY)
        sleep(2)
        attach(app, "layers-main")
        light.tap()
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        tabs.buttons["Filter"].tap()
        background.tap()
        XCTAssertTrue(background.isSelected)
        let looks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.light.look.shotguide' AND identifier != 'bokki.filter.light.look.shotguide-kyoto_film'"))
        XCTAssertTrue(looks.firstMatch.waitForExistence(timeout: 5))
        let onScreen = looks.allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(onScreen, "a look on screen")
        onScreen?.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.look.strength"].exists)
        tabs.buttons["Light"].tap()
        let stars = app.switches["bokki.filter.light.stars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        stars.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.stars.length"].waitForExistence(timeout: 5))
        sleep(2)
        attach(app, "background-stars")
        // Selected and Whole have none of their own.
        selected.tap()
        XCTAssertTrue(selected.isSelected)
        XCTAssertEqual(stars.value as? String, "0", "the Selected layer has its own effects")
        whole.tap()
        XCTAssertEqual(stars.value as? String, "0")
        background.tap()
        XCTAssertEqual(stars.value as? String, "1", "the Background keeps its stars")
        tabs.buttons["Film"].tap()
        XCTAssertFalse(app.switches["bokki.filter.light.date"].waitForExistence(timeout: 2), "the date stamp is on the whole picture only")
        whole.tap()
        XCTAssertTrue(app.switches["bokki.filter.light.date"].waitForExistence(timeout: 5))
        tabs.buttons["Filter"].tap()
        sleep(1)
        attach(app, "whole-look")
        // The Cutout tab: Whole shows both rows; the Background takes a backdrop, the Selected layer an outline.
        tabs.buttons["Cutout"].tap()
        let white = app.buttons["bokki.filter.light.cutout.backdrop.white"]
        let solid = app.buttons["bokki.filter.light.cutout.outline.solid"]
        XCTAssertTrue(white.waitForExistence(timeout: 5))
        XCTAssertTrue(solid.exists)
        let tabsAt = tabs.frame, thumbnailAt = background.frame
        background.tap()
        XCTAssertFalse(solid.waitForExistence(timeout: 2), "no outline on the Background")
        app.buttons["bokki.filter.light.cutout.backdrop.transparent"].tap()
        sleep(2)
        attach(app, "transparent")
        white.tap()
        XCTAssertTrue(white.isSelected)
        sleep(2)
        attach(app, "white-backdrop")
        selected.tap()
        XCTAssertTrue(solid.waitForExistence(timeout: 5))
        XCTAssertFalse(white.exists, "no backdrop on the Selected layer")
        solid.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.cutout.outline.width"].isEnabled)
        sleep(2)
        attach(app, "outline")
        app.buttons["bokki.filter.light.cutout.outline.dashed"].tap()
        sleep(2)
        attach(app, "outline-dashed")
        XCTAssertEqual(tabs.frame, tabsAt, "the frame does not move")
        XCTAssertEqual(background.frame.origin, thumbnailAt.origin, "the picture does not move")
    }

    func testTappingAThingInTheCutOutChoosesItWithMobileSAM() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 60))
        cutout.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        // Pick is the first tool: a tap on the person.
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        let clear = app.buttons["bokki.filter.cutout.clear"]
        let enabled = NSPredicate(format: "isEnabled == true")
        wait(for: [expectation(for: enabled, evaluatedWith: clear)], timeout: 60)
        sleep(2)
        attach(app, "sam")
        // The tap is one step back and forward.
        let undo = app.buttons["bokki.filter.cutout.undo"], redo = app.buttons["bokki.filter.cutout.redo"]
        XCTAssertTrue(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
        undo.tap()
        XCTAssertFalse(clear.isEnabled, "nothing chosen again")
        XCTAssertTrue(redo.isEnabled)
        redo.tap()
        XCTAssertTrue(clear.isEnabled)
        // The picture takes the look only where the person is: Done, and look at it.
        app.buttons["bokki.filter.cutout.done"].tap()
        sleep(3)
        attach(app, "afterSelect")
        app.buttons["bokki.filter.cutout"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        // While Blend width is held, the chosen part is only an outline.
        let blend = app.sliders["bokki.filter.cutout.blend"]
        XCTAssertTrue(blend.exists)
        blend.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)).press(forDuration: 0.3, thenDragTo: blend.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)))
        app.buttons["bokki.filter.cutout.done"].tap()
        // The background gets a look of its own in the light panel's Look tab.
        let layer = app.buttons["bokki.filter.layer.background"]
        XCTAssertTrue(layer.waitForExistence(timeout: 10))
        layer.tap()
        app.buttons["bokki.filter.light"].tap()
        app.segmentedControls["bokki.filter.light.group"].buttons["Filter"].tap()
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.light.look.shotguide' AND identifier != 'bokki.filter.light.look.shotguide-kyoto_film'"))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5))
        let onScreen = try XCTUnwrap(picks.allElementsBoundByIndex.first { $0.isHittable }, "a look on screen")
        onScreen.tap()
        sleep(3)
        attach(app, "backgroundLook")
        app.buttons["bokki.filter.light.done"].tap()
        app.buttons["bokki.filter.cutout"].tap()
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        // Two fingers zoom in for fine work; the lasso and the brush are there.
        canvas.pinch(withScale: 2.5, velocity: 2)
        XCTAssertTrue((canvas.value as? String ?? "").hasPrefix("Zoomed"), "zoomed in: \(canvas.value ?? "")")
        let tools = app.segmentedControls["bokki.filter.cutout.tool"]
        XCTAssertTrue(tools.buttons["Lasso"].exists)
        tools.buttons["Lasso"].tap()
        sleep(1)
        attach(app, "zoomed")
        // Back on the editor: the previews pick the layer that the strength slider changes.
        app.buttons["bokki.filter.cutout.done"].tap()
        let inside = app.buttons["bokki.filter.layer.selected"], outside = app.buttons["bokki.filter.layer.background"]
        XCTAssertTrue(inside.waitForExistence(timeout: 10))
        XCTAssertLessThan(inside.frame.midY, outside.frame.midY)
        outside.tap()
        XCTAssertTrue(outside.isSelected)
        XCTAssertTrue(app.sliders["Background filter strength"].waitForExistence(timeout: 5))
        sleep(2)
        attach(app, "parts")
    }

    func testSavingAProjectAndOpeningItFromTheFirstScreen() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        let save = app.buttons["bokki.filter.project.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 90))
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 10))
        save.tap()
        let field = app.textFields["Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("UI trip")
        app.alerts.buttons["Save"].tap()
        let close = app.buttons["bokki.filter.close"]
        XCTAssertTrue(app.staticTexts["Project saved"].waitForExistence(timeout: 30))
        close.tap()
        XCTAssertTrue(app.buttons["bokki.filter.add"].waitForExistence(timeout: 10))
        attach(app, "closed")
        // A new launch finds it on the first screen.
        app.terminate()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.project.' AND identifier != 'bokki.filter.project.save'")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the project is listed")
        sleep(1)
        attach(app, "start")
        row.tap()
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 90), "the three items are back")
        // Tidy up: a project left behind would be listed by every later run.
        app.buttons["bokki.filter.close"].tap()
    }
}
