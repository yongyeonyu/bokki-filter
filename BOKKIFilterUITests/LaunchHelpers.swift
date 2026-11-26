import XCTest

extension XCUIApplication {
    /// The app as every test opens it.
    static func bokki() -> XCUIApplication { XCUIApplication() }

    /// Where the open item stands in a batch, read as "Item 1 of 3".
    var itemCounter: XCUIElement { descendants(matching: .any)["bokki.filter.itemCounter"] }

    /// Waits until a batch of `count` items is open at its first.
    func waitForBatch(of count: Int, timeout: TimeInterval) -> Bool {
        let named = NSPredicate(format: "identifier == 'bokki.filter.itemCounter' AND label == %@", "Item 1 of \(count)")
        return descendants(matching: .any).matching(named).firstMatch.waitForExistence(timeout: timeout)
    }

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
