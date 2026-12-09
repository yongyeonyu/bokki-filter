import SwiftUI

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Launch handlers must be in place before launch ends.
        let registered = BackgroundExport.registerLaunchHandler()
        #if DEBUG
        if !registered { print("BGTaskScheduler registration failed") }
        #endif
        _ = registered
        return true
    }
}

@main
struct BOKKIFilterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // Anonymous usage events (PHG1208A01); off without a key, under XCTest and in debug runs with a -Bokki argument.
        FilterAnalytics.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
