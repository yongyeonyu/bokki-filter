import XCTest

/// Captures for the App Store screenshots (Scripts/store_shots.py). Only runs with `TEST_RUNNER_BOKKI_SHOTS=1`; the market
/// capture needs a build made with `BOKKI_MARKET_URL=https://market.bokkiyaw.com`.
final class StoreShotsUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["BOKKI_SHOTS"] == "1", "store captures only")
    }

    func testTheAlbumAndTheDaySheets() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoAlbum", "ui-test-album"]
        app.launch()
        let choose = app.buttons["bokki.filter.add"]
        XCTAssertTrue(choose.waitForExistence(timeout: 30))
        choose.tap()
        app.buttons["bokki.filter.add.album"].tap()
        let row = app.buttons["bokki.filter.album.row.fake-album"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.tap()
        XCTAssertTrue(app.staticTexts["bokki.filter.album.summary"].waitForExistence(timeout: 10))
        sleep(1)
        attach(app, "shot-album")
        let days = app.buttons["Days"]
        if days.exists {
            days.tap()
            sleep(2)
            attach(app, "shot-day")
        }
    }

    func testTheLiveMarket() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let market = app.buttons["bokki.filter.market"]
        XCTAssertTrue(market.waitForExistence(timeout: 60))
        market.tap()
        XCTAssertTrue(app.buttons["bokki.filter.market.done"].waitForExistence(timeout: 10))
        sleep(35)
        attach(app, "shot-market")
    }

    /// One photo with a strong look each, in PRO, for the before/after scenes (the split line sits on the picture).
    func testStrongLooksOnTheSamplePhoto() {
        for look in ["golden_years_film", "brussels_comic", "berlin_gray", "hanoi", "sydney_print"] {
            let app = XCUIApplication.bokki()
            app.launchArguments = ["-BokkiAccess", "unlocked", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-\(look)"]
            app.launch()
            XCTAssertTrue(app.buttons["bokki.filter.market"].waitForExistence(timeout: 60))
            sleep(6)
            attach(app, "look-\(look)")
            app.terminate()
        }
    }

    /// The 1.0.1 tour for the App Store preview video (recorded with `simctl io recordVideo`): the cut-out picks the person,
    /// Blend width shows its edge, the Background takes its own look and stars, then a white backdrop and an outline with a
    /// shadow. Writes the start and end times to `BOKKI_MARKS` so the recording can be cut to the tour.
    func testTheNewLayerToolsForThePreview() {
        let marks = ProcessInfo.processInfo.environment["BOKKI_MARKS"]
        func mark(_ name: String) {
            guard let marks else { return }
            let line = "\(name) \(Date().timeIntervalSince1970)\n"
            if let file = FileHandle(forWritingAtPath: marks) { file.seekToEndOfFile(); file.write(Data(line.utf8)); file.closeFile() }
            else { FileManager.default.createFile(atPath: marks, contents: Data(line.utf8)) }
        }
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "unlocked", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        app.openToolsDeck(timeout: 90)
        let cutout = app.buttons["bokki.filter.cutout"]
        XCTAssertTrue(cutout.waitForExistence(timeout: 90))
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].waitForExistence(timeout: 60), "the look is chosen")
        sleep(3)
        mark("start")
        sleep(2)
        cutout.tap()
        let canvas = app.descendants(matching: .any)["bokki.filter.cutout.canvas"]
        XCTAssertTrue(canvas.waitForExistence(timeout: 10))
        sleep(1)
        canvas.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.55)).tap()
        let clear = app.buttons["bokki.filter.cutout.clear"]
        mark("pick")
        wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: clear)], timeout: 90)
        mark("picked")
        sleep(2)
        let blend = app.sliders["bokki.filter.cutout.blend"]
        blend.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
            .press(forDuration: 1.5, thenDragTo: blend.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 1.5)
        sleep(1)
        app.buttons["bokki.filter.cutout.done"].tap()
        let selected = app.buttons["bokki.filter.layer.selected"], background = app.buttons["bokki.filter.layer.background"]
        XCTAssertTrue(background.waitForExistence(timeout: 10))
        sleep(2)
        app.buttons["bokki.filter.light"].tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        tabs.buttons["Filter"].tap()
        background.tap()
        sleep(1)
        let looks = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.light.look.shotguide' AND identifier != 'bokki.filter.light.look.shotguide-kyoto_film'"))
        XCTAssertTrue(looks.firstMatch.waitForExistence(timeout: 5))
        let onScreen = looks.allElementsBoundByIndex.filter { $0.isHittable }
        onScreen.dropFirst().first?.tap() ?? onScreen.first?.tap()
        sleep(3)
        tabs.buttons["Light"].tap()
        let stars = app.switches["bokki.filter.light.stars"]
        XCTAssertTrue(stars.waitForExistence(timeout: 10))
        stars.tap()
        sleep(3)
        tabs.buttons["Cutout"].tap()
        let white = app.buttons["bokki.filter.light.cutout.backdrop.white"]
        XCTAssertTrue(white.waitForExistence(timeout: 5))
        white.tap()
        sleep(3)
        selected.tap()
        let solid = app.buttons["bokki.filter.light.cutout.outline.solid"]
        XCTAssertTrue(solid.waitForExistence(timeout: 5))
        solid.tap()
        sleep(2)
        let shadow = app.buttons["bokki.filter.light.cutout.outline.shadow"]
        if !shadow.isHittable { solid.swipeLeft() }
        shadow.tap()
        sleep(3)
        selected.tap() // the picked one again: the whole picture, nothing dimmed
        sleep(2)
        app.buttons["bokki.filter.light.done"].tap()
        sleep(4)
        mark("end")
        attach(app, "preview-end")
    }

    /// The night street and the sea from the sample batch, each with a few of the first looks on, for the scenes that need a clear change.
    func testNightAndSeaWithLooks() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "unlocked"]
        app.launch()
        XCTAssertTrue(app.trySample())
        let counter = app.descendants(matching: .any)["bokki.filter.itemCounter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 90))
        sleep(3)
        func chips() -> XCUIElementQuery {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.look.'"))
        }
        func swipeStrip(_ fromX: Double, _ toX: Double) {
            app.coordinate(withNormalizedOffset: CGVector(dx: fromX, dy: 0.9))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: toX, dy: 0.9)))
        }
        func tour(_ name: String, _ looks: [String]) {
            for id in looks {
                let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.look.' AND label CONTAINS %@", id)).firstMatch
                func visible() -> Bool { chip.exists && chip.frame.minX >= 0 && chip.frame.maxX <= app.frame.width }
                for _ in 0..<12 { swipeStrip(0.1, 0.95) }   // back to the first look
                var tries = 0
                while tries < 40, !visible() { swipeStrip(0.85, 0.35); tries += 1 }
                guard visible() else { continue }
                chip.tap()
                sleep(4)
                attach(app, "\(name)-\(id)")
            }
        }
        for (position, name, looks) in [("Item 2 of 3", "night", ["Hanoi", "Sydney", "Berlin"]), ("Item 3 of 3", "sea", ["Manila", "Singapore", "Helsinki", "Maldives", "Bangkok"])] {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            let done = expectation(for: NSPredicate(format: "label == %@", position), evaluatedWith: counter)
            wait(for: [done], timeout: 60)
            sleep(2)
            tour(name, looks)
        }
    }
}
