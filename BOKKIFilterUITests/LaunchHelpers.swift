import XCTest

extension XCUIApplication {
    /// The app as every test opens it: past the first launch's country and nickname screen (OnboardingUITests opens it).
    /// Set in the environment, which the tests' own launch arguments don't replace.
    static func bokki(onboarding: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        if !onboarding { app.launchEnvironment["BOKKI_SKIP_ONBOARDING"] = "1" }
        return app
    }
}
