import SwiftUI

@main
struct ContinuumApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { ContinuumSettings(model: .shared) }
    }
}
