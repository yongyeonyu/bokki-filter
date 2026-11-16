import XCTest

/// App Store screenshots and the preview recording, taken from the real app. Runs only when `/tmp/bokki-store-shots`
/// exists; its contents name the output folder. The runner's environment picks the scene:
/// `BOKKI_MODE` (start, editor, tuning, options, paywall, tour), `BOKKI_LOOK` (a look identifier),
/// `BOKKI_SHOT` (the file name), `BOKKI_VIDEO` (1 opens Documents/bench-4k.mov instead of Documents/demo.jpg),
/// `BOKKI_ORIENTATION` (landscape or portrait), `BOKKI_ARGS` (more debug arguments). The picture itself is whatever the caller put in the app's Documents.
final class StoreShotsUITests: XCTestCase {
    private var folder: String?
    private let environment = ProcessInfo.processInfo.environment

    override func setUpWithError() throws {
        continueAfterFailure = false
        folder = (try? String(contentsOfFile: "/tmp/bokki-store-shots", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        try XCTSkipIf(folder == nil || folder?.isEmpty == true, "no store shots requested")
        XCUIDevice.shared.orientation = environment["BOKKI_ORIENTATION"] == "landscape" ? .landscapeLeft : .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func shot(_ name: String) {
        sleep(3)
        let path = "\(folder ?? "/tmp")/\(name).png"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: path))
    }

    private func look(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.buttons["bokki.filter.look.\(identifier)"]
    }

    private func launch(access: String = "trial") -> XCUIApplication {
        let app = XCUIApplication()
        var arguments = ["-BokkiAccess", access]
        // BOKKI_ALBUM names a folder in Documents that stands in for a library album; it is opened as if picked.
        if let album = environment["BOKKI_ALBUM"], !album.isEmpty {
            arguments += ["-BokkiDemoAlbum", album, "-BokkiDemoOpenAlbum"]
        } else {
            arguments.append(environment["BOKKI_VIDEO"] == "1" ? "-BokkiDemoVideo" : "-BokkiDemoPhoto")
        }
        if let identifier = environment["BOKKI_LOOK"] { arguments += ["-BokkiDemoLook", identifier] }
        if environment["BOKKI_MODE"] == "tuning" { arguments += ["-BokkiDemoShowTuning"] }
        // Any other debug arguments, space separated (for example "-BokkiDemoFacesOff").
        arguments += (environment["BOKKI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launchArguments = arguments
        app.launch()
        return app
    }

    func testStoreScene() throws {
        let mode = environment["BOKKI_MODE"] ?? "editor"
        let name = environment["BOKKI_SHOT"] ?? mode
        if mode == "start" {
            let app = XCUIApplication()
            app.launch()
            XCTAssertTrue(app.buttons["bokki.filter.choose"].waitForExistence(timeout: 30))
            shot(name)
            return
        }
        let app = launch(access: mode == "paywall" ? "expired" : "trial")
        if mode == "tuning" {
            XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 90))
            sleep(3)
            shot(name)
            return
        }
        let share = app.buttons["bokki.filter.share"]
        XCTAssertTrue(share.waitForExistence(timeout: 90))
        if let identifier = environment["BOKKI_LOOK"] {
            let button = look(app, identifier)
            if button.waitForExistence(timeout: 30) { button.tap() }
        }
        sleep(4)
        switch mode {
        case "options":
            app.buttons["bokki.filter.options"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
            shot(name)
        case "compare":
            app.buttons["bokki.filter.compare"].tap()
            let handle = app.descendants(matching: .any).matching(identifier: "bokki.filter.compare.handle").firstMatch
            XCTAssertTrue(handle.waitForExistence(timeout: 10))
            // A little left of the middle, so more of the filtered side shows.
            let target = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.35))
            handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: target)
            shot(name)
        case "match":
            app.buttons["bokki.filter.options"].tap()
            let average = app.buttons["bokki.filter.options.match.average"]
            XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
            for _ in 0..<6 where !average.isHittable { app.swipeUp() }
            if average.exists { average.tap() }
            shot(name)
        case "album":
            let menu = app.buttons["bokki.filter.choose.more"].exists ? app.buttons["bokki.filter.choose.more"] : app.buttons["bokki.filter.choose"]
            menu.tap()
            app.buttons["bokki.filter.choose.album"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.album.sheet"].waitForExistence(timeout: 15))
            let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.album.row.'")).firstMatch
            if row.waitForExistence(timeout: 15) { row.tap() }
            _ = app.buttons["bokki.filter.album.use"].waitForExistence(timeout: 15)
            shot(name)
        case "saved":
            share.tap()
            let status = app.descendants(matching: .any)["bokki.filter.status"]
            XCTAssertTrue(status.waitForExistence(timeout: 180))
            try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder ?? "/tmp")/\(name).png"))
        case "showcase":
            // For the preview recording: a few looks, the before/after line dragged both ways, then an album picked.
            for identifier in (environment["BOKKI_TOUR"] ?? "").split(separator: ",").map(String.init) {
                let button = look(app, identifier)
                if button.waitForExistence(timeout: 10) {
                    if !button.isHittable { app.swipeLeft() }
                    button.tap()
                    sleep(2)
                }
            }
            app.buttons["bokki.filter.compare"].tap()
            let line = app.descendants(matching: .any).matching(identifier: "bokki.filter.compare.handle").firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 10))
            let window = app.windows.firstMatch
            for dx in [0.25, 0.75, 0.5] {
                line.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .press(forDuration: 0.1, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.35)),
                           withVelocity: .slow, thenHoldForDuration: 0.3)
            }
            sleep(1)
            app.buttons["bokki.filter.compare"].tap()
            app.buttons["bokki.filter.choose.more"].tap()
            app.buttons["bokki.filter.choose.album"].tap()
            let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'bokki.filter.album.row.'")).firstMatch
            if first.waitForExistence(timeout: 15) { sleep(1); first.tap() }
            let use = app.buttons["bokki.filter.album.use"]
            if use.waitForExistence(timeout: 15) { sleep(2); use.tap() }
            sleep(4)
        case "paywall":
            share.tap()
            XCTAssertTrue(app.otherElements["bokki.filter.paywall"].waitForExistence(timeout: 10))
            sleep(6)
            shot(name)
        case "tour":
            // About 20 seconds for the preview recording: a few looks, the options, then back.
            let looks = (environment["BOKKI_TOUR"] ?? "").split(separator: ",").map(String.init)
            for identifier in looks {
                let button = look(app, identifier)
                if button.waitForExistence(timeout: 10) {
                    if !button.isHittable { app.swipeLeft() }
                    button.tap()
                    sleep(3)
                }
            }
            app.buttons["bokki.filter.options"].tap()
            XCTAssertTrue(app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 10))
            sleep(3)
            app.buttons["bokki.filter.options.done"].tap()
            sleep(2)
        default:
            shot(name)
        }
    }
}
