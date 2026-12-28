import XCTest

/// The editor on whatever device the test runs on (iPhone, iPad): the same controls are there and reachable in
/// portrait and landscape, the arrangement follows the orientation, and turning the device keeps the selected look.
final class LayoutUITests: XCTestCase {
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launchEditor() -> XCUIApplication {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90), "the editor is open")
        // The start screen has the share button too: a look tapped before the photo is there is dropped when it opens.
        XCTAssertTrue(app.images["bokki.filter.picture"].waitForExistence(timeout: 90), "the photo is open")
        return app
    }

    private func looks(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.look.'"))
    }

    func testOriginalAndCityKeepThePreviewInPlace() {
        checkSwitches(launchEditor(), name: "photo")
    }

    func testBatchPhotoAndMovieStayInPlace() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample())
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 90))
        checkSwitches(app, name: "batch", counter: app.itemCounter)
        for index in 2...3 {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
            XCTAssertTrue(app.itemCounter.wait(for: \.label, toEqual: "Item \(index) of 3", timeout: 60))
        }
        checkSwitches(app, name: "movie", counter: app.itemCounter)
    }

    private func checkSwitches(_ app: XCUIApplication, name: String, counter: XCUIElement? = nil) {
        let picture = app.descendants(matching: .any)["bokki.filter.picture"]
        let kind = name == "movie" ? "Video" : "Photo"
        let ready = expectation(for: NSPredicate(format: "label BEGINSWITH %@", kind), evaluatedWith: picture)
        wait(for: [ready], timeout: 60)
        let original = app.buttons["bokki.filter.look.original"]
        XCTAssertTrue(original.waitForExistence(timeout: 30))
        original.tap()
        let before = picture.frame
        XCTAssertGreaterThan(before.height, 0)
        let position = counter?.frame
        attach(app, name + "-original-start")
        for id in ["shotguide-summer_platform", "original", "shotguide-summer_platform"] {
            let button = app.buttons["bokki.filter.look." + id]
            button.tap()
            XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 10))
            if let counter, let position {
                XCTAssertEqual(counter.frame.midX, position.midX, accuracy: 0.5)
                XCTAssertEqual(counter.frame.midY, position.midY, accuracy: 0.5)
            }
            let after = picture.frame
            XCTAssertEqual(after.minX, before.minX, accuracy: 0.5)
            XCTAssertEqual(after.minY, before.minY, accuracy: 0.5)
            XCTAssertEqual(after.width, before.width, accuracy: 0.5)
            XCTAssertEqual(after.height, before.height, accuracy: 0.5)
        }
        attach(app, name + "-seoul-end")
    }

    /// Picks the second look, so the strength slider is live, and returns its name.
    @discardableResult
    private func selectSecondLook(_ app: XCUIApplication) -> String {
        let list = looks(app)
        let second = list.element(boundBy: 1)
        XCTAssertTrue(second.waitForExistence(timeout: 60), "the looks are listed")
        XCTAssertTrue(second.isHittable)
        let name = second.label
        second.tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10), "the sign shows \(name)")
        return name
    }

    private func assertControlsReachable(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let share = app.buttons["bokki.filter.share"]
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(share.waitForExistence(timeout: 10), file: file, line: line)
        XCTAssertTrue(share.isHittable, "save is reachable", file: file, line: line)
        XCTAssertTrue(options.isHittable, "options is reachable", file: file, line: line)
        XCTAssertGreaterThanOrEqual(share.frame.width, 44, file: file, line: line)
        XCTAssertGreaterThanOrEqual(share.frame.height, 44, file: file, line: line)
        XCTAssertTrue(app.images["bokki.filter.picture"].exists, "the picture is there", file: file, line: line)
        let first = looks(app).element(boundBy: 0)
        XCTAssertTrue(first.exists, file: file, line: line)
        XCTAssertTrue(first.isHittable, "a look is reachable", file: file, line: line)
        XCTAssertTrue(looks(app).element(boundBy: 1).isHittable, file: file, line: line)
        let strength = app.sliders["Filter strength"]
        XCTAssertTrue(strength.exists, file: file, line: line)
        XCTAssertTrue(strength.isHittable, "strength is reachable", file: file, line: line)
    }

    func testPortraitControlsAreReachable() {
        let app = launchEditor()
        selectSecondLook(app)
        assertControlsReachable(app)
        // One column: the buttons are above the picture.
        XCTAssertLessThan(app.buttons["bokki.filter.share"].frame.midY, app.images["bokki.filter.picture"].frame.midY)
    }

    func testLandscapeControlsAreReachable() {
        let app = launchEditor()
        XCUIDevice.shared.orientation = .landscapeLeft
        selectSecondLook(app)
        assertControlsReachable(app)
        // Two columns: the picture on the leading side, the controls beside it.
        XCTAssertGreaterThan(app.buttons["bokki.filter.share"].frame.midX, app.images["bokki.filter.picture"].frame.midX)
    }

    func testTurningTheDeviceKeepsTheSelectedLook() {
        let app = launchEditor()
        let name = selectSecondLook(app)
        for orientation in [UIDeviceOrientation.landscapeRight, .portrait, .landscapeLeft, .portrait] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10), "\(name) is still selected in \(orientation.rawValue)")
            XCTAssertTrue(app.images["bokki.filter.picture"].exists, "the item is still open")
        }
    }

    /// Graphs start folded in Gallery Light; Tools -> Scopes toggles them open and closed in both orientations
    /// while keeping the look name, strength slider, and favorite button reachable.
    func testTheGraphsAndTheNameFoldAway() {
        let app = launchEditor()
        let name = selectSecondLook(app)
        let picture = app.images["bokki.filter.picture"]
        let fold = app.buttons["bokki.filter.panels"]
        let graph = app.descendants(matching: .any)["Histogram of the picture with this look"]
        XCTAssertFalse(graph.exists, "graphs start folded for a cleaner gallery canvas")
        XCTAssertTrue(app.staticTexts[name].firstMatch.exists)
        XCTAssertTrue(app.sliders["Filter strength"].isHittable)
        XCTAssertTrue(app.buttons["bokki.filter.favorite"].isHittable)
        attach(app, "looks-default-portrait")

        for (orientation, label) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            let looksFrame = picture.frame
            app.openToolsDeck()
            XCTAssertTrue(fold.waitForExistence(timeout: 10), label)
            XCTAssertTrue(fold.isHittable, label)
            XCTAssertFalse(graph.exists, "graphs stay folded in \(label)")
            XCTAssertEqual(fold.label, "Show graphs", label)
            let foldedFrame = picture.frame
            if label == "portrait" {
                XCTAssertEqual(foldedFrame.minX, looksFrame.minX, accuracy: 0.5, "Looks -> Tools keeps picture minX")
                XCTAssertEqual(foldedFrame.minY, looksFrame.minY, accuracy: 0.5, "Looks -> Tools keeps picture minY")
                XCTAssertEqual(foldedFrame.width, looksFrame.width, accuracy: 0.5, "Looks -> Tools keeps picture width")
                XCTAssertEqual(foldedFrame.height, looksFrame.height, accuracy: 0.5, "Looks -> Tools keeps picture height")
            }
            attach(app, "tools-grid-\(label)")

            fold.tap()
            XCTAssertTrue(graph.waitForExistence(timeout: 10), label)
            XCTAssertEqual(fold.label, "Hide graphs", label)
            sleep(1)
            if label == "portrait" {
                let openFrame = picture.frame
                XCTAssertGreaterThan(foldedFrame.width * foldedFrame.height, openFrame.width * openFrame.height * 1.08, label)
            }
            XCTAssertTrue(app.sliders["Filter strength"].isHittable, "strength stays, \(label)")
            XCTAssertTrue(app.buttons["bokki.filter.favorite"].exists, "favorite stays, \(label)")
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists, "look name stays, \(label)")
            attach(app, "scopes-open-\(label)")

            fold.tap()
            XCTAssertTrue(graph.waitForNonExistence(timeout: 10), label)
            XCTAssertEqual(fold.label, "Show graphs", label)
        }
        app.openLooksDeck()
        XCTAssertTrue(looks(app).element(boundBy: 0).waitForExistence(timeout: 10))
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        // The whole screen: the app's own screenshot comes out cut off with the device on its side.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheOptionsSheetOpensInLandscape() {
        let app = launchEditor()
        XCUIDevice.shared.orientation = .landscapeLeft
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        options.tap()
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.hd720"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.options.done"].isHittable, "Done can be reached")
        app.buttons["bokki.filter.options.done"].tap()
        XCTAssertTrue(options.waitForExistence(timeout: 10))
    }

    func testThePlusOnTheFirstScreenIsReachableInBothOrientations() {
        let app = XCUIApplication.bokki()
        app.launch()
        let choose = app.buttons["bokki.filter.add"]
        XCTAssertTrue(choose.waitForExistence(timeout: 15))
        XCTAssertTrue(choose.isHittable)
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
        XCTAssertTrue(choose.isHittable)
    }

    func testIPadHasTheTwoColumnsInLandscapeOnly() throws {
        try XCTSkipUnless(isPad, "iPad only")
        let app = launchEditor()
        XCUIDevice.shared.orientation = .landscapeLeft
        selectSecondLook(app)
        let window = app.windows.firstMatch.frame
        let share = app.buttons["bokki.filter.share"]
        XCTAssertGreaterThan(share.frame.minX, window.width * 0.5, "the panel is on the trailing side")
        XCTAssertLessThanOrEqual(window.maxX - app.sliders["Filter strength"].frame.minX, 480, "the panel has a comfortable width")
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        XCTAssertLessThan(share.frame.midY, app.images["bokki.filter.picture"].frame.midY, "one column in portrait")
    }

    func testFormulaGroupInStripAndGrid() {
        let app = launchEditor()
        let tab = app.buttons["bokki.filter.group.formula"]
        XCTAssertTrue(tab.waitForExistence(timeout: 30))
        XCTAssertGreaterThan(tab.frame.midX, app.buttons["Favorites"].frame.midX)
        XCTAssertLessThan(tab.frame.midX, app.buttons["Korea"].frame.midX)
        tab.tap()
        let first = looks(app).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 30))
        XCTAssertTrue(tab.isSelected)
        XCTAssertTrue(first.label.contains("Algorithmic color"))
        XCTAssertFalse(app.buttons["bokki.filter.look.original"].exists)
        let id = first.identifier
        first.tap()
        let chosen = app.buttons[id]
        XCTAssertTrue(chosen.wait(for: \.isSelected, toEqual: true, timeout: 10))
        attach(app, "formula-strip")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(chosen.wait(for: \.isHittable, toEqual: true, timeout: 15))
        XCTAssertTrue(chosen.isSelected)
        attach(app, "formula-grid")
    }

    /// Korea chip sits after the formula group, shows the Korean looks, and picking one shows its scene tags line.
    func testKoreaChipAndSceneTags() {
        let app = launchEditor()
        let korea = app.buttons["Korea"]
        XCTAssertTrue(korea.waitForExistence(timeout: 30), "Korea chip is shown")
        korea.tap()
        let seoul = app.buttons["bokki.filter.look.shotguide-summer_platform"]
        XCTAssertTrue(seoul.waitForExistence(timeout: 30), "Seoul is in Korea group")
        seoul.tap()
        let tags = app.staticTexts["bokki.filter.sceneTags"]
        XCTAssertTrue(tags.waitForExistence(timeout: 10), "scene tags line appears under the look name")
        XCTAssertTrue(tags.label.contains("·"), "tags are joined with middle dots: \(tags.label)")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "korea-chip-scene-tags"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Bottom-right Undo, Redo, and Reset controls sit beside `Looks | Tools` with >= 44pt targets in portrait and landscape,
    /// keeping the photo still and allowing Reset to be recovered with Undo.
    func testUndoRedoAndResetOnTheBottomBar() {
        let app = launchEditor()
        let looksTab = app.buttons["bokki.filter.deck.looks"]
        let toolsTab = app.buttons["bokki.filter.deck.tools"]
        let undo = app.buttons["bokki.filter.undo"]
        let redo = app.buttons["bokki.filter.redo"]
        let reset = app.buttons["bokki.filter.reset"]
        let picture = app.images["bokki.filter.picture"]

        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertTrue(redo.exists)
        XCTAssertTrue(reset.exists)
        XCTAssertFalse(undo.isEnabled, "Undo starts disabled on an untouched photo")
        XCTAssertFalse(redo.isEnabled, "Redo starts disabled on an untouched photo")
        XCTAssertFalse(reset.isEnabled, "Reset starts disabled on an untouched photo")
        XCTAssertFalse(app.buttons["bokki.filter.market"].exists, "Filter Market chip is hidden while disabled")
        XCTAssertFalse(app.buttons["bokki.filter.points.open"].exists, "Profile & points button is hidden while disabled")
        let bag = app.buttons["bokki.filter.purchases.open"]
        let save = app.buttons["bokki.filter.share"]
        XCTAssertTrue(bag.isHittable, "Purchases icon is reachable")
        XCTAssertGreaterThan(bag.frame.minX, save.frame.maxX - 1, "Purchases icon sits on the top-right to the right of Save")

        // Trailing bottom-right placement & >= 44pt non-overlapping hit targets.
        for control in [undo, redo, reset] {
            XCTAssertGreaterThanOrEqual(control.frame.width, 43.5)
            XCTAssertGreaterThanOrEqual(control.frame.height, 43.5)
        }
        XCTAssertGreaterThan(undo.frame.minX, toolsTab.frame.maxX - 1, "Undo sits to the right of Looks | Tools")
        XCTAssertGreaterThanOrEqual(redo.frame.minX, undo.frame.maxX - 1)
        XCTAssertGreaterThanOrEqual(reset.frame.minX, redo.frame.maxX - 1)
        XCTAssertEqual(undo.frame.midY, looksTab.frame.midY, accuracy: 2.0, "same bottom bar row")

        let beforeFrame = picture.frame
        let name = selectSecondLook(app)
        XCTAssertTrue(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
        XCTAssertTrue(reset.isEnabled)
        XCTAssertEqual(picture.frame.height, beforeFrame.height, accuracy: 0.5, "bottom bar keeps picture height fixed")
        attach(app, "bottom-bar-edited-portrait")

        // Undo -> Original, Redo -> Look, Reset -> Original, Undo -> Look!
        undo.tap()
        XCTAssertTrue(app.staticTexts["Original"].waitForExistence(timeout: 10))
        XCTAssertFalse(undo.isEnabled)
        XCTAssertTrue(redo.isEnabled)
        XCTAssertFalse(reset.isEnabled)

        redo.tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        XCTAssertTrue(undo.isEnabled)
        XCTAssertFalse(redo.isEnabled)
        XCTAssertTrue(reset.isEnabled)

        reset.tap()
        XCTAssertTrue(app.staticTexts["Original"].waitForExistence(timeout: 10))
        XCTAssertTrue(undo.isEnabled, "Reset is undoable")
        XCTAssertFalse(redo.isEnabled)
        XCTAssertFalse(reset.isEnabled)

        undo.tap()
        XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 10))
        XCTAssertTrue(reset.isEnabled)

        // Landscape keeps the same bottom-right controls reachable inside the side column.
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        XCTAssertTrue(undo.isHittable)
        XCTAssertTrue(reset.isHittable)
        XCTAssertGreaterThan(undo.frame.minX, toolsTab.frame.maxX - 1)
        attach(app, "bottom-bar-edited-landscape")
    }
}
