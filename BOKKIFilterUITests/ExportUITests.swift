import XCTest

final class ExportUITests: XCTestCase {
    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial", "-BokkiDemoPhoto"] + extra
        app.launch()
        return app
    }

    func testAgentReviewCancelAndApply() {
        let app = launch()
        let options = app.buttons["bokki.filter.options"]
        let save = app.buttons["bokki.filter.share"]
        guard save.waitForExistence(timeout: 60), save.wait(for: \.isEnabled, toEqual: true, timeout: 90) else {
            return XCTFail("The demo photo did not open")
        }
        options.tap()
        for action in ["cancel", "apply"] {
            let link = app.buttons["bokki.filter.options.agents"]
            guard app.buttons["bokki.filter.options.done"].waitForExistence(timeout: 15) else {
                return XCTFail("Export options did not open")
            }
            for _ in 0..<3 where !link.exists || !link.isHittable { app.swipeUp() }
            guard link.exists, link.isHittable else { return XCTFail("AI Agents is not reachable") }
            link.tap()
            XCTAssertTrue(app.buttons["bokki.filter.agent.apply"].waitForExistence(timeout: 45))
            XCTAssertFalse(app.buttons["bokki.filter.agent.approvePreview"].exists)
            XCTAssertFalse(app.buttons["bokki.filter.agent.declinePreview"].exists)
            if action == "cancel" {
                let manual = app.buttons["Open BOKKI BYOA"]
                for _ in 0..<4 where !manual.exists || !manual.isHittable { app.swipeUp() }
                XCTAssertTrue(manual.exists)
                XCTAssertFalse(app.buttons["Let BYOA manage AI connections for this app"].exists)
            }
            let shot = XCTAttachment(screenshot: app.screenshot())
            shot.name = "agent-review-" + action
            shot.lifetime = .keepAlways
            add(shot)
            let button = app.buttons["bokki.filter.agent." + action]
            for _ in 0..<4 where !button.exists || !button.isHittable { app.swipeDown() }
            button.tap()
        }
        XCTAssertTrue(options.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["bokki.filter.look.original"].isSelected)
    }

    func testBYOAManagerHandoffAndReturn() {
        let app = launch()
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90))
        let original = app.buttons["bokki.filter.look.original"]
        XCTAssertTrue(original.isSelected)
        options.tap()
        let agents = app.buttons["bokki.filter.options.agents"]
        for _ in 0..<4 where !agents.exists || !agents.isHittable { app.swipeUp() }
        guard agents.exists, agents.isHittable else { return XCTFail("AI Agents is not reachable") }
        agents.tap()
        let apply = app.buttons["bokki.filter.agent.apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 45))
        let open = app.buttons["Open BOKKI BYOA"]
        for _ in 0..<4 where !open.exists || !open.isHittable { app.swipeUp() }
        guard open.exists, open.isHittable else { return XCTFail("BYOA is not reachable") }
        XCTAssertFalse(app.buttons["Let BYOA manage AI connections for this app"].exists)
        open.tap()

        // Never unlock the manager or read its private account contents.
        let manager = XCUIApplication(bundleIdentifier: "com.bokki.byoa.manager")
        let missing = app.staticTexts["Install BOKKI BYOA to manage AI connections."]
        if manager.wait(for: .runningForeground, timeout: 15) {
            print("BYOA_MANAGER_FOREGROUND")
            app.activate()
        } else {
            XCTAssertTrue(missing.waitForExistence(timeout: 5))
            print("BYOA_MANAGER_MISSING")
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        let cancel = app.buttons["bokki.filter.agent.cancel"]
        for _ in 0..<4 where !cancel.exists || !cancel.isHittable { app.swipeDown() }
        guard cancel.exists, cancel.isHittable else { return XCTFail("Review was not restored") }
        cancel.tap()
        let done = app.buttons["bokki.filter.options.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        XCTAssertTrue(original.waitForExistence(timeout: 15))
        XCTAssertTrue(original.isSelected)
    }

    func testBYOAConnectLinkOpensExistingSettings() {
        let app = launch()
        let picture = app.images["bokki.filter.picture"]
        let seoul = app.buttons["bokki.filter.look.shotguide-summer_platform"]
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90))
        XCTAssertTrue(picture.waitForExistence(timeout: 45))
        XCTAssertTrue(seoul.waitForExistence(timeout: 20))
        seoul.tap()
        XCTAssertTrue(seoul.isSelected)
        let link = URL(string: "bokki-byoa-filter://connect")!
        XCUIDevice.shared.system.open(link)
        let cancel = app.buttons["bokki.filter.agent.cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 20))
        XCUIDevice.shared.system.open(link)
        XCTAssertTrue(cancel.waitForExistence(timeout: 15))
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "byoa-connect-link"
        shot.lifetime = .keepAlways
        add(shot)
        for _ in 0..<4 where !cancel.isHittable { app.swipeUp() }
        XCTAssertTrue(cancel.isHittable)
        cancel.tap()
        let done = app.buttons["bokki.filter.options.done"]
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        XCTAssertTrue(picture.waitForExistence(timeout: 15))
        XCTAssertTrue(seoul.waitForExistence(timeout: 15))
        XCTAssertTrue(seoul.isSelected)
    }

    func testTheOptionsSheetOpens() {
        let app = launch()
        let options = app.buttons["bokki.filter.options"]
        XCTAssertTrue(options.waitForExistence(timeout: 60))
        options.tap()
        // The list draws what is on screen: the video choices first, the rest after a scroll.
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.hd720"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.options.resolution.source"].exists)
        let target = app.buttons["bokki.filter.options.size.target"]
        for _ in 0..<6 where !target.exists { app.swipeUp() }
        XCTAssertTrue(target.exists)
        let photoSize = app.buttons["bokki.filter.options.photo.px1080"]
        for _ in 0..<6 where !photoSize.isHittable { app.swipeUp() }
        XCTAssertTrue(photoSize.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.options.photo.px2048"].exists)
        photoSize.tap()
        XCTAssertTrue(photoSize.isSelected, "the choice is marked")
        // Back at the top the Done button is there; a swipe down that closes the sheet ends the same way.
        let done = app.buttons["bokki.filter.options.done"]
        for _ in 0..<3 where !done.exists { app.swipeDown() }
        if done.exists { done.tap() }
        XCTAssertTrue(options.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["bokki.filter.options.photo.px1080"].exists, "the sheet is closed")
    }

    func testTheSaveMenuOffersPhotosFilesAndShare() {
        let app = launch()
        let save = app.buttons["bokki.filter.share"]
        XCTAssertTrue(save.waitForExistence(timeout: 60))
        // The button is there before the picture is open, and waits disabled until it is.
        let open = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: save)
        XCTAssertEqual(XCTWaiter().wait(for: [open], timeout: 60), .completed)
        // A tap saves to Photos; a press and hold opens the menu.
        save.press(forDuration: 1.2)
        XCTAssertTrue(app.buttons["bokki.filter.save.photos"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["bokki.filter.save.files"].exists)
        XCTAssertTrue(app.buttons["bokki.filter.save.share"].exists)
    }

    func testTheChooseMenuOffersPhotosAndFiles() {
        let app = XCUIApplication.bokki()
        app.launch()
        let choose = app.buttons["bokki.filter.add"]
        XCTAssertTrue(choose.waitForExistence(timeout: 15))
        choose.tap()
        XCTAssertTrue(app.buttons["bokki.filter.add.photos"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["bokki.filter.add.files"].exists)
    }

    func testTryASampleOpensTheEditor() {
        let app = XCUIApplication.bokki()
        app.launchArguments = ["-BokkiAccess", "trial"]
        app.launch()
        XCTAssertTrue(app.trySample(), "the plus and its Sample")
        XCTAssertTrue(app.buttons["bokki.filter.share"].waitForExistence(timeout: 90), "the editor is open")
        XCTAssertTrue(app.waitForBatch(of: 3, timeout: 10), "the three samples are a batch")
    }
}
