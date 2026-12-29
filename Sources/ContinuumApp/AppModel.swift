import Combine
import ContinuumCore
import Foundation

enum ConnectionIssue: String {
    case timeout = "请求超时"
    case interrupted = "连接中断"
    case noResponse = "未收到有效回复"
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel { XPCChannel() }

    @Published private(set) var snapshot = RuntimeSnapshot()
    @Published private(set) var errorMessage: String?
    @Published private(set) var launchAtLogin: Bool
    @Published private(set) var menuDisplay: MenuBarDisplay
    @Published private(set) var commandPending = false
    @Published private(set) var connectionIssue: ConnectionIssue?
    var connectionFailed: Bool { connectionIssue != nil }

    lazy var updates = UpdateController(canConfirmSleep: { [weak self] in
        self?.hasConfirmedSleep == true
    }) { [weak self] in
        self?.snapshot.mayPreventSleep ?? true
    }

    enum Surface { case details, settings, popover, quickMenu }
    enum PollRate: TimeInterval { case live = 3, idle = 6 }

    private let monitor: Bool
    private var visibleSurfaces: Set<Surface> = []
    private(set) var pollRate: PollRate = .live
    private var polling: AnyCancellable?
    private let defaults: UserDefaults
    private let loginItems: LoginItemManager
    let notices: EventNotifications
    private(set) var history = HardwareHistory()
    private let makeChannel: () -> HelperChannel
    private var connection: HelperChannel?
    private var sequence: UInt64 = 0
    private var requestedAt: ContinuousClock.Instant?
    private var quitCompletion: ((Bool) -> Void)?
    var stoppingToQuit: Bool { quitCompletion != nil }

    init(monitor: Bool = true, defaults: UserDefaults = .standard, loginItems: LoginItemManager = .current,
         makeChannel: @escaping () -> HelperChannel) {
        self.monitor = monitor
        self.loginItems = loginItems
        launchAtLogin = loginItems.isEnabled
        self.defaults = defaults
        self.notices = EventNotifications(defaults: defaults)
        menuDisplay = defaults.string(forKey: "menuBarDisplay").flatMap(MenuBarDisplay.init) ?? .icon
        self.makeChannel = makeChannel
        guard monitor else { return }
        schedule(.live)
        refresh()
    }

    private func schedule(_ rate: PollRate) {
        guard pollRate != rate || polling == nil else { return }
        pollRate = rate
        guard monitor else { return }
        polling = Timer.publish(every: rate.rawValue, tolerance: 0.4, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in self?.refresh() }
    }

    // Switch to a longer interval only after receiving a reading. Resetting a
    // timer on window close could leave a gap in the one-hour trend.
    private func scheduleAfterReply() {
        let idle = visibleSurfaces.isEmpty && menuDisplay != .temperature &&
            snapshot.helperConnected && !snapshot.keepAwakeEnabled && !snapshot.needsAttention &&
            !updates.waitingForSleep
        schedule(idle ? .idle : .live)
    }

    private func resumeLiveReadings() {
        guard pollRate == .idle else { return }
        schedule(.live)
        refresh()
    }

    func setVisible(_ surface: Surface, _ visible: Bool) {
        if visible {
            visibleSurfaces.insert(surface)
            resumeLiveReadings()
        } else {
            visibleSurfaces.remove(surface)
        }
    }

    var canConfigure: Bool { snapshot.helperConnected && !commandPending }

    // The installer always restores system sleep. Do not authorize it based on a
    // stale observation, an unverified command, or a failed critical state write.
    var hasConfirmedSleep: Bool {
        guard canConfigure, !snapshot.mayPreventSleep, snapshot.stateSaveFailed != true else { return false }
        guard snapshot.sleepCheckFailed != nil else { return true } // Legacy helper.
        guard let observation = snapshot.sleepObservation, !observation.disabled else { return false }
        return (0...5).contains(Date.now.timeIntervalSince(observation.checkedAt))
    }

    var startBlocker: String? {
        guard snapshot.helperConnected, !snapshot.keepAwakeEnabled else { return nil }
        if snapshot.sessionPolicy?.requiresAC == true && snapshot.onACPower != true {
            return localized("请接入电源")
        }
        guard snapshot.batteryPercent != nil, snapshot.hottestTemperature != nil else {
            return localized("等待读取电量和温度")
        }
        if snapshot.batteryTooLow { return SafetyReason.lowBattery.title(reserve: snapshot.batteryReserve) }
        if snapshot.tooHot { return localized("已达到温度阈值") }
        return nil
    }

    var canToggleSession: Bool {
        canConfigure && snapshot.safetyReason == nil && snapshot.sleepRecoveryPending != true && startBlocker == nil
    }

    func refresh(at now: ContinuousClock.Instant = .now) {
        if let requestedAt {
            // A hung helper must not leave old sensor values on screen indefinitely.
            schedule(.live)
            guard now - requestedAt >= .seconds(8) else { return }
            disconnect(.timeout)
        }
        if canConfigure, updates.waitingForSleep, !snapshot.mayPreventSleep,
           snapshot.stateSaveFailed != true, !hasConfirmedSleep {
            send(.inspectStatus, at: now)
        } else {
            send(.snapshot, at: now)
        }
    }

    func refreshAfterWake() {
        history.interrupt()
        // Discard a pre-sleep poll without dropping a command or replaying it.
        if !commandPending { requestedAt = nil }
        refresh()
    }

    func reconnect() {
        guard !commandPending, !snapshot.helperConnected else { return }
        // Explicit retry replaces a stalled poll without waiting for its timeout.
        if connection != nil { disconnect(connectionIssue ?? .noResponse) }
        refresh()
    }

    func inspectStatus() {
        if snapshot.helperConnected { send(.inspectStatus) } else { reconnect() }
    }

    func setKeepAwake(_ enabled: Bool) { send(.setKeepAwake(enabled)) }

    func stopForQuit(_ completion: @escaping (Bool) -> Void) {
        guard canConfigure, snapshot.keepAwakeEnabled, !stoppingToQuit else { completion(false); return }
        quitCompletion = completion
        send(.setKeepAwake(false))
    }

    var canStartTimed: Bool {
        canToggleSession && !snapshot.keepAwakeEnabled && snapshot.temporarySession != nil
    }

    func startTimed(_ duration: SessionDuration) {
        guard canStartTimed, duration != .unlimited else { return }
        send(.startTimed(duration))
    }

    func acknowledgeSafety() { send(.acknowledgeSafety) }
    func setThermalLimit(_ value: Double) { send(.setThermalLimit(value)) }
    func setBatteryReserve(_ percent: Int) {
        guard snapshot.batteryReserve != nil else { return }
        send(.setBatteryReserve(percent))
    }
    func setRestoreAfterReboot(_ enabled: Bool) { send(.setRestoreAfterReboot(enabled)) }
    func setDuration(_ duration: SessionDuration) {
        guard var policy = snapshot.sessionPolicy, !snapshot.keepAwakeEnabled else { return }
        guard snapshot.temporarySession != nil || SessionDuration.presets.contains(duration) else { return }
        policy.duration = duration
        send(.setSessionPolicy(policy))
    }

    func setRequiresAC(_ enabled: Bool) {
        guard var policy = snapshot.sessionPolicy, !snapshot.keepAwakeEnabled else { return }
        policy.requiresAC = enabled
        send(.setSessionPolicy(policy))
    }

    func extendSession() {
        guard snapshot.canExtendSession == true else { return }
        send(.extendSession)
    }

    func setMenuDisplay(_ display: MenuBarDisplay) {
        defaults.set(display.rawValue, forKey: "menuBarDisplay")
        menuDisplay = display
        if display == .temperature { resumeLiveReadings() }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItems.setEnabled(enabled)
            launchAtLogin = enabled
            errorMessage = nil
        } catch {
            launchAtLogin = loginItems.isEnabled
            errorMessage = error.localizedDescription
        }
    }

    func clearTrends() {
        guard !history.isEmpty else { return }
        objectWillChange.send()
        history.clear()
    }

    func clearEvents() { send(.clearEvents) }

    func clearError() { errorMessage = nil }

    private func send(_ request: HelperRequest, at now: ContinuousClock.Instant = .now) {
        guard request == .snapshot || canConfigure else { return }
        if connection == nil {
            let channel = makeChannel()
            channel.disconnected = { [weak self, weak channel] in
                guard let self, let channel, self.connection === channel else { return }
                self.disconnect(.interrupted)
            }
            connection = channel
        }
        // A command can supersede an outstanding poll. Never replay a command after a timeout.
        sequence &+= 1
        let id = sequence
        requestedAt = now
        if request != .snapshot {
            schedule(.live)
            commandPending = true
        }
        let revision = request == .snapshot || request == .inspectStatus ? nil : snapshot.controlRevision
        connection?.send(request, revision: revision) { [weak self] response in
            guard let self, self.sequence == id, self.requestedAt != nil else { return }
            guard let response, response.snapshot.helperConnected else {
                self.disconnect(.noResponse)
                return
            }
            self.requestedAt = nil
            if self.commandPending { self.commandPending = false }
            if self.connectionFailed { self.connectionIssue = nil }
            if self.snapshot != response.snapshot {
                self.history.append(response.snapshot)
                self.snapshot = response.snapshot
                self.notices.observe(response.snapshot)
            }
            if request == .inspectStatus && response.snapshot.sleepCheckFailed == true {
                // The persistent status banner already explains how to retry.
                self.errorMessage = nil
            } else if request != .snapshot || response.error != nil {
                self.errorMessage = response.error.map { localized($0) }
            }
            let finishQuit = self.quitCompletion
            self.quitCompletion = nil
            let updating = self.updates.waitingForSleep
            self.updates.resumeIfSafe()
            self.scheduleAfterReply()
            // Once handed to Sparkle, it owns app termination and relaunch.
            if let finishQuit, !updating || self.updates.waitingForSleep {
                finishQuit(response.error == nil && self.hasConfirmedSleep && self.snapshot.safetyReason == nil)
            }
        }
    }

    private func disconnect(_ issue: ConnectionIssue) {
        schedule(.live)
        let finishQuit = quitCompletion
        quitCompletion = nil
        defer { finishQuit?(false) }
        sequence &+= 1
        requestedAt = nil
        connection?.invalidate()
        connection = nil
        if commandPending {
            commandPending = false
            errorMessage = localized("未收到操作结果，请在重新连接后检查状态。")
        }
        if connectionIssue != issue { connectionIssue = issue }
        guard snapshot.helperConnected else { return }
        // Retain the last known active state for the update interlock, never stale measurements.
        history.interrupt()
        var offline = RuntimeSnapshot(keepAwakeEnabled: snapshot.keepAwakeEnabled,
                                      thermalLimit: snapshot.thermalLimit,
                                      restoreAfterReboot: snapshot.restoreAfterReboot)
        offline.sleepRecoveryPending = snapshot.sleepRecoveryPending
        offline.batteryReserve = snapshot.batteryReserve
        snapshot = offline
    }
}
