import XCTest

final class ColorEditorUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheColourEditorEditsAutoAdjustsAndSavesANamedLook() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        app.openToolsDeck()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.light"].exists)
        // The debug launch picks the look after the row of thumbnails is drawn; the heart shows once a look is chosen (the
        // look's name is no sign of that: the row shows it too). Opened earlier, the editor would work on the custom slot.
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        palette.tap()
        let curve = app.descendants(matching: .any)["bokki.filter.curve"]
        XCTAssertTrue(curve.waitForExistence(timeout: 15), "the editor shows the curve")
        // Full screen: the picture on top, the controls scrolling under it.
        let preview = app.descendants(matching: .any)["bokki.filter.color.preview"]
        XCTAssertTrue(preview.exists)
        XCTAssertGreaterThan(preview.frame.height, app.frame.height * 0.3)
        XCTAssertLessThan(preview.frame.maxY, curve.frame.minY + 1)
        // Seven points on the curve, dark to light; one dragged up.
        let points = (0..<7).map { app.descendants(matching: .any)["bokki.filter.curve.point.\($0)"] }
        XCTAssertTrue(points.allSatisfy(\.exists), "seven curve points")
        XCTAssertLessThan(points[0].frame.midX, points[6].frame.midX)
        let start = points[3].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let before = points[3].value as? String
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -40)))
        XCTAssertNotEqual(points[3].value as? String, before, "the point moved")
        sleep(1)
        attach(app, "curve")
        let red = app.buttons["bokki.filter.chart.range.0"]
        XCTAssertTrue(red.exists, "and the colour chart")
        red.tap()
        let auto = app.buttons["bokki.filter.color.auto"]
        XCTAssertTrue(auto.exists)
        auto.tap()
        XCTAssertFalse(app.buttons["bokki.filter.color.save"].exists, "the editor has no save button any more")
        sleep(2)
        attach(app, "editor")
        app.buttons["Done"].firstMatch.tap()
        // The save button sits by the name, left of the tune button.
        let save = app.buttons["bokki.filter.save-look"]
        XCTAssertTrue(save.waitForExistence(timeout: 10))
        let tune = app.buttons["bokki.filter.tune"]
        XCTAssertTrue(tune.exists)
        XCTAssertLessThan(save.frame.midX, tune.frame.midX)
        attach(app, "name row")
        save.tap()
        // Named after a city of the look's country (Kyoto: Japan) that no look has yet, largest first. The first change
        // already made a look of Kyoto under the first city, so this is the next one.
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.city.picker"].waitForExistence(timeout: 5))
        let city = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.city.'")).firstMatch
        XCTAssertTrue(city.waitForExistence(timeout: 5))
        let name = String(city.label.split(separator: ",").last ?? "").trimmingCharacters(in: .whitespaces)
        city.tap()
        let heart = app.buttons["bokki.filter.favorite"]
        XCTAssertTrue(heart.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10), "the saved look is chosen under its city")
        sleep(2)
        attach(app, "saved")
        // The tools sit on a row of their own under the name; a look of one's own can be deleted there.
        let title = app.staticTexts[name].firstMatch
        let saveAgain = app.buttons["bokki.filter.save-look"]
        XCTAssertGreaterThanOrEqual(saveAgain.frame.minY, title.frame.maxY - 2)
        let trash = app.buttons["bokki.filter.delete-look"]
        XCTAssertTrue(trash.exists)
        XCTAssertLessThan(saveAgain.frame.midX, trash.frame.midX)
        trash.tap()
        let confirm = app.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        attach(app, "delete")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Original"].waitForExistence(timeout: 10), "back to the original")
        XCTAssertFalse(app.buttons["bokki.filter.delete-look"].exists)
    }

    func testTheFinishStartsFromTheChosenLook() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-miami_neon"]
        app.launch()
        app.openToolsDeck()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
        // The tools show as soon as the picture does; the debug launch picks the look after the row of thumbnails is drawn.
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        palette.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.curve"].waitForExistence(timeout: 15))
        let finish = app.buttons["Finish"]
        for _ in 0..<6 where !(finish.exists && finish.isHittable) { app.swipeUp() }
        XCTAssertTrue(finish.isHittable)
        finish.tap()
        let bloom = app.sliders["bokki.filter.finish.bloom"]
        XCTAssertTrue(bloom.waitForExistence(timeout: 5))
        XCTAssertEqual(bloom.value as? String, "80%", "Miami's own bloom")
        XCTAssertTrue(app.buttons["bokki.filter.finish.style"].exists)
        sleep(1)
        attach(app, "finish")
    }

    /// At the largest text size the panel's names grow up to xxxLarge and its sliders stay usable (2026-11-29).
    func testTheLightPanelAtTheLargestTextSize() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto",
                               "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        app.openToolsDeck()
        // Separate the layers first, so the Cutout tab has its rows.
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 60))
        cutout.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        app.segmentedControls["bokki.filter.cutout.tool"].buttons["Brush"].tap()
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.6)))
        // The cut-out sheet's own tool rows follow the text size too, with room left for the sliders.
        let blend = app.sliders["bokki.filter.cutout.blend"]
        XCTAssertTrue(blend.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(blend.frame.width, 80, "the Blend width slider keeps room beside its name and value")
        XCTAssertTrue(app.buttons["bokki.filter.cutout.done"].isHittable)
        sleep(1)
        attach(app, "cutout-tools-axxxl")
        app.buttons["bokki.filter.cutout.done"].tap()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 10))
        light.tap()
        let trails = app.switches["bokki.filter.light.trails"]
        XCTAssertTrue(trails.waitForExistence(timeout: 10))
        trails.tap()
        let length = app.sliders["bokki.filter.light.trails.length"]
        XCTAssertTrue(length.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(length.frame.width, 80, "the slider keeps room beside its name and value")
        sleep(2)
        attach(app, "light-axxxl")
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        tabs.buttons["Filter"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.look.strength"].waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "filter-axxxl")
        tabs.buttons["Cutout"].tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.cutout.outline.width"].waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "cutout-axxxl")
    }

    func testTheLightSheetOpensAndTurnsTrailsOn() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        light.tap()
        let trails = app.switches["bokki.filter.light.trails"]
        XCTAssertTrue(trails.waitForExistence(timeout: 10))
        trails.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.trails.length"].waitForExistence(timeout: 5))
        sleep(2)
        attach(app, "light")
    }

    func testBlurInTheLensTabHasKindsAndAStrength() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        tabs.buttons["Lens"].tap()
        let blur = app.switches["bokki.filter.light.blur"]
        XCTAssertTrue(blur.waitForExistence(timeout: 10))
        blur.tap()
        // Nothing is chosen: one layer, the whole picture, and a line that says how to get the other.
        XCTAssertTrue(app.switches["bokki.filter.light.blur.rest"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.sliders["bokki.filter.light.blur.rest.strength"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["bokki.filter.light.blur.note"].exists)
        XCTAssertFalse(app.switches["bokki.filter.light.blur.selected"].exists)
        let gaussian = app.buttons["bokki.filter.light.blur.rest.gaussian"]
        XCTAssertTrue(gaussian.exists)
        XCTAssertTrue(gaussian.isSelected, "Gaussian is where it starts")
        let motion = app.buttons["bokki.filter.light.blur.rest.motion"]
        XCTAssertTrue(motion.waitForExistence(timeout: 5))
        motion.tap()
        XCTAssertTrue(motion.isSelected)
        XCTAssertFalse(gaussian.isSelected)
        sleep(2)
        attach(app, "blur")
    }

    func testTheLightTabsShowTheirEffectsAndControls() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        func tab(_ name: String) {
            tabs.buttons[name].tap()
        }
        // The panel sits under the picture, so the scroll is a drag inside the panel (below the tabs), not a swipe of the whole screen. It starts at the left edge, over the names: a drag that starts on a switch or slider would move it.
        func scrollPanel(_ direction: CGFloat) {
            let from = tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: direction > 0 ? 6 : 1.5))
            let to = tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: direction > 0 ? 1.5 : 6))
            from.press(forDuration: 0.05, thenDragTo: to)
        }
        func turnOn(_ id: String, shows control: XCUIElement) {
            let toggle = app.switches["bokki.filter.light.\(id)"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), id)
            for _ in 0..<8 where !toggle.isHittable { scrollPanel(1) }
            // The effect that was open folds as this one opens, and the rows move: let them settle, then tap, and tap again if it missed.
            usleep(500_000)
            toggle.tap()
            if toggle.value as? String != "1" { usleep(500_000); toggle.tap() }
            // What the effect opens may sit below the fold of the panel: scroll down to it.
            for _ in 0..<8 where !control.waitForExistence(timeout: 1) { scrollPanel(1) }
            XCTAssertTrue(control.exists, id)
        }
        // Light
        turnOn("trails", shows: app.sliders["bokki.filter.light.trails.tint"])
        turnOn("sunrays", shows: app.sliders["bokki.filter.light.sunrays.length"])
        XCTAssertTrue(app.segmentedControls["bokki.filter.light.sunrays.position"].exists)
        turnOn("flare", shows: app.sliders["bokki.filter.light.flare.ghosts"])
        turnOn("glitter", shows: app.buttons["bokki.filter.light.glitter.shuffle"])
        attach(app, "light-tab")
        // Lens
        tab("Lens")
        turnOn("bokeh", shows: app.segmentedControls["bokki.filter.light.bokeh.shape"])
        XCTAssertTrue(app.staticTexts["bokki.filter.light.bokeh.needsCutout"].exists, "no cut-out: the blur says why it is off")
        XCTAssertFalse(app.sliders["bokki.filter.light.bokeh.blur"].isEnabled)
        turnOn("prism", shows: app.sliders["bokki.filter.light.prism.split"])
        turnOn("glow", shows: app.segmentedControls["bokki.filter.light.glow.mode"])
        turnOn("haze", shows: app.sliders["bokki.filter.light.haze.amount"])
        attach(app, "lens-tab")
        // Film
        tab("Film")
        turnOn("leak", shows: app.buttons["bokki.filter.light.leak.shuffle"])
        turnOn("damage", shows: app.buttons["bokki.filter.light.damage.shuffle"])
        turnOn("date", shows: app.staticTexts["bokki.filter.light.date.note"])
        sleep(2)
        attach(app, "film-tab")
        // The Light tab still has what was turned on.
        tab("Light")
        XCTAssertTrue(app.switches["bokki.filter.light.trails"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["bokki.filter.light.trails"].value as? String, "1")
    }

    /// Set puts the sun rays or the lens flare under the finger (대표 2026-11-27): no Across and Down, a mark on the photo
    /// that a drag moves.
    func testALightIsPlacedByHandOnThePhoto() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        app.openToolsDeck()
        app.buttons["bokki.filter.light"].tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        // A drag inside the panel, at its left edge, scrolls it.
        func scrollPanel() {
            tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 6))
                .press(forDuration: 0.05, thenDragTo: tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 1.5)))
        }
        for id in ["sunrays", "flare"] {
            let toggle = app.switches["bokki.filter.light.\(id)"]
            for _ in 0..<8 where !(toggle.exists && toggle.isHittable) { scrollPanel() }
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), id)
            toggle.tap()
            if toggle.value as? String != "1" { toggle.tap() }
            let position = app.segmentedControls["bokki.filter.light.\(id).position"]
            for _ in 0..<4 where !(position.waitForExistence(timeout: 2) && position.isHittable) { scrollPanel() }
            XCTAssertTrue(position.exists, id)
            let handle = app.descendants(matching: .any)["bokki.filter.light.\(id).handle"]
            XCTAssertFalse(handle.exists, "Auto has no mark on the photo")
            position.buttons["Set"].tap()
            XCTAssertTrue(handle.waitForExistence(timeout: 10), id)
            XCTAssertFalse(app.sliders["bokki.filter.light.\(id).x"].exists)
            XCTAssertFalse(app.sliders["bokki.filter.light.\(id).y"].exists)
            let before = handle.value as? String
            let picture = app.images["bokki.filter.picture"].firstMatch
            picture.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.7))
                .press(forDuration: 0.1, thenDragTo: picture.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.2)))
            XCTAssertNotEqual(handle.value as? String, before, "the drag moved the light")
            sleep(2)
            attach(app, "\(id)-by-hand")
            position.buttons["Auto"].tap()
            XCTAssertTrue(handle.waitForNonExistence(timeout: 10), id)
        }
    }

    /// Without PRO the tools are dimmed; a tap says they are PRO in one line and opens nothing (대표 2026-11-21).
    func testWithoutPROTheToolsSayTheyArePRO() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        light.tap()
        let status = app.descendants(matching: .any)["bokki.filter.status"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertTrue(status.label.contains("part of PRO"), status.label)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "proToolsLocked"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertFalse(app.otherElements["bokki.filter.paywall"].exists)
        XCTAssertFalse(app.switches["bokki.filter.light.trails"].exists)
        // The colour editor is PRO too (대표 2026-11-22): it stays shut and says so (read the line before it fades).
        app.buttons["bokki.filter.color"].tap()
        XCTAssertTrue(status.waitForExistence(timeout: 3) && status.label.contains("part of PRO"), "the colour editor says it is PRO")
        XCTAssertFalse(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 1))
        XCTAssertFalse(app.descendants(matching: .any)["bokki.filter.curve"].exists)
    }
}
