import AppKit
import BaoEFIPresentation
import BaoEFIViews
import SwiftUI

@main
struct BaoEFIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Scene {
        Window("BaoEFI", id: "main") {
            // Closing this window quits the app, which waits until the last window is closed.
            MainView(model: .live).onDisappear { dismissWindow(id: "log") }
        }
        .defaultSize(width: 1160, height: 760)
        .windowResizability(.contentMinSize)

        // macOS lists it in the Window menu by itself.
        Window("Log", id: "log") {
            LogWindow(model: .live)
        }
        .defaultSize(width: 760, height: 500)
        .windowResizability(.contentMinSize)
        .keyboardShortcut("l", modifiers: [.command, .option])
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// The write would go on, but then nobody would see how it ends.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        AppModel.live.askToClose() ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
