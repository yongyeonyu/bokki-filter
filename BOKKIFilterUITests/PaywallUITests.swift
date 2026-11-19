import XCTest

final class PaywallUITests: XCTestCase {
    /// `-BokkiDemoPhoto` opens a sample picture (a generated gradient when there is no demo.jpg in the app's Documents).
    /// A single photo is saved with a watermark without an unlock; a batch (the three samples) asks for it.
    func testSharingAfterTheTrialShowsThePaywall() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired"]
        app.launch()
        let sample = app.buttons["bokki.filter.sample"]
        XCTAssertTrue(sample.waitForExistence(timeout: 15))
        sample.tap()
        let share = app.buttons["bokki.filter.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 60))
        share.tap()
        XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.paywall.restore"].exists)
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
