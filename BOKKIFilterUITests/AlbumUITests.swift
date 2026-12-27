import XCTest

/// "Album or day" from the choose menus, with the debug library (`-BokkiDemoAlbum`: five generated pictures, album "Holiday").
final class AlbumUITests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoAlbum", "ui-test-album"] + extra
        app.launch()
        return app
    }

    func testPickingAnAlbumOpensTheEditorWithItsNameAndCount() {
        let app = launch()
        let choose = app.buttons["bokki.filter.add"]
        XCTAssertTrue(choose.waitForExistence(timeout: 30))
        choose.tap()
        let entry = app.buttons["bokki.filter.add.album"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "the menu offers Album or day")
        XCTAssertEqual(entry.label, "Album or day")
        XCTAssertTrue(app.buttons["bokki.filter.add.photos"].exists && app.buttons["bokki.filter.add.files"].exists)
        entry.tap()
        XCTAssertTrue(app.descendants(matching: .any)["bokki.filter.album.sheet"].waitForExistence(timeout: 10), "the sheet is up")
        let row = app.buttons["bokki.filter.album.row.fake-album"]
        XCTAssertTrue(row.waitForExistence(timeout: 20), "the album is listed")
        XCTAssertGreaterThanOrEqual(row.frame.height, 44)
        row.tap()
        XCTAssertTrue(row.isSelected, "the chosen row is marked")
        let summary = app.staticTexts["bokki.filter.album.summary"]
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertEqual(summary.label, "5 items")
        let use = app.buttons["bokki.filter.album.use"]
        XCTAssertTrue(use.exists)
        use.tap()
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90), "the editor is open")
        XCTAssertTrue(app.waitForBatch(of: 5, timeout: 10), "the counter has the whole album")
        XCTAssertFalse(app.descendants(matching: .any)["bokki.filter.album.sheet"].exists, "the sheet is closed")
        app.openToolsDeck()
        let scopes = app.buttons["bokki.filter.panels"]
        XCTAssertTrue(scopes.waitForExistence(timeout: 10))
        scopes.tap()
        XCTAssertTrue(app.staticTexts["Holiday"].waitForExistence(timeout: 10), "the facts line names the album")
    }

    func testTheEditorMenuOffersAlbumOrDayToo() {
        let app = launch(["-BokkiDemoOpenAlbum"])
        XCTAssertTrue(app.waitForBatch(of: 5, timeout: 90), "the album opened by itself")
        XCTAssertTrue(app.buttons["bokki.filter.share"].wait(for: \.isEnabled, toEqual: true, timeout: 60))
        let more = app.buttons["bokki.filter.choose.more"]
        XCTAssertTrue(more.isHittable)
        more.tap()
        let entry = app.buttons["bokki.filter.choose.album"]
        XCTAssertTrue(entry.waitForExistence(timeout: 5))
        entry.tap()
        XCTAssertTrue(app.buttons["bokki.filter.album.row.fake-album"].waitForExistence(timeout: 20))
        app.buttons["bokki.filter.album.close"].tap()
        XCTAssertTrue(app.buttons["bokki.filter.album.row.fake-album"].waitForNonExistence(timeout: 10), "Close shuts the sheet")
        XCTAssertTrue(app.waitForBatch(of: 5, timeout: 5), "the open batch is unchanged")
    }
}
