import ContinuumCore
import Foundation

struct PersistedState: Codable {
    var wasActive = false
    var thermalLimit = 85.0
    var restoreAfterReboot = false
    var bootID = ""
    var originalSleepDisabled = false
    var latchedReason: SafetyReason?
    // Optional so previously installed helpers' JSON still decodes.
    var sleepRecoveryPending: Bool?
    var batteryReserve: Int?
    var pendingStart: Bool?
    var pendingEnd: SessionEndReason?
    var pendingElapsed: Int?
    var startedAtUptime: TimeInterval?
    var sessionPolicy: SessionPolicy?
    var temporaryDuration: SessionDuration?
    var timer: SessionTimer?
    var events: [ProtectionEvent]?

    var policy: SessionPolicy {
        var policy = sessionPolicy ?? SessionPolicy()
        if wasActive, let temporaryDuration { policy.duration = temporaryDuration }
        return policy
    }

    var isTimed: Bool { policy.duration != .unlimited || timer != nil || temporaryDuration != nil }

    mutating func endSession() {
        wasActive = false
        timer = nil
        temporaryDuration = nil
        pendingStart = nil
        pendingEnd = nil
        pendingElapsed = nil
        startedAtUptime = nil
    }
}

struct HardwareSample {
    var sensors: SensorSample
    var onACPower: Bool?
    var fanRPM: Int?
}

protocol ProtectionIO: AnyObject {
    var bootID: String { get }
    var elapsed: TimeInterval { get }
    var wallTime: Date { get }
    func sample() -> HardwareSample
    func isSleepDisabled() throws -> Bool
    /// Returns only after verifying the new setting.
    func setSleepDisabled(_ disabled: Bool) throws
    func load() throws -> PersistedState?
    func save(_ state: PersistedState) throws
}

/// All access is serialized by HelperRuntime. Only the helper owns protection state.
final class ProtectionEngine {
    private let io: ProtectionIO
    private var revision = UUID()
    private var state: PersistedState {
        didSet { revision = UUID() }
    }
    private var safety: SafetyController
    private var reading: HardwareSample
    private var sampledAt: Date
    private var sampledAtUptime: TimeInterval
    private var lastVerified: TimeInterval = 0
    private var sleepObservation: SleepObservation?
    private var failedSleepCheckAt: TimeInterval?
    private var saveFailed = false

    /// A GUI reading an idle Mac can sample on demand. A running session,
    /// restoration or outstanding critical write must never depend on a GUI.
    var needsMonitoring: Bool {
        safety.keepAwakeRequested || state.sleepRecoveryPending == true || saveFailed
    }

    init(io: ProtectionIO) {
        self.io = io
        do {
            state = try io.load() ?? PersistedState()
        } catch {
            // A damaged state file must never silently re-enable a previous session.
            state = PersistedState(latchedReason: .stateVerificationFailed, sleepRecoveryPending: true)
        }
        if state.sleepRecoveryPending == true {
            state.endSession()
            state.latchedReason = state.latchedReason ?? .stateVerificationFailed
        }
        safety = SafetyController(thermalLimit: state.thermalLimit, batteryReserve: state.batteryReserve,
                                  latchedReason: state.latchedReason)
        state.thermalLimit = safety.thermalLimit
        state.batteryReserve = safety.batteryReserve
        state.events = Array((state.events ?? []).prefix(ProtectionEvent.limit))
        reading = io.sample()
        sampledAt = io.wallTime
        sampledAtUptime = io.elapsed
        reconcileAfterStart()
    }

    private var elapsedSeconds: Int? {
        // Only compare continuous clock readings gathered in the same boot.
        guard state.wasActive, state.pendingStart != true, state.bootID == io.bootID,
              let start = state.startedAtUptime ?? state.timer?.started, start >= 0 else { return nil }
        let elapsed = io.elapsed - start
        guard elapsed >= 0, elapsed < Double(Int.max) else { return nil }
        return Int(elapsed)
    }

    var snapshot: RuntimeSnapshot {
        var result = RuntimeSnapshot(
            keepAwakeEnabled: safety.keepAwakeRequested,
            batteryPercent: reading.sensors.batteryPercent,
            onACPower: reading.onACPower,
            hottestTemperature: reading.sensors.hottestTemperature,
            fanRPM: reading.fanRPM,
            thermalLimit: safety.thermalLimit,
            safetyReason: safety.latchedReason?.rawValue,
            helperConnected: true,
            restoreAfterReboot: state.restoreAfterReboot
        )
        result.controlRevision = revision
        result.sampledAt = sampledAt
        result.batteryReserve = safety.batteryReserve
        result.sleepRecoveryPending = state.sleepRecoveryPending == true
        result.sleepObservation = sleepObservation
        result.sleepCheckFailed = failedSleepCheckAt != nil
        result.stateSaveFailed = saveFailed
        result.sessionPolicy = state.policy
        result.temporarySession = safety.keepAwakeRequested && state.temporaryDuration != nil
        result.elapsedSeconds = elapsedSeconds
        result.events = state.events
        if let timer = state.timer, safety.keepAwakeRequested {
            let now = io.elapsed
            result.remainingSeconds = timer.remaining(at: now)
            result.canExtendSession = timer.extended(at: now) != nil
        }
        return result
    }

    func perform(_ request: HelperRequest, expecting expected: UUID? = nil) -> HelperResponse {
        do {
            if let expected, expected != revision {
                throw RuntimeError("任务或设置已变化，请核对后重试。")
            }
            try handle(request)
            return HelperResponse(snapshot: snapshot)
        } catch {
            return HelperResponse(snapshot: snapshot, error: error.localizedDescription)
        }
    }

    private func handle(_ request: HelperRequest) throws {
        switch request {
        case .snapshot:
            // Share one sample even when several windows or clients poll together.
            // The shorter idle TTL accounts for the GUI's 3s timer tolerance.
            let age = io.elapsed - sampledAtUptime
            if !needsMonitoring && (age >= 2.5 || age < 0) {
                resample()
            } else if needsMonitoring && age >= 6 {
                // Immediately re-evaluate protection after wake or a delayed timer.
                tick()
            }
            if !needsMonitoring, sleepObservation?.disabled == true || failedSleepCheckAt != nil,
               io.elapsed - (failedSleepCheckAt ?? lastVerified) >= SafetyController.staleInterval {
                _ = try? readSleepSetting()
            }
        case .inspectStatus:
            // Explicit diagnostic requests never change sleep settings or clear a latch.
            resample()
            _ = try readSleepSetting()
        case .setKeepAwake(true):
            guard !safety.keepAwakeRequested else { return }
            try start()
        case .startTimed(let duration):
            guard duration != .unlimited, !safety.keepAwakeRequested else {
                throw RuntimeError("临时运行需要先停止当前任务并指定有效时长。")
            }
            try start(temporary: duration)
        case .setKeepAwake(false):
            if state.sleepRecoveryPending == true {
                retryRecovery()
            } else if safety.keepAwakeRequested {
                try disable(.manual)
            }
        case .acknowledgeSafety:
            guard state.sleepRecoveryPending != true else {
                throw RuntimeError("尚未确认系统已恢复休眠。")
            }
            guard safety.latchedReason != nil else { return }
            guard (try? readSleepSetting()) == false else {
                forceRecovery(.stateVerificationFailed)
                throw RuntimeError("休眠状态已变化，请检查恢复结果后再确认。")
            }
            try saveChange { $0.latchedReason = nil }
            safety.acknowledgeSafety()
        case .setBatteryReserve(let percent):
            guard SafetyController.batteryReserves.contains(percent) else {
                throw RuntimeError("电量阈值应为 20% 至 80% 之间的 5% 倍数。")
            }
            try saveChange { $0.batteryReserve = percent }
            safety.setBatteryReserve(percent)
            tick()
        case .setThermalLimit(let value):
            guard (SafetyController.minimumThermalLimit...SafetyController.maximumThermalLimit).contains(value) else {
                throw RuntimeError("温度阈值必须在 75–90°C 之间。")
            }
            try saveChange { $0.thermalLimit = value }
            safety.setThermalLimit(value)
            tick()
        case .setRestoreAfterReboot(let enabled):
            try saveChange { $0.restoreAfterReboot = enabled }
        case .setSessionPolicy(let policy):
            guard !safety.keepAwakeRequested, state.sleepRecoveryPending != true else {
                throw RuntimeError("请在合盖模式结束后修改运行条件。")
            }
            try saveChange { $0.sessionPolicy = policy }
        case .extendSession:
            // A client may have been displaying the previous tick when it sent this.
            tick()
            guard safety.keepAwakeRequested, let extended = state.timer?.extended(at: io.elapsed) else {
                throw RuntimeError("计时已结束，或延长后将超过 8 小时。")
            }
            try saveChange { $0.timer = extended }
        case .clearEvents:
            guard safety.latchedReason == nil, state.sleepRecoveryPending != true else {
                throw RuntimeError("请先确认当前保护事件。")
            }
            try saveChange { $0.events = [] }
        case .setFanMode(let mode, let rpm):
            guard mode == .automatic, rpm == nil else { throw RuntimeError("风扇仅支持系统自动控制。") }
        }
    }

    private func start(temporary: SessionDuration? = nil) throws {
        guard safety.latchedReason == nil, state.sleepRecoveryPending != true else {
            throw RuntimeError("请先处理保护事件。")
        }
        resample()
        if state.policy.requiresAC && reading.onACPower != true {
            throw RuntimeError("请先接入电源，或关闭“仅接电时运行”。")
        }
        guard reading.sensors.batteryPercent != nil, reading.sensors.hottestTemperature != nil else {
            throw RuntimeError("电量或温度暂时不可用。")
        }
        try enable(original: readSleepSetting(), temporary: temporary)
    }

    private func resample() {
        reading = io.sample()
        sampledAt = io.wallTime
        sampledAtUptime = io.elapsed
    }

    private func readSleepSetting() throws -> Bool {
        try verifySleep { try io.isSleepDisabled() }
    }

    private func applySleepSetting(disabled: Bool) throws {
        _ = try verifySleep {
            try io.setSleepDisabled(disabled)
            return disabled
        }
    }

    private func verifySleep(_ check: () throws -> Bool) throws -> Bool {
        do {
            let disabled = try check()
            sleepObservation = SleepObservation(disabled: disabled, checkedAt: io.wallTime)
            failedSleepCheckAt = nil
            lastVerified = io.elapsed
            return disabled
        } catch {
            sleepObservation = nil
            failedSleepCheckAt = io.elapsed
            throw error
        }
    }

    func tick() {
        if state.sleepRecoveryPending == true {
            retryRecovery()
        } else if saveFailed {
            persistCurrent()
        }
        resample()
        guard safety.keepAwakeRequested else { return }
        let now = io.elapsed
        if safety.ingest(reading.sensors, at: now) == .forceSleepEnabled {
            forceRecovery(safety.latchedReason ?? .sensorUnavailable)
        } else if let reason = endCondition(at: now) {
            // disable() enters pending recovery itself if the system write fails.
            try? disable(reason)
        } else if sleepObservation?.disabled != true || now - lastVerified >= SafetyController.staleInterval {
            // Do not fight an external change to the system setting.
            guard (try? readSleepSetting()) == true else {
                forceRecovery(.stateVerificationFailed)
                return
            }
        }
    }

    private func endCondition(at now: TimeInterval) -> SessionEndReason? {
        if state.policy.requiresAC, reading.onACPower != true {
            return reading.onACPower == nil ? .powerUnavailable : .unplugged
        }
        if state.isTimed {
            guard let timer = state.timer, timer.matches(state.policy.duration), timer.remaining(at: now) > 0 else {
                return .timeLimit
            }
        }
        return nil
    }

    private func enable(original: Bool, resuming: Bool = false, temporary: SessionDuration? = nil) throws {
        let now = io.elapsed
        guard safety.requestEnable(at: now) == .enableKeepAwake else { return }
        if safety.ingest(reading.sensors, at: now) == .forceSleepEnabled {
            forceRecovery(safety.latchedReason ?? .sensorUnavailable)
            return
        }
        // Check restored sessions after ingest so a concurrent thermal/battery trip
        // still latches, but before any write that could re-enable an expired timer.
        if state.wasActive, let reason = endCondition(at: now) {
            try disable(reason)
            return
        }
        // On a same-boot restart the helper already verified the live setting.
        // Rewriting it here could undo a concurrent change by another application.
        if resuming { return }
        do {
            // A new session is eligible for restoration only after the OS write was verified.
            try saveChange {
                $0.wasActive = true
                $0.pendingStart = true
                $0.bootID = io.bootID
                $0.originalSleepDisabled = original
                $0.startedAtUptime = now
                $0.temporaryDuration = temporary
                $0.timer = SessionTimer(duration: $0.policy.duration, now: now)
            }
            if sleepObservation?.disabled != true { try applySleepSetting(disabled: true) }
            state.pendingStart = nil
            record(.started(state.policy))
            persistCurrent()
        } catch {
            forceRecovery(.stateVerificationFailed)
            throw RuntimeError("开启失败，已触发休眠保护。")
        }
    }

    private func disable(_ reason: SessionEndReason) throws {
        // A crash on either side of the system write must finish the stop, even if
        // the next boot would normally restore an unlimited session.
        let elapsed = elapsedSeconds
        state.endSession()
        state.pendingEnd = reason
        state.pendingElapsed = elapsed
        persistCurrent()
        try finishStop(reason)
    }

    private func finishStop(_ reason: SessionEndReason) throws {
        do {
            if reason == .manual, state.originalSleepDisabled, state.bootID == io.bootID {
                // Don't write a new sleep prohibition if another app already removed it.
                _ = try readSleepSetting()
            } else {
                try applySleepSetting(disabled: false)
            }
        } catch {
            forceRecovery(.stateVerificationFailed)
            throw RuntimeError("未能恢复原来的休眠设置。")
        }
        _ = safety.requestDisable()
        let elapsed = state.pendingElapsed
        state.endSession()
        record(.ended(reason), elapsed: elapsed)
        persistCurrent()
    }

    private func record(_ kind: ProtectionEvent.Kind, elapsed: Int? = nil) {
        let event = ProtectionEvent(date: io.wallTime, kind: kind,
                                    sample: reading.sensors, thermalLimit: state.thermalLimit,
                                    batteryReserve: state.batteryReserve, elapsedSeconds: elapsed)
        state.events = [event] + (state.events ?? []).prefix(ProtectionEvent.limit - 1)
    }

    private func forceRecovery(_ reason: SafetyReason) {
        let elapsed = state.pendingElapsed ?? elapsedSeconds
        safety = SafetyController(thermalLimit: state.thermalLimit, batteryReserve: state.batteryReserve,
                                  latchedReason: reason)
        state.endSession()
        state.latchedReason = reason
        state.sleepRecoveryPending = true
        record(.protection(reason), elapsed: elapsed)
        // A restart between the write and verification must resume recovery, not Keep Awake.
        persistCurrent()
        retryRecovery()
    }

    private func retryRecovery() {
        do {
            try applySleepSetting(disabled: false)
        } catch {
            // Leave the latch and pending flag set. Retry even if no GUI is running.
            if saveFailed { persistCurrent() }
            return
        }
        state.sleepRecoveryPending = false
        if case .protection = state.events?.first?.kind {
            state.events?[0].recoveredAt = io.wallTime
        }
        persistCurrent()
    }

    private func reconcileAfterStart() {
        if state.sleepRecoveryPending == true {
            if state.events?.first == nil {
                record(.protection(state.latchedReason ?? .stateVerificationFailed))
            }
            retryRecovery()
            return
        }
        if let reason = state.pendingEnd {
            try? finishStop(reason)
            return
        }
        if state.pendingStart == true {
            // The last start may have been interrupted on either side of the write.
            // Never resume an unconfirmed session, even with reboot restoration enabled.
            do {
                if try readSleepSetting(), !(state.originalSleepDisabled && state.bootID == io.bootID) {
                    try applySleepSetting(disabled: false)
                }
                state.endSession()
                record(.ended(.restart))
                persistCurrent()
            } catch {
                forceRecovery(.stateVerificationFailed)
            }
            return
        }
        guard state.wasActive else {
            // Older helpers could persist the latch even if the restoration failed.
            if let reason = state.latchedReason, (try? readSleepSetting()) != false {
                forceRecovery(reason)
            }
            return
        }
        do {
            let disabled = try readSleepSetting()
            let resume = BootPolicy.shouldRestoreKeepAwake(
                wasActive: state.wasActive, savedBootID: state.bootID, currentBootID: io.bootID,
                restoreAfterReboot: state.restoreAfterReboot, currentSleepDisabled: disabled
            )
            let sameBoot = state.bootID == io.bootID
            let timedReboot = !sameBoot && state.isTimed
            guard resume, state.latchedReason == nil, !timedReboot else {
                if disabled { try applySleepSetting(disabled: false) }
                state.endSession()
                record(.ended(.restart))
                persistCurrent()
                return
            }
            guard reading.sensors.batteryPercent != nil, reading.sensors.hottestTemperature != nil else {
                forceRecovery(.sensorUnavailable)
                return
            }
            try enable(original: sameBoot ? state.originalSleepDisabled : false, resuming: sameBoot)
        } catch {
            if state.wasActive { forceRecovery(safety.latchedReason ?? .stateVerificationFailed) }
        }
    }

    /// User preferences are not applied until their write succeeds.
    private func saveChange(_ change: (inout PersistedState) -> Void) throws {
        var updated = state
        change(&updated)
        do {
            try io.save(updated)
            state = updated
            saveFailed = false
        } catch {
            throw RuntimeError("设置保存失败，请检查磁盘空间后重试。")
        }
    }

    /// Critical transitions take effect regardless of disk availability.
    private func persistCurrent() {
        do {
            try io.save(state)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}

private struct RuntimeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
