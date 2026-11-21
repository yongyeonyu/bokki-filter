import XCTest

final class PurchasesUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// The bag left of the app's name opens the plan, the purchase and the history; the Profile row has its icon.
    func testTheBagOpensPurchasesAndTheProfileRowHasItsIcon() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "notStarted", "-BokkiDemoPhoto"]
        app.launch()
        let bag = app.buttons["bokki.filter.purchases.open"]
        XCTAssertTrue(bag.waitForExistence(timeout: 60))
        sleep(2)
        attach(app, "main")
        bag.tap()
        XCTAssertTrue(app.buttons["bokki.filter.purchases.unlock"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["bokki.filter.purchases.restore"].exists)
        // The trial goes through Apple's free confirmation; the screen says so under the button.
        XCTAssertTrue(app.buttons["bokki.filter.purchases.trial"].exists)
        XCTAssertTrue(app.staticTexts["bokki.filter.purchases.trialconfirm"].exists)
        sleep(2)
        attach(app, "purchases")
        app.swipeUp()
        sleep(1)
        attach(app, "purchasesBottom")
        app.buttons["bokki.filter.purchases.done"].tap()
        app.buttons["bokki.filter.options"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
        // The Profile row is at the bottom of the form.
        let profile = app.buttons["bokki.filter.options.profile"]
        for _ in 0..<6 where !profile.isHittable { app.swipeUp() }
        XCTAssertTrue(profile.waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "options")
    }

    /// The free version gets the purchase screen at launch.
    func testTheFreeVersionSeesThePurchaseScreenAtLaunch() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiLaunchOffer"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.purchases.unlock"].waitForExistence(timeout: 30))
        attach(app, "launchOffer")
        app.buttons["bokki.filter.purchases.done"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.purchases.open"].waitForExistence(timeout: 10))
    }
}
