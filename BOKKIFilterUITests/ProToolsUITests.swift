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
        app.openToolsDeck()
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
        // Pick's own switch: a tap adds, or takes away.
        let add = app.buttons["bokki.filter.cutout.pick-add"], remove = app.buttons["bokki.filter.cutout.pick-remove"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        XCTAssertTrue(add.isSelected && !remove.isSelected, "a visit starts on Add")
        XCTAssertGreaterThan(add.frame.minY, canvas.frame.maxY - 1)
        XCTAssertLessThan(add.frame.maxX, remove.frame.midX, "Add, then Remove")
        remove.tap()
        XCTAssertTrue(remove.isSelected && !add.isSelected, "one tap switches")
        // Clear, Undo and Redo keep to the right edge.
        XCTAssertLessThan(remove.frame.maxX, app.buttons["bokki.filter.cutout.clear"].frame.minX)
        XCTAssertEqual(app.buttons["bokki.filter.cutout.redo"].frame.maxX, canvas.frame.maxX, accuracy: 6)
        attach(app, "tool-Pick")
        // Lasso: the Magnetic switch (on) and its own Sensitivity; Pick's slider is gone.
        // The switches and then the sliders are under the picture, and nothing moves when the tool changes.
        let blendAt = app.sliders["bokki.filter.cutout.blend"].frame.minY
        let tools = app.segmentedControls["bokki.filter.cutout.tool"]
        XCTAssertGreaterThan(tools.frame.minY, canvas.frame.maxY - 1, "the tools are under the picture")
        XCTAssertGreaterThan(app.buttons["bokki.filter.cutout.clear"].frame.midY, tools.frame.maxY, "so are the switches")
        XCTAssertGreaterThan(blendAt, app.buttons["bokki.filter.cutout.clear"].frame.midY, "the sliders are under them")
        let pictureAt = canvas.frame
        for name in ["Lasso", "Colour", "Brush", "Erase"] {
            tools.buttons[name].tap()
            attach(app, "tool-\(name)")
            XCTAssertEqual(app.sliders["bokki.filter.cutout.blend"].frame.minY, blendAt, accuracy: 1, "\(name): Blend width stays")
            XCTAssertEqual(canvas.frame.minY, pictureAt.minY, accuracy: 1, "\(name): the picture stays")
            XCTAssertEqual(canvas.frame.height, pictureAt.height, accuracy: 1, "\(name): the picture keeps its size")
        }
        tools.buttons["Lasso"].tap()
        let magnetic = app.buttons["bokki.filter.cutout.magnetic"]
        XCTAssertTrue(magnetic.waitForExistence(timeout: 5))
        XCTAssertTrue(magnetic.isSelected)
        XCTAssertTrue(app.sliders["bokki.filter.cutout.lasso-sensitivity"].isEnabled)
        XCTAssertFalse(app.sliders["bokki.filter.cutout.sensitivity"].exists)
        magnetic.tap()
        XCTAssertFalse(magnetic.isSelected)
        XCTAssertFalse(app.sliders["bokki.filter.cutout.lasso-sensitivity"].isEnabled, "it waits in its place")
        magnetic.tap()
        // Colour: a line of help until a tap chooses a colour; Range waits in its place.
        tools.buttons["Colour"].tap()
        XCTAssertTrue(app.staticTexts["Tap a colour in the photo."].waitForExistence(timeout: 5))
        let range = app.sliders["bokki.filter.cutout.colour-range"]
        XCTAssertFalse(range.isEnabled)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4)).tap()
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: range)
        waitForExpectations(timeout: 15)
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
        app.openToolsDeck()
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
        let selected = app.buttons["bokki.filter.layer.selected"]
        let background = app.buttons["bokki.filter.layer.background"]
        XCTAssertFalse(selected.exists, "no layers yet, no previews")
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
        // The two previews sit on the picture; the Background gets stars of its own and another look.
        XCTAssertTrue(background.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["bokki.filter.layer.whole"].exists, "no preview of the two together")
        XCTAssertFalse(selected.isSelected || background.isSelected, "the whole picture first")
        // The layer previews sit side by side in the pinned look header above the Tools grid, off the picture.
        let lightButton = app.buttons["bokki.filter.light"]
        XCTAssertLessThan(selected.frame.midX, background.frame.midX)
        XCTAssertEqual(selected.frame.midY, background.frame.midY, accuracy: 4)
        XCTAssertLessThanOrEqual(selected.frame.maxY, lightButton.frame.minY + 4)
        XCTAssertGreaterThan(selected.frame.minY, app.descendants(matching: .any)["bokki.filter.picture"].frame.maxY - 1)
        // Close is on the left beside Save project.
        let close = app.buttons["bokki.filter.close"], saveProject = app.buttons["bokki.filter.project.save"]
        XCTAssertGreaterThanOrEqual(close.frame.minX, saveProject.frame.maxX - 1)
        XCTAssertEqual(close.frame.midY, saveProject.frame.midY, accuracy: 2)
        sleep(2)
        attach(app, "layers-main")
        // With a layer picked the palette goes, like the heart: both act on the whole picture's look.
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.exists, "the whole picture has the palette")
        background.tap()
        XCTAssertTrue(palette.waitForNonExistence(timeout: 5), "no palette on a layer")
        XCTAssertFalse(app.buttons["bokki.filter.favorite"].exists)
        let editing = app.descendants(matching: .any)["bokki.filter.editingLayer"]
        XCTAssertEqual(editing.label, "Editing background")
        attach(app, "layer-tools")
        background.tap()
        XCTAssertTrue(palette.waitForExistence(timeout: 5))
        XCTAssertFalse(editing.exists)
        light.tap()
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        tabs.buttons["Filter"].tap()
        background.tap()
        XCTAssertTrue(background.isSelected)
        // The picture marks the picked layer: the other one is dimmed.
        let shownPicture = app.descendants(matching: .any).matching(identifier: "bokki.filter.picture").firstMatch
        XCTAssertEqual(shownPicture.value as? String, "Background layer picked")
        sleep(1)
        let kyotoTile = app.buttons["bokki.filter.light.look.shotguide-kyoto_film"]
        XCTAssertTrue(kyotoTile.label.contains("Film, Algorithmic color, Pro look"))
        attach(app, "background-picked")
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
        // Selected and the whole picture have none of their own.
        selected.tap()
        XCTAssertTrue(selected.isSelected)
        XCTAssertEqual(shownPicture.value as? String, "Selected layer picked")
        XCTAssertEqual(editing.label, "Editing selection")
        sleep(1)
        attach(app, "selected-picked")
        XCTAssertEqual(stars.value as? String, "0", "the Selected layer has its own effects")
        selected.tap() // the picked one again: the whole picture
        XCTAssertFalse(selected.isSelected)
        XCTAssertEqual(stars.value as? String, "0")
        XCTAssertNotEqual(shownPicture.value as? String, "Selected layer picked", "the whole picture dims nothing")
        background.tap()
        XCTAssertEqual(stars.value as? String, "1", "the Background keeps its stars")
        tabs.buttons["Film"].tap()
        XCTAssertFalse(app.switches["bokki.filter.light.date"].waitForExistence(timeout: 2), "the date stamp is on the whole picture only")
        background.tap()
        XCTAssertTrue(app.switches["bokki.filter.light.date"].waitForExistence(timeout: 5))
        tabs.buttons["Filter"].tap()
        sleep(1)
        attach(app, "whole-look")
        // The Cutout tab: the whole picture shows both rows; the Background takes a backdrop, the Selected layer an outline.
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
        // Only the shadow can be turned; the row waits in its place otherwise.
        let angle = app.sliders["bokki.filter.light.cutout.outline.angle"]
        XCTAssertTrue(angle.exists)
        XCTAssertFalse(angle.isEnabled)
        let shadow = app.buttons["bokki.filter.light.cutout.outline.shadow"]
        if !shadow.isHittable { app.buttons["bokki.filter.light.cutout.outline.dashed"].swipeLeft() }
        shadow.tap()
        XCTAssertTrue(angle.isEnabled && angle.isHittable)
        XCTAssertEqual(angle.value as? String, "45 degrees")
        angle.adjust(toNormalizedSliderPosition: 0.75)
        XCTAssertNotEqual(angle.value as? String, "45 degrees")
        sleep(2)
        attach(app, "outline-shadow")
        selected.tap()
        sleep(1)
        attach(app, "cutout-whole-rows")
        XCTAssertEqual(tabs.frame, tabsAt, "the frame does not move")
        XCTAssertEqual(background.frame.origin, thumbnailAt.origin, "the picture does not move")
    }

    func testTappingAThingInTheCutOutChoosesItWithMobileSAM() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        app.openToolsDeck()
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
        XCTAssertLessThan(inside.frame.midX, outside.frame.midX)
        XCTAssertTrue(outside.isSelected, "the layer picked in the light panel is still picked")
        outside.tap()
        XCTAssertFalse(outside.isSelected, "a second tap: the whole picture")
        XCTAssertTrue(app.sliders["Filter strength"].waitForExistence(timeout: 5))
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
        let alert = app.alerts["Name this project"]
        let field = alert.textFields["Name"]
        guard field.waitForExistence(timeout: 15) else { return XCTFail("Missing project name field") }
        field.tap()
        let name = "UI trip " + String(UUID().uuidString.prefix(6))
        field.typeText(name)
        let confirm = alert.buttons["Save"]
        guard confirm.wait(for: \.isHittable, toEqual: true, timeout: 15) else {
            return XCTFail("Project save confirmation is unavailable")
        }
        confirm.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let close = app.buttons["bokki.filter.close"]
        XCTAssertTrue(app.staticTexts["Project saved"].waitForExistence(timeout: 30))
        close.tap()
        XCTAssertTrue(app.buttons["bokki.filter.add"].waitForExistence(timeout: 10))
        attach(app, "closed")
        // A new launch finds it on the first screen.
        app.terminate()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.project.' AND label CONTAINS %@", name)).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the project is listed")
        sleep(1)
        attach(app, "start")
        row.tap()
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 90), "the three items are back")
        // Tidy up: a project left behind would be listed by every later run. The counter shows while the first item is
        // still opening; the close button comes with its picture.
        let tidy = app.buttons["bokki.filter.close"]
        XCTAssertTrue(tidy.waitForExistence(timeout: 90), "the first item is on screen")
        tidy.tap()
    }
}
