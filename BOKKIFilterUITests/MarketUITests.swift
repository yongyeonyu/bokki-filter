import XCTest

final class MarketUITests: XCTestCase {
    override func setUpWithError() throws {
        // [MARKET_DISABLED] Temporarily disabled until user base grows (대표 2026-12-25). Remove this skip when re-enabling Filter Market UI.
        throw XCTSkip("Filter Market UI is temporarily disabled.")
    }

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

    /// The share sheet has "Choose Photo" under the preview (대표 2026-12-02); the open photo is the default, so the preview
    /// is drawn and no sample line shows. The picker itself is the system's and is only opened, then closed.
    func testTheShareSheetOffersAnotherPhoto() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoFile", "share-photo-ui", "-BokkiDemoPhoto", "-BokkiDemoMarket", "-BokkiDemoMarketShare"]
        app.launch()
        let choose = app.descendants(matching: .any)["bokki.filter.share.photo"]
        XCTAssertTrue(choose.waitForExistence(timeout: 60))
        XCTAssertTrue(choose.isHittable)
        XCTAssertFalse(app.descendants(matching: .any)["bokki.filter.share.sample"].exists, "the open photo is the user's own")
        sleep(2)
        attach(app, "share-choose-photo")
        choose.tap()
        // The system photo picker comes up over the sheet; Cancel leaves the open photo as it was.
        let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 15))
        attach(app, "share-photo-picker")
        cancel.tap()
        XCTAssertTrue(choose.waitForExistence(timeout: 10))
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

    /// Profile → Blocked creators (대표 2026-12-02): the list, Unblock, and the words when nobody is left.
    func testBlockedCreatorsCanBeUnblockedFromTheProfile() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoPoints", "-BokkiDemoBlocked"]
        app.launch()
        let row = app.buttons["bokki.filter.market.blocked"]
        XCTAssertTrue(app.buttons["bokki.filter.points.done"].waitForExistence(timeout: 60), "the profile sheet")
        for _ in 0..<8 where !row.isHittable { app.swipeUp() }
        XCTAssertTrue(row.isHittable, "Blocked creators is in the profile sheet")
        XCTAssertGreaterThanOrEqual(row.frame.height, 44)
        row.tap()
        let ingrid = app.buttons["bokki.filter.market.blocked.unblock.c4"]
        let ren = app.buttons["bokki.filter.market.blocked.unblock.c5"]
        XCTAssertTrue(ingrid.waitForExistence(timeout: 10))
        XCTAssertTrue(ren.exists)
        XCTAssertEqual(ingrid.label, "Unblock ingrid")
        XCTAssertGreaterThanOrEqual(ingrid.frame.height, 44)
        attach(app, "blocked-creators")
        ingrid.tap()
        XCTAssertTrue(ingrid.waitForNonExistence(timeout: 5), "unblocked: off the list")
        XCTAssertTrue(ren.exists)
        ren.tap()
        XCTAssertTrue(app.staticTexts["bokki.filter.market.blocked.empty"].waitForExistence(timeout: 5), "nobody left")
        attach(app, "blocked-creators-empty")
    }
}
