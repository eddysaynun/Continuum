import SwiftUI

@main
struct ContinuumApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            ContinuumSettings(model: .shared)
                .onAppear { appDelegate.setSettingsVisible(true) }
                .onDisappear { appDelegate.setSettingsVisible(false) }
        }
        .commands {
            CommandGroup(replacing: .appTermination) {
                Button("退出 Continuum") { AppModel.shared.requestUserQuit() }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
    }
}
