import XCTest

final class FavoritesUITests: XCTestCase {
    func testTheHeartKeepsALookAndTheTabShowsIt() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto", "-BokkiDemoLook", "shotguide-kyoto_film"]
        app.launch()
        let heart = app.buttons["bokki.filter.favorite"]
        XCTAssertTrue(heart.waitForExistence(timeout: 60))
        let kyoto = app.buttons["bokki.filter.look.shotguide-kyoto_film"]
        XCTAssertTrue(kyoto.waitForExistence(timeout: 60))
        XCTAssertTrue(kyoto.label.contains("Film, Algorithmic color"))
        let badges = XCTAttachment(screenshot: app.screenshot())
        badges.name = "Look badges"
        badges.lifetime = .keepAlways
        add(badges)
        XCTAssertEqual(heart.label, "Add to favorites")
        heart.tap()
        XCTAssertEqual(heart.label, "Remove from favorites")
        let tab = app.buttons["Favorites"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5))
        tab.tap()
        Thread.sleep(forTimeInterval: 2)
        let early = XCTAttachment(screenshot: app.screenshot())
        early.name = "after-tab"
        early.lifetime = .keepAlways
        add(early)
        XCTAssertTrue(app.buttons["bokki.filter.look.shotguide-kyoto_film"].waitForExistence(timeout: 10), "the kept look is in the tab")
        XCTAssertTrue(app.buttons["bokki.filter.look.shotguide-hanoi"].exists == false, "nothing else is")
        Thread.sleep(forTimeInterval: 2)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "favorites"
        shot.lifetime = .keepAlways
        add(shot)
        // Letting go empties the tab.
        heart.tap()
        XCTAssertTrue(app.staticTexts["No favorites yet. Tap the heart on a look."].waitForExistence(timeout: 5))
    }
}
