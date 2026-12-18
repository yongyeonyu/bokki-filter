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

    /// The arrow at the start of the tool row folds the graphs and the look's name away in both orientations, and brings
    /// them back with the look still chosen. The tools, the strength and the looks stay.
    func testTheGraphsAndTheNameFoldAway() {
        let app = launchEditor()
        let name = selectSecondLook(app)
        let picture = app.images["bokki.filter.picture"]
        let fold = app.buttons["bokki.filter.panels"]
        // The graphs stand for the folded part: the look's name is also under its picture in the list, so it stays findable.
        let graph = app.descendants(matching: .any)["Histogram of the picture with this look"]
        for (orientation, label) in [(UIDeviceOrientation.portrait, "portrait"), (.landscapeLeft, "landscape")] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(graph.waitForExistence(timeout: 10), label)
            XCTAssertTrue(fold.isHittable, label)
            let before = picture.frame
            attach(app, "open-\(label)")
            fold.tap()
            XCTAssertTrue(graph.waitForNonExistence(timeout: 10), label)
            XCTAssertEqual(fold.label, "Show graphs", label)
            sleep(1)
            // The sample photo is tall: in one column it grows into the freed room. On its side the picture has its own
            // column, so there it only keeps its size.
            let growth = label == "portrait" ? 1.1 : 0.99
            XCTAssertGreaterThan(picture.frame.width * picture.frame.height, before.width * before.height * growth, label)
            XCTAssertTrue(app.sliders["Filter strength"].isHittable, "strength stays, \(label)")
            // The tools stay; a narrow column slides them sideways (대표 2026-12-09), so the last ones may be out of sight.
            XCTAssertTrue(fold.isHittable, "the tools stay, \(label)")
            XCTAssertTrue(app.buttons["bokki.filter.favorite"].exists, "the tools stay, \(label)")
            attach(app, "folded-\(label)")
            fold.tap()
            XCTAssertTrue(graph.waitForExistence(timeout: 10), label)
            XCTAssertTrue(app.staticTexts[name].firstMatch.exists, label)
        }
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

    /// Korea chip sits right after Favorites, shows the Korean looks, and picking one shows its scene tags line.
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
}
