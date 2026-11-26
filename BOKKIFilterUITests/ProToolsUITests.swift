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

    /// With a part chosen, each light effect can lie on the whole picture, the chosen part, or everything else (2026-11-26).
    /// Without one, the choice is not shown.
    func testALightEffectCanLieOnTheChosenPartOrEverythingElse() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        // Nothing chosen yet: Stars has no place to pick.
        light.tap()
        let stars = app.switches["bokki.filter.light.stars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        stars.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.stars.length"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["bokki.filter.light.stars.place.rest"].exists)
        app.buttons["bokki.filter.light.done"].tap()
        // Paint a part with the brush.
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 10))
        cutout.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Brush"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        XCTAssertTrue(app.buttons["bokki.filter.cutout.clear"].isEnabled, "something is chosen")
        app.buttons["bokki.filter.cutout.done"].tap()
        // Now Stars offers the three places, starting on the whole picture.
        XCTAssertTrue(light.waitForExistence(timeout: 10))
        light.tap()
        let fold = app.buttons["bokki.filter.light.stars.fold"]
        XCTAssertTrue(fold.waitForExistence(timeout: 10))
        let whole = app.buttons["bokki.filter.light.stars.place.whole"]
        if !whole.waitForExistence(timeout: 2) { fold.tap() }
        XCTAssertTrue(whole.waitForExistence(timeout: 5))
        XCTAssertTrue(whole.isSelected)
        let rest = app.buttons["bokki.filter.light.stars.place.rest"]
        XCTAssertTrue(rest.exists && app.buttons["bokki.filter.light.stars.place.chosen"].exists)
        rest.tap()
        XCTAssertTrue(rest.isSelected)
        XCTAssertFalse(whole.isSelected)
        sleep(2)
        attach(app, "stars-everything-else")
        app.buttons["bokki.filter.light.stars.place.chosen"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.light.stars.place.chosen"].isSelected)
        sleep(2)
        attach(app, "stars-chosen-part")
    }

    func testThePickTabOfTheLightPanelChoosesThePartTheEffectsLieOn() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        XCTAssertEqual(tabs.buttons.element(boundBy: 0).label, "Pick", "Pick is left of Light")
        tabs.buttons["Pick"].tap()
        // The cut-out's own tools, in the panel.
        let tool = app.segmentedControls["bokki.filter.light.pick.tool"]
        XCTAssertTrue(tool.waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["bokki.filter.light.pick.sensitivity"].exists, "Pick has its Sensitivity")
        XCTAssertTrue(app.sliders["bokki.filter.light.pick.blend"].exists)
        tool.buttons["Brush"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.pick.brush"].waitForExistence(timeout: 5))
        let pad = app.descendants(matching: .any)["bokki.filter.light.pick.canvas"]
        XCTAssertTrue(pad.waitForExistence(timeout: 5))
        pad.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        let clear = app.buttons["bokki.filter.light.pick.clear"]
        XCTAssertTrue(clear.isEnabled, "something is chosen")
        XCTAssertTrue(app.buttons["bokki.filter.light.pick.undo"].isEnabled)
        sleep(1)
        attach(app, "pick-tab")
        // Then an effect on the chosen part only.
        tabs.buttons["Light"].tap()
        let stars = app.switches["bokki.filter.light.stars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        stars.tap()
        let chosen = app.buttons["bokki.filter.light.stars.place.chosen"]
        XCTAssertTrue(chosen.waitForExistence(timeout: 5), "a part is chosen: the places are offered")
        chosen.tap()
        XCTAssertTrue(chosen.isSelected)
        XCTAssertFalse(pad.exists, "outside the Pick tab the picture is the picture again")
        sleep(2)
        attach(app, "pick-tab-stars-on-part")
        // The cut-out sheet shows the same part.
        app.buttons["bokki.filter.light.done"].tap()
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 10))
        cutout.tap()
        XCTAssertTrue(app.buttons["bokki.filter.cutout.clear"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.cutout.clear"].isEnabled, "the part chosen in the panel is the cut-out's")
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
        // While a filter slider is held, the chosen part is only an outline.
        let selected = app.sliders["bokki.filter.cutout.inside"]
        XCTAssertTrue(selected.exists)
        selected.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).press(forDuration: 0.3, thenDragTo: selected.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)))
        // The background gets a look of its own from the list that comes up under the picture.
        let backgroundLook = app.buttons["bokki.filter.cutout.look.outside"]
        XCTAssertTrue(backgroundLook.exists)
        backgroundLook.tap()
        let done = app.buttons["bokki.filter.cutout.looks.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        let picks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.cutout.pick.shotguide' AND identifier != 'bokki.filter.cutout.pick.shotguide-kyoto_film'"))
        XCTAssertTrue(picks.firstMatch.waitForExistence(timeout: 5))
        let onScreen = try XCTUnwrap(picks.allElementsBoundByIndex.first { $0.isHittable }, "a look on screen")
        onScreen.tap()
        sleep(3)
        attach(app, "backgroundLook")
        done.tap()
        XCTAssertTrue(app.segmentedControls["bokki.filter.cutout.tool"].waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "afterLook")
        // Two fingers zoom in for fine work; the lasso and the brush are there.
        canvas.pinch(withScale: 2.5, velocity: 2)
        XCTAssertTrue((canvas.value as? String ?? "").hasPrefix("Zoomed"), "zoomed in: \(canvas.value ?? "")")
        let tools = app.segmentedControls["bokki.filter.cutout.tool"]
        XCTAssertTrue(tools.buttons["Lasso"].exists)
        tools.buttons["Lasso"].tap()
        sleep(1)
        attach(app, "zoomed")
        // Back on the editor: Selected on the left, Background on the right; tapping one makes the list change it.
        app.buttons["bokki.filter.cutout.done"].tap()
        let inside = app.buttons["bokki.filter.part.inside"], outside = app.buttons["bokki.filter.part.outside"]
        XCTAssertTrue(inside.waitForExistence(timeout: 10))
        XCTAssertTrue(outside.exists)
        XCTAssertLessThan(inside.frame.midX, outside.frame.midX)
        XCTAssertTrue(inside.isSelected)
        outside.tap()
        XCTAssertTrue(outside.isSelected)
        XCTAssertEqual(app.sliders["Background filter strength"].exists, true)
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
