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
            CommandGroup(after: .appInfo) {
                CheckForUpdatesButton(updates: AppModel.shared.updates)
            }
            CommandGroup(after: .toolbar) {
                Button("概览") { appDelegate.openPage(.overview) }.keyboardShortcut("1")
                Button("趋势") { appDelegate.openPage(.trends) }.keyboardShortcut("2")
                Button("记录") { appDelegate.openPage(.events) }.keyboardShortcut("3")
                Divider()
                Button("运行诊断…") { appDelegate.openDiagnostics() }
            }
            CommandGroup(replacing: .appTermination) {
                Button("退出 Continuum") { AppModel.shared.requestUserQuit() }
                    .keyboardShortcut("q", modifiers: .command)
            }
        }
    }
}
