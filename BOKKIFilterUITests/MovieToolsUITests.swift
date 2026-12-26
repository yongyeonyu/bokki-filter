import XCTest

/// The movie panel (Trim · Enhance · Blur · Join) and the app's own looks on a photo (2026-12-01, Meitu free features).
final class MovieToolsUITests: XCTestCase {
    func testCreatorLinkWithoutFolderExplainsFiles() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        let url = try XCTUnwrap(URL(string: "bokkifilter://creator/" + UUID().uuidString))
        app.open(url)
        let note = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", ".bokkicreator")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 90))
        XCTAssertTrue(note.label.contains("2 minutes"))
        attach(app, "creator-files-hint")
    }

    func testChartMissAndCreatorAccessExplainRecovery() {
        let app = XCUIApplication.bokki()
        for (argument, text) in [("-BokkiDemoMissingQR", "white border"), ("-BokkiDemoCreatorDenied", "reopen the project")] {
            app.launchArguments = ["-BokkiAccess", "trial", argument]
            app.launch()
            let note = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
            XCTAssertTrue(note.waitForExistence(timeout: 60))
            attach(app, argument)
            app.terminate()
        }
    }

    func testSlateOffersTrimWithoutCutting() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoSlate"]
        app.launch()
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Use Trim to remove the QR.")).firstMatch
        XCTAssertTrue(note.waitForExistence(timeout: 90))
        XCTAssertTrue(note.label.contains("Pocket 3"))
        XCTAssertTrue(note.label.contains("Normal"))
        XCTAssertFalse(app.buttons["bokki.filter.log"].isEnabled)
        attach(app, "qr-trim-hint")
    }

    /// The sample batch is two photos and a movie: the movie's sparkle opens the four movie tabs.
    func testTheMoviePanelTrimsEnhancesAndExplainsJoin() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 90))
        Thread.sleep(forTimeInterval: 3)
        // To the movie: two swipes left, away from the compare line.
        for expected in ["Item 2 of 3", "Item 3 of 3"] {
            _ = app.buttons["bokki.filter.share"].waitForExistence(timeout: 10)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            let turned = expectation(for: NSPredicate(format: "label == %@", expected), evaluatedWith: app.itemCounter)
            wait(for: [turned], timeout: 60)
        }
        Thread.sleep(forTimeInterval: 2)
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 30))
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.movie.tab"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10), "a movie has its own tabs")
        XCTAssertEqual(tabs.buttons.allElementsBoundByIndex.map(\.label), ["Trim", "Enhance", "Blur", "Join"])

        // Trim: the start handle moves in, and the line says how much is kept.
        let length = app.staticTexts["bokki.filter.movie.trim.length"]
        XCTAssertTrue(length.waitForExistence(timeout: 10))
        let whole = length.label
        XCTAssertTrue(whole.hasPrefix("Keeps "), whole)
        let start = app.descendants(matching: .any)["bokki.filter.movie.trim.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(start.frame.width, 44, "a handle is easy to take hold of")
        let strip = app.descendants(matching: .any)["bokki.filter.movie.trim.strip"]
        start.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: strip.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertNotEqual(length.label, whole, "the kept length is shorter")
        XCTAssertEqual(app.staticTexts["bokki.filter.movie.trim.note"].label, "Only the part between the handles is saved.")
        attach(app, "1-trim")

        // Enhance: three switches, each with its strength, and the hint about slower saving.
        tabs.buttons["Enhance"].tap()
        let lowLight = app.switches["bokki.filter.movie.enhance.lowlight"]
        XCTAssertTrue(lowLight.waitForExistence(timeout: 5))
        XCTAssertTrue(app.switches["bokki.filter.movie.enhance.denoise"].exists)
        XCTAssertTrue(app.switches["bokki.filter.movie.enhance.colour"].exists)
        XCTAssertTrue(app.staticTexts["bokki.filter.movie.enhance.slower"].exists)
        lowLight.switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["bokki.filter.movie.enhance.lowlight.strength"].waitForExistence(timeout: 5))
        app.switches["bokki.filter.movie.enhance.colour"].switches.firstMatch.tap()
        Thread.sleep(forTimeInterval: 2)
        attach(app, "2-enhance")

        // Blur is still there; Join says it needs two movies (the sample has one).
        tabs.buttons["Blur"].tap()
        XCTAssertTrue(app.switches["bokki.filter.light.blur"].waitForExistence(timeout: 5))
        tabs.buttons["Join"].tap()
        let summary = app.staticTexts["bokki.filter.movie.join.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "Open two or more videos together to join them.")
        XCTAssertFalse(app.buttons["bokki.filter.movie.join.save"].isEnabled)
        XCTAssertTrue(app.segmentedControls["bokki.filter.movie.join.transition"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.movie.join.music"].exists, "music from the person's own files")
        attach(app, "3-join")

        // Reset clears the shown tab only: Enhance keeps its switches after Trim is reset.
        tabs.buttons["Trim"].tap()
        app.buttons["bokki.filter.light.reset"].tap()
        XCTAssertEqual(length.label, whole, "the whole movie again")
        tabs.buttons["Enhance"].tap()
        XCTAssertEqual(app.switches["bokki.filter.movie.enhance.lowlight"].value as? String, "1")
        app.buttons["bokki.filter.light.done"].tap()
    }

    /// Flash on the Light tab, Digicam and Comic on the Film tab of a photo.
    func testFlashDigicamAndComicOnAPhoto() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        app.openToolsDeck()
        let light = app.buttons["bokki.filter.light"]
        XCTAssertTrue(light.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 2)
        light.tap()
        let tabs = app.segmentedControls["bokki.filter.light.group"]
        XCTAssertTrue(tabs.waitForExistence(timeout: 10))
        tabs.buttons["Light"].tap()
        let flash = app.switches["bokki.filter.light.flash"]
        XCTAssertTrue(flash.waitForExistence(timeout: 5))
        flash.switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.flash.strength"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["bokki.filter.light.flash.note"].exists)
        Thread.sleep(forTimeInterval: 3)
        attach(app, "4-flash")
        flash.switches.firstMatch.tap()
        tabs.buttons["Film"].tap()
        let digicam = app.switches["bokki.filter.light.digicam"]
        XCTAssertTrue(digicam.waitForExistence(timeout: 5))
        digicam.switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.digicam.cast"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
        attach(app, "5-digicam")
        digicam.switches.firstMatch.tap()
        let comic = app.switches["bokki.filter.light.comic"]
        comic.switches.firstMatch.tap()
        XCTAssertTrue(app.sliders["bokki.filter.light.comic.steps"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 3)
        attach(app, "6-comic")
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
