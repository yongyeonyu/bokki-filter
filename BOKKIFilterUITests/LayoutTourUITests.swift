import XCTest

/// Saves screenshots of the start screen, the editor, the options sheet and the paywall in each orientation, for a visual
/// check of the layouts. Runs only when `/tmp/bokki-qa-layout-tour` exists; its contents name the output folder.
final class LayoutTourUITests: XCTestCase {
    private var folder: String?

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = (try? String(contentsOfFile: "/tmp/bokki-qa-layout-tour", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        try XCTSkipIf(folder == nil || folder?.isEmpty == true, "no tour requested")
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ screen: String, _ orientation: String) {
        sleep(2)
        let device = (ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? "device").replacingOccurrences(of: " ", with: "-")
        let suffix = ProcessInfo.processInfo.environment["BOKKI_TOUR_SUFFIX"] ?? ""
        let path = "\(folder ?? "/tmp")/\(device)-\(screen)-\(orientation)\(suffix).png"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
    }

    private let orientations: [(String, UIDeviceOrientation)] = [("portrait", .portrait), ("landscape", .landscapeLeft)]

    func testStartScreen() {
        let app = XCUIApplication.bokki()
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.choose"].waitForExistence(timeout: 30))
        for (name, orientation) in orientations {
            XCUIDevice.shared.orientation = orientation
            shot("start", name)
        }
    }

    func testEditorAndOptions() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90))
        let look = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.look.'")).element(boundBy: 1)
        XCTAssertTrue(look.waitForExistence(timeout: 60))
        look.tap()
        sleep(3)
        for (name, orientation) in orientations {
            XCUIDevice.shared.orientation = orientation
            shot("editor", name)
            app.buttons["bokki.filter.options"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
            shot("options", name)
            app.buttons["bokki.filter.options.done"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.options"].waitForExistence(timeout: 10))
            let tune = app.buttons["bokki.filter.tune"]
            if tune.waitForExistence(timeout: 5), tune.isHittable {
                tune.tap()
                if app.buttons["Done"].waitForExistence(timeout: 10) {
                    shot("tuning", name)
                    app.buttons["Done"].tap()
                    XCTAssertTrue(app.buttons["bokki.filter.options"].waitForExistence(timeout: 10))
                }
            }
        }
    }

    func testTuning() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoCustom", "-BokkiDemoShowTuning"]
        app.launch()
        for (name, orientation) in orientations {
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 90))
            XCUIDevice.shared.orientation = orientation
            shot("tuning", name)
            if name != orientations.last?.0 { XCUIDevice.shared.orientation = .portrait }
        }
    }

    func testPaywall() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "expired", "-BokkiDemoPhoto"]
        app.launch()
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90))
        for (name, orientation) in orientations {
            XCUIDevice.shared.orientation = orientation
            app.buttons["bokki.filter.share"].tap()
            XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
            shot("paywall", name)
            app.buttons["bokki.filter.paywall.close"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 10))
        }
    }
}
