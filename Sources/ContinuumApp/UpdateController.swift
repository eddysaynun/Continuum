import Combine
import Foundation
import Sparkle

@MainActor
final class UpdateController: NSObject, ObservableObject, SPUUpdaterDelegate {
    @Published private(set) var canCheck = false
    @Published private(set) var automaticUpdates = false

    private let keepAwakeEnabled: () -> Bool
    private let canConfirmSleep: () -> Bool
    @Published private var pendingInstall: (() -> Void)?
    var waitingForSleep: Bool { pendingInstall != nil }

    private let driver: SPUUserDriver
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main, userDriver: driver, delegate: self)

    init(userDriver: SPUUserDriver? = nil, canConfirmSleep: @escaping () -> Bool = { true },
         keepAwakeEnabled: @escaping () -> Bool) {
        self.keepAwakeEnabled = keepAwakeEnabled
        self.canConfirmSleep = canConfirmSleep
        driver = userDriver ?? SPUStandardUserDriver(hostBundle: .main, delegate: nil)
        super.init()
    }

    func start() throws {
        // The old check-only preference was not permission to download packages.
        if updater.automaticallyChecksForUpdates && !updater.automaticallyDownloadsUpdates {
            updater.automaticallyChecksForUpdates = false
        }
        try updater.start()
        updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyDownloadsUpdates).assign(to: &$automaticUpdates)
    }

    func check() {
        updater.checkForUpdates()
    }

    func setAutomaticUpdates(_ enabled: Bool) {
        // Sparkle only accepts download preferences while scheduled checks are enabled.
        if enabled { updater.automaticallyChecksForUpdates = true }
        updater.automaticallyDownloadsUpdates = enabled
        if !enabled { updater.automaticallyChecksForUpdates = false }
    }

    func updater(_ updater: SPUUpdater, shouldProceedWithUpdate item: SUAppcastItem, updateCheck: SPUUpdateCheck) throws {
        // A bundle-only update would leave the privileged helper and client requirement behind.
        guard item.installationType == "package" else {
            throw NSError(domain: "Continuum.Update", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "此更新缺少完整安装包，无法同步升级保护服务。")
            ])
        }
        guard !keepAwakeEnabled() else {
            throw NSError(domain: "Continuum.Update", code: 2, userInfo: [
                NSLocalizedDescriptionKey: String(localized: "请关闭合盖模式，确认系统允许休眠后再更新。")
            ])
        }
    }

    // Keep Awake can be turned on after the download has started.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem,
                 untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        postponeIfNeeded(installHandler)
    }

    func postponeIfNeeded(_ installHandler: @escaping () -> Void) -> Bool {
        guard !canConfirmSleep() || keepAwakeEnabled() else { return false }
        pendingInstall = installHandler
        return true
    }

    func resumeIfSafe() {
        guard let install = pendingInstall, canConfirmSleep(), !keepAwakeEnabled() else { return }
        pendingInstall = nil
        install()
    }
}
