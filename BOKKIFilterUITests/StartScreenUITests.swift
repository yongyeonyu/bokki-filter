import XCTest

final class StartScreenUITests: XCTestCase {
    func testStartScreenShowsPickerButton() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.choose"].waitForExistence(timeout: 15))
    }
}
