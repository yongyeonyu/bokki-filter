import XCTest

final class PaywallUITests: XCTestCase {
    /// `-BokkiDemoPhoto` opens a sample picture (the bundled sample portrait when there is no demo.jpg in the app's Documents).
    /// A single photo is saved with a watermark without an unlock; a batch (the three samples) asks for it.
    func testSharingAfterTheTrialShowsThePaywall() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        let share = app.buttons["bokki.filter.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 60))
        // While the item is still opening the button is disabled (slow on a loaded Mac): wait until it can be tapped.
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: share)
        waitForExpectations(timeout: 120)
        share.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.paywall.restore"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.paywall.redeem"].exists)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "paywall-redeem"
        shot.lifetime = .keepAlways
        add(shot)
        let unlock = app.buttons["bokki.filter.paywall.unlock"]
        if !unlock.waitForExistence(timeout: 20), app.buttons["bokki.filter.paywall.retry"].exists {
            // XcodeGen puts the StoreKit file on the scheme's Run action only, so a UI test run
            // from xcodebuild can get no products. Buying itself is covered by StoreKitTests.
            throw XCTSkip("No StoreKit products in this run; the paywall offers Try Again.")
        }
        XCTAssertTrue(unlock.exists)
        XCTAssertFalse(app.buttons["bokki.filter.paywall.trial"].exists)
    }

    /// A free photo held back only by a light effect: the screen says why and offers to save it without, with the mark.
    func testAFreePhotoWithALightEffectCanBeSavedWithoutIt() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto", "-BokkiDemoLook", "original", "-BokkiDemoStamp"]
        app.launch()
        let share = app.buttons["bokki.filter.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 60))
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: share)
        waitForExpectations(timeout: 120)
        // The demo stamp goes on two seconds after the photo is on screen.
        sleep(3)
        share.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
        let note = app.staticTexts["bokki.filter.paywall.pronote"]
        XCTAssertTrue(note.waitForExistence(timeout: 10))
        XCTAssertEqual(note.label, "The light effects on this photo are part of PRO.")
        let without = app.buttons["bokki.filter.paywall.withoutpro"]
        XCTAssertTrue(without.waitForExistence(timeout: 20))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "paywall-without-pro"
        shot.lifetime = .keepAlways
        add(shot)
        without.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForNonExistence(timeout: 10))
        let after = XCTAttachment(screenshot: app.screenshot())
        after.name = "saved-without-pro"
        after.lifetime = .keepAlways
        add(after)
    }
}
