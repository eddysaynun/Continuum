import Combine
import Foundation
import Sparkle

@MainActor
final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var automaticChecks = false

    private let keepAwakeEnabled: () -> Bool
    @Published private var pendingInstall: (() -> Void)?
    var waitingForSleep: Bool { pendingInstall != nil }

    private let driver: SPUUserDriver
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)

    init(userDriver: SPUUserDriver? = nil, keepAwakeEnabled: @escaping () -> Bool) {
        self.keepAwakeEnabled = keepAwakeEnabled
        driver = userDriver ?? SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        super.init()
    }

    func start() throws {
        try updater.start()
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates).assign(to: &$automaticChecks)
    }

    func check() {
        updater.checkForUpdates()
    }

    func setAutomaticChecks(_ enabled: Bool) {
        updater.automaticallyChecksForUpdates = enabled
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        // A bundle-only update would leave the privileged helper and client requirement behind.
        guard item.installationType == "package" else {
            throw NSError(domain: "Continuum.Update", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "此更新缺少完整安装包，无法同步升级保护服务。"
            ])
        }
        guard !keepAwakeEnabled() else {
            throw NSError(domain: "Continuum.Update", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "请关闭盒盖模式后再更新。"
            ])
        }
    }

    // Keep Awake can be turned on after the download has started.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        postponeIfNeeded(installHandler)
    }

    func postponeIfNeeded(_ installHandler: @escaping () -> Void) -> Bool {
        guard keepAwakeEnabled() else { return false }
        pendingInstall = installHandler
        return true
    }

    func resumeIfSafe() {
        guard let install = pendingInstall, !keepAwakeEnabled() else { return }
        pendingInstall = nil
        install()
    }
}
