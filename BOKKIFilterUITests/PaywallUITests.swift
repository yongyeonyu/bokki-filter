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
}
