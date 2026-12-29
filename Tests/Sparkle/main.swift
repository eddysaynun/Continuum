import AppKit
import CryptoKit
import Sparkle

// Built as a separate disposable app. Stop before Sparkle invokes any installer.
@MainActor
final class TestDriver: NSObject, SPUUserDriver {
    var active = CommandLine.arguments.contains("--active")

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) { exit(2) }
    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {}
    func showUpdateFound(with appcastItem: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        precondition(!CommandLine.arguments.contains("--auto"), "Automatic download requested confirmation")
        print("found", appcastItem.versionString, appcastItem.installationType)
        // Manual checks should wait here without downloading anything.
        reply(.dismiss)
        exit(0)
    }
    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) { exit(3) }
    func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
        print("no update")
        exit(0)
    }
    func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
        let e = error as NSError
        print("error", e.domain, e.code, e.localizedDescription)
        exit(1)
    }
    func showDownloadInitiated(cancellation: @escaping () -> Void) {}
    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}
    func showDownloadDidStartExtractingUpdate() { exit(8) }
    func downloadFinished() {
        // Simulate the relaunch callback with a counter instead of an installer.
        active = true
        var calls = 0
        precondition(controller.postponeIfNeeded { calls += 1 })
        controller.resumeIfSafe()
        precondition(calls == 0 && controller.waitingForSleep)
        active = false
        controller.resumeIfSafe()
        controller.resumeIfSafe()
        precondition(calls == 1 && !controller.waitingForSleep)
        print("download complete, simulated relaunch deferred and resumed once")
        exit(0)
    }
    func showExtractionReceivedProgress(_ progress: Double) { exit(4) }
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) { exit(5) }
    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) { exit(6) }
    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) { exit(7) }
    func dismissUpdateInstallation() {}
}

// Catch both silent and interactive downloads before Sparkle starts extraction.
extension UpdateController {
    @objc func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        driver.downloadFinished()
    }
}

if CommandLine.arguments.contains("--key") {
    let key = Curve25519.Signing.PrivateKey()
    try key.rawRepresentation.base64EncodedData().write(to: URL(fileURLWithPath: CommandLine.arguments.last!))
    print(key.publicKey.rawRepresentation.base64EncodedString())
    exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let driver = TestDriver()
let controller = UpdateController(userDriver: driver) { driver.active }
try controller.start()
precondition(controller.responds(to: #selector(SPUUpdaterDelegate.updater(_:shouldPostponeRelaunchForUpdate:untilInvokingBlock:))))
if CommandLine.arguments.contains("--idle") {
    if CommandLine.arguments.contains("--disable") {
        precondition(controller.automaticUpdates)
        controller.setAutomaticUpdates(false)
    }
    precondition(!controller.automaticUpdates)
    RunLoop.main.run(until: Date().addingTimeInterval(2))
    print("automatic checks off")
    exit(0)
} else if CommandLine.arguments.contains("--auto") {
    controller.setAutomaticUpdates(true)
    precondition(controller.automaticUpdates)
} else {
    controller.check()
}
RunLoop.main.run()
