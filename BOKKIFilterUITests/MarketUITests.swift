import XCTest

final class MarketUITests: XCTestCase {
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    func testNothingIsAskedAtLaunchAndProfileIsInTheSettings() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.options"].waitForExistence(timeout: 60), "straight to the editor, no sign-up screen")
        app.buttons["bokki.filter.options"].tap()
        let row = app.buttons["bokki.filter.options.profile"]
        XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
        // Profile is the last row of the settings: scroll down to it.
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable)
        row.tap()
        XCTAssertTrue(app.textFields["bokki.filter.profile.nickname"].waitForExistence(timeout: 10), "the nickname can be set here")
        XCTAssertTrue(app.buttons["bokki.filter.profile.save"].exists)
        attach(app, "profile")
    }

    func testTheMarketOpensFromTheGroupsAndSaysWhenItIsNotThereYet() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let market = app.buttons["bokki.filter.market"]
        XCTAssertTrue(market.waitForExistence(timeout: 60))
        // The chip is the first of the group words, before All.
        XCTAssertLessThan(market.frame.minX, app.buttons["All"].firstMatch.frame.minX)
        market.tap()
        XCTAssertTrue(app.buttons["bokki.filter.market.done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.market.error"].waitForExistence(timeout: 10), "a test build has no server")
        attach(app, "market")
        // Share is on the market itself: it lists the looks that can go up (or says how to make one; the simulator may keep
        // looks saved by other tests).
        let share = app.buttons["bokki.filter.market.share"]
        XCTAssertTrue(share.exists)
        share.tap()
        XCTAssertTrue(app.navigationBars["Share a look"].waitForExistence(timeout: 10))
        attach(app, "share-picker")
        app.buttons["Cancel"].tap()
        app.buttons["bokki.filter.market.done"].tap()
    }

    func testACardOpensUpCloseWithStrengthAndTheLineAndAnOwnLookCanBeDeleted() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoMarket", "-BokkiDemoMarketAccount", "-BokkiDemoMarketCards"]
        app.launch()
        let open = app.descendants(matching: .any)["bokki.filter.market.open.demo1"]
        XCTAssertTrue(open.waitForExistence(timeout: 60))
        open.tap()
        let strength = app.sliders["bokki.filter.market.detail.strength"]
        XCTAssertTrue(strength.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.market.detail.split"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.market.detail.get"].exists)
        strength.adjust(toNormalizedSliderPosition: 0.5)
        sleep(1)
        attach(app, "detail")
        app.buttons["Done"].firstMatch.tap()
        // The first card is the person's own: its … menu deletes it from the market, after asking.
        let cards = app.buttons.matching(identifier: "More")
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        cards.firstMatch.tap()
        let delete = app.buttons["bokki.filter.market.delete.demo0"]
        XCTAssertTrue(delete.waitForExistence(timeout: 5))
        delete.tap()
        let confirm = app.buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        attach(app, "delete")
        confirm.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.market.open.demo0"].waitForNonExistence(timeout: 10))
    }
}
