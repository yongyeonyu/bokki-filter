import XCTest

extension XCUIApplication {
    /// The app as every test opens it.
    static func bokki() -> XCUIApplication { XCUIApplication() }

    /// The plus in the middle, then "Sample" in its menu. False when either is missing.
    func trySample() -> Bool {
        let add = buttons["bokki.filter.add"]
        guard add.waitForExistence(timeout: 15) else { return false }
        add.tap()
        let sample = buttons["bokki.filter.sample"]
        guard sample.waitForExistence(timeout: 5) else { return false }
        sample.tap()
        return true
    }
}
