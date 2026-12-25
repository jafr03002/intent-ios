import SwiftUI
import IntentDesign
import os

let appLog = Logger(subsystem: "com.jakobfreij.Intent", category: "app")

@main
struct IntentApp: App {
    private let launchScreen: DebugScreen
    @State private var services: AppServices

    init() {
        // First, so a crash anywhere below is reported.
        ErrorReporting.start(isMock: ProcessInfo.processInfo.arguments.contains("-IntentMock"))
        let screen = DebugScreen.fromLaunchArguments()
        launchScreen = screen
        // Compile the dashboard wash's shader off the main thread while the rest of
        // launch runs, instead of on the first dashboard frame.
        WashRenderer.prewarm()
        IntentDesign.registerFonts()
        let services = AppServices()
        _services = State(initialValue: services)
        Subscriptions.configure(isMock: services.isMock)
        Analytics.start(isMock: services.isMock)
        // FEAT-4: before launch ends, so a tap that cold-launched the app is delivered.
        Reminders.shared.install()
        appLog.info("Intent launched, screen=\(screen.rawValue, privacy: .public)")
    }

    var body: some Scene {
        WindowGroup {
            RootView(screen: launchScreen)
                .environment(services)
                .preferredColorScheme(.dark)
        }
    }
}
