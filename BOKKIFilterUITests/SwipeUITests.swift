import XCTest

final class SwipeUITests: XCTestCase {
    /// The three samples are two photos and a movie: swiping the picture turns through all of them.
    func testSwipingTurnsThroughAMixedBatch() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        let counter = app.descendants(matching: .any)["bokki.filter.itemCounter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 90), "a batch shows where it is")
        Thread.sleep(forTimeInterval: 3)
        attach(app, "1-photo")
        func swipe(left: Bool, expecting text: String, _ name: String) {
            // Not while the item before is still opening.
            let end = app.buttons["bokki.filter.share"]
            _ = end.waitForExistence(timeout: 5)
            // Both start well away from the before/after line in the middle: a swipe that starts near it moves the line.
            let from = left ? 0.85 : 0.15, to = left ? 0.5 : 0.5
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: 0.3))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: 0.3)))
            let predicate = NSPredicate(format: "label == %@", text)
            let done = expectation(for: predicate, evaluatedWith: counter)
            wait(for: [done], timeout: 60)
            Thread.sleep(forTimeInterval: 2)
            attach(app, name)
        }
        swipe(left: true, expecting: "Item 2 of 3", "2-photo")
        swipe(left: true, expecting: "Item 3 of 3", "3-video")
        swipe(left: false, expecting: "Item 2 of 3", "2-again")
    }

    /// Tapping the bottom-right and bottom-left neighbour thumbnails turns forward and backward through a batch.
    func testTappingTheCornerThumbnailsTurnsThroughABatch() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        let counter = app.descendants(matching: .any)["bokki.filter.itemCounter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 90))

        let previous = app.buttons["bokki.filter.batch.previous"]
        let next = app.buttons["bokki.filter.batch.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 30))
        XCTAssertTrue(next.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        XCTAssertFalse(previous.exists, "item 1 has no previous thumbnail button")
        XCTAssertTrue(next.isHittable)
        XCTAssertGreaterThanOrEqual(next.frame.width, 43.5)
        XCTAssertGreaterThanOrEqual(next.frame.height, 43.5)

        // Item 1 -> Item 2 via bottom-right thumbnail tap.
        next.tap()
        XCTAssertTrue(counter.wait(for: \.label, toEqual: "Item 2 of 3", timeout: 60))
        XCTAssertTrue(previous.waitForExistence(timeout: 10))
        XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        XCTAssertTrue(previous.isHittable)
        XCTAssertTrue(next.isHittable)
        XCTAssertFalse(app.staticTexts["bokki.filter.as-it-came"].exists, "tap does not latch As it came")
        attach(app, "batch-peek-item2")

        // Item 2 -> Item 3 via bottom-right thumbnail tap.
        next.tap()
        XCTAssertTrue(counter.wait(for: \.label, toEqual: "Item 3 of 3", timeout: 60))
        XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        XCTAssertFalse(next.exists, "last item has no next thumbnail button")

        // Item 3 -> Item 2 -> Item 1 via bottom-left thumbnail tap.
        previous.tap()
        XCTAssertTrue(counter.wait(for: \.label, toEqual: "Item 2 of 3", timeout: 60))
        XCTAssertTrue(previous.wait(for: \.isEnabled, toEqual: true, timeout: 30))
        previous.tap()
        XCTAssertTrue(counter.wait(for: \.label, toEqual: "Item 1 of 3", timeout: 60))
    }

    /// A touch on the split line that was dragged to the side must not leave the
    /// page-turning swipe switched off: a moment later a swipe turns the item.
    func testSwipingStillTurnsAfterTheLineWasDraggedAway() throws {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        let counter = app.descendants(matching: .any)["bokki.filter.itemCounter"]
        XCTAssertTrue(counter.waitForExistence(timeout: 90))
        Thread.sleep(forTimeInterval: 3)
        let handle = app.descendants(matching: .any)["bokki.filter.compare.handle"]
        XCTAssertTrue(handle.waitForExistence(timeout: 60))
        let before = handle.frame.midX
        handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.1, thenDragTo: handle.coordinate(withNormalizedOffset: CGVector(dx: -4, dy: 0.5)))
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(abs(handle.frame.midX - before) > 1, "the line was dragged")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        let done = expectation(for: NSPredicate(format: "label == %@", "Item 2 of 3"), evaluatedWith: counter)
        wait(for: [done], timeout: 60)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "after-the-line-was-dragged-away"
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
