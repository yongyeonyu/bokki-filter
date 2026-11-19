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
    }

    func testTheFinishStartsFromTheChosenLook() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-miami_neon"]
        app.launch()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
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

    func testTheLightSheetOpensAndTurnsTrailsOn() {
        let app = XCUIApplication.bokki()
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
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto"]
        app.launch()
        let palette = app.buttons["bokki.filter.color"]
        XCTAssertTrue(palette.waitForExistence(timeout: 60))
        palette.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
    }
}
