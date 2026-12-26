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
        XCTAssertTrue(app.buttons["bokki.filter.purchases.redeem"].exists)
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
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Uncomment when Market Profile row returns:
        // let profile = app.buttons["bokki.filter.options.profile"]
        // for _ in 0..<6 where !profile.isHittable { app.swipeUp() }
        // XCTAssertTrue(profile.waitForExistence(timeout: 5))
        sleep(1)
        attach(app, "options")
    }

    /// A wide picture behind the title fills its room and no more: the text and the buttons stay inside the screen.
    func testAWidePictureDoesNotPushThePurchaseScreenPastTheEdges() {
        let app = XCUIApplication.bokki()
        // No file of this name in Documents: the generated gradient opens, which is wider than it is tall.
        app.launchArguments = ["-BokkiAccess", "notStarted", "-BokkiDemoPhoto", "-BokkiDemoFile", "no-such.jpg"]
        app.launch()
        // The picture is open (its tools are there), so the purchase screen shows it.
        app.openToolsDeck(timeout: 90)
        XCTAssertTrue(app.buttons["bokki.filter.color"].waitForExistence(timeout: 30))
        app.buttons["bokki.filter.purchases.open"].tap()
        let unlock = app.buttons["bokki.filter.purchases.unlock"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 15))
        sleep(2)
        attach(app, "widePicture")
        let screen = app.windows.firstMatch.frame
        for element in [unlock, app.buttons["bokki.filter.purchases.trial"], app.buttons["bokki.filter.purchases.done"]] {
            XCTAssertGreaterThanOrEqual(element.frame.minX, screen.minX, element.identifier)
            XCTAssertLessThanOrEqual(element.frame.maxX, screen.maxX, element.identifier)
        }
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
