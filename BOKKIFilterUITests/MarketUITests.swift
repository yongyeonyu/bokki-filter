import XCTest

final class MarketUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testTheFirstLaunchAsksForACountryAndANicknameAndChecksTheNickname() {
        let app = XCUIApplication.bokki(onboarding: true)
        app.launchArguments = ["-BokkiOnboarding"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.onboarding"].waitForExistence(timeout: 15))
        let field = app.textFields["bokki.filter.onboarding.nickname"]
        field.tap()
        field.typeText("1mia")
        XCTAssertTrue(app.staticTexts["Start with a letter."].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["bokki.filter.onboarding.continue"].isEnabled)
        attach(app, "onboardingProblem")
        field.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        field.typeText("Mia_ui")
        XCTAssertTrue(app.buttons["bokki.filter.onboarding.continue"].isEnabled)
        attach(app, "onboarding")
        app.buttons["bokki.filter.onboarding.continue"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.choose"].waitForExistence(timeout: 10), "on to the first screen")
    }

    func testTheMarketOpensFromTheGroupsAndSaysWhenItIsNotThereYet() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let market = app.buttons["bokki.filter.market"]
        XCTAssertTrue(market.waitForExistence(timeout: 60))
        // The chip sits at the end of the group words.
        let width = app.windows.firstMatch.frame.maxX
        for _ in 0..<6 where market.frame.maxX > width || market.frame.minX < 0 { app.buttons["All"].firstMatch.swipeLeft() }
        market.tap()
        XCTAssertTrue(app.buttons["bokki.filter.market.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.market.error"].waitForExistence(timeout: 10), "a test build has no server")
        attach(app, "market")
        app.buttons["bokki.filter.market.done"].tap()
    }
}
