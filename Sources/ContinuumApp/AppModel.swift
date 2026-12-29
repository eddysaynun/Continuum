import Combine
import ContinuumCore
import Foundation

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel { XPCChannel() }

    @Published private(set) var snapshot = RuntimeSnapshot()
    @Published private(set) var errorMessage: String?
    @Published private(set) var launchAtLogin = LoginItemManager.current.isEnabled
    @Published private(set) var commandPending = false
    @Published private(set) var connectionFailed = false

    lazy var updates = UpdateController { [weak self] in
        self?.snapshot.mayPreventSleep ?? true
    }

    private let makeChannel: () -> HelperChannel
    private var connection: HelperChannel?
    private var sequence: UInt64 = 0
    private var requestedAt: ContinuousClock.Instant?

    init(monitor: Bool = true, makeChannel: @escaping () -> HelperChannel) {
        self.makeChannel = makeChannel
        guard monitor else { return }
        refresh()
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] timer in
            Task { @MainActor in
                guard let self else { timer.invalidate(); return }
                self.refresh()
            }
        }
        timer.tolerance = 0.4
        RunLoop.main.add(timer, forMode: .common)
    }

    var canConfigure: Bool { snapshot.helperConnected && !commandPending }

    func refresh(at now: ContinuousClock.Instant = .now) {
        if let requestedAt {
            // A hung helper must not leave old sensor values on screen indefinitely.
            guard now - requestedAt >= .seconds(8) else { return }
            disconnect()
        }
        send(.snapshot, at: now)
    }

    func setKeepAwake(_ enabled: Bool) { send(.setKeepAwake(enabled)) }
    func acknowledgeSafety() { send(.acknowledgeSafety) }
    func setThermalLimit(_ value: Double) { send(.setThermalLimit(value)) }
    func setRestoreAfterReboot(_ enabled: Bool) { send(.setRestoreAfterReboot(enabled)) }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.current.setEnabled(enabled)
            launchAtLogin = enabled
            errorMessage = nil
        } catch {
            launchAtLogin = LoginItemManager.current.isEnabled
            errorMessage = error.localizedDescription
        }
    }

    func clearError() { errorMessage = nil }

    private func send(_ request: HelperRequest, at now: ContinuousClock.Instant = .now) {
        guard request == .snapshot || canConfigure else { return }
        if connection == nil {
            let channel = makeChannel()
            channel.disconnected = { [weak self, weak channel] in
                guard let self, let channel, self.connection === channel else { return }
                self.disconnect()
            }
            connection = channel
        }
        // A command can supersede an outstanding poll. Never replay a command after a timeout.
        sequence &+= 1
        let id = sequence
        requestedAt = now
        if request != .snapshot { commandPending = true }
        connection?.send(request) { [weak self] response in
            guard let self, self.sequence == id, self.requestedAt != nil else { return }
            guard let response, response.snapshot.helperConnected else {
                self.disconnect()
                return
            }
            self.requestedAt = nil
            if self.commandPending { self.commandPending = false }
            if self.connectionFailed { self.connectionFailed = false }
            if self.snapshot != response.snapshot { self.snapshot = response.snapshot }
            if request != .snapshot || response.error != nil { self.errorMessage = response.error }
            self.updates.resumeIfSafe()
        }
    }

    private func disconnect() {
        sequence &+= 1
        requestedAt = nil
        connection?.invalidate()
        connection = nil
        if commandPending {
            commandPending = false
            errorMessage = "未收到操作结果，请在重新连接后检查状态。"
        }
        if !connectionFailed { connectionFailed = true }
        guard snapshot.helperConnected else { return }
        // Retain the last known active state for the update interlock, never stale measurements.
        var offline = RuntimeSnapshot(keepAwakeEnabled: snapshot.keepAwakeEnabled,
                                      thermalLimit: snapshot.thermalLimit,
                                      restoreAfterReboot: snapshot.restoreAfterReboot)
        offline.sleepRecoveryPending = snapshot.sleepRecoveryPending
        snapshot = offline
    }
}
