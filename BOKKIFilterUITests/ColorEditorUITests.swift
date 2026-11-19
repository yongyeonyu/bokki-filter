import XCTest

final class ColorEditorUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheColourEditorEditsAutoAdjustsAndSavesANamedLook() {
        let app = XCUIApplication()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
        XCTAssertTrue(app.buttons["bokki.filter.light"].exists)
        palette.tap()
        let curve = app.descendants(matching: .any)["bokki.filter.curve"]
        XCTAssertTrue(curve.waitForExistence(timeout: 15), "the editor shows the curve")
        let red = app.buttons["bokki.filter.chart.range.0"]
        XCTAssertTrue(red.exists, "and the colour chart")
        red.tap()
        let auto = app.buttons["bokki.filter.color.auto"]
        XCTAssertTrue(auto.exists)
        auto.tap()
        let save = app.buttons["bokki.filter.color.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 5))
        let enabled = NSPredicate(format: "isEnabled == true")
        wait(for: [expectation(for: enabled, evaluatedWith: save)], timeout: 20)
        sleep(2)
        attach(app, "editor")
        save.tap()
        let field = app.textFields["Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("My glow")
        app.alerts.buttons["Save"].tap()
        let heart = app.buttons["bokki.filter.favorite"]
        XCTAssertTrue(heart.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["My glow"].waitForExistence(timeout: 10), "the saved look is chosen under its name")
        sleep(2)
        attach(app, "saved")
    }

    func testTheLightSheetOpensAndTurnsTrailsOn() {
        let app = XCUIApplication()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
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

    func testWithoutPROTheEditorOpensThePurchaseScreen() {
        let app = XCUIApplication()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto"]
        app.launch()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
        palette.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
    }
}
