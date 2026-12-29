import ContinuumCore
import Foundation

/// In-memory only. No test needs launchd, administrative privileges or a power setting.
final class TestHardware: ProtectionIO {
    enum Failure: Error { case simulated }
    var bootID = "first"
    var wallTime: Date { Date(timeIntervalSinceReferenceDate: elapsed) }
    private let clockLock = NSLock()
    private var seconds: TimeInterval = 0
    var elapsed: TimeInterval {
        get { clockLock.withLock { seconds } }
        set { clockLock.withLock { seconds = newValue } }
    }
    var battery: Double? = 75
    var temperature: Double? = 50
    var ac: Bool? = true
    var disabled = false
    var stored: PersistedState?
    var readFails = false
    var writeFails = false
    var saveFails = false
    var loadFails = false
    var samples = 0
    var writes: [Bool] = []
    var onVerifiedWrite: ((Bool) -> Void)?

    func sample() -> HardwareSample {
        samples += 1
        let sensors = SensorSample(batteryPercent: battery, hottestTemperature: temperature)
        return HardwareSample(sensors: sensors, onACPower: ac, fanRPM: 2350)
    }

    func isSleepDisabled() throws -> Bool {
        if readFails { throw Failure.simulated }
        return disabled
    }

    func setSleepDisabled(_ value: Bool) throws {
        writes.append(value)
        if writeFails { throw Failure.simulated }
        disabled = value
        onVerifiedWrite?(value)
    }

    func load() throws -> PersistedState? {
        if loadFails { throw Failure.simulated }
        return stored
    }

    func save(_ state: PersistedState) throws {
        if saveFails { throw Failure.simulated }
        stored = try JSONDecoder().decode(PersistedState.self, from: JSONEncoder().encode(state))
    }
}

extension IntegrationChecks {
    static func checkProtection() throws {
        let legacy = #"{"wasActive":false,"thermalLimit":79,"restoreAfterReboot":true,"bootID":"old","originalSleepDisabled":false,"latchedReason":"lowBattery"}"#
        let settings = try JSONDecoder().decode(PersistedState.self, from: Data(legacy.utf8))
        precondition(settings.thermalLimit == 79 && settings.latchedReason == .lowBattery)
        let legacyHardware = TestHardware()
        legacyHardware.stored = settings
        let legacyEngine = ProtectionEngine(io: legacyHardware)
        precondition(legacyEngine.snapshot.safetyReason == "lowBattery")
        precondition(legacyEngine.perform(.setKeepAwake(true)).error != nil)
        precondition(legacyHardware.writes.isEmpty)
        legacyHardware.disabled = true
        _ = ProtectionEngine(io: legacyHardware)
        precondition(!legacyHardware.disabled, "legacy failed sleep restoration was not retried")
        let on = try SleepControl.parseDisabled("System-wide power settings:\n SleepDisabled\t 1\n")
        let off = try SleepControl.parseDisabled(" SleepDisabled 0")
        precondition(on && !off)
        for invalid in ["", " SleepDisabled ?", "SleepDisabled 10", "SleepDisabled 1 0",
                        "SleepDisabled 0\nSleepDisabled 1", "SleepDisabled\nSleepDisabled 0"] {
            precondition((try? SleepControl.parseDisabled(invalid)) == nil)
        }

        let idle = TestHardware()
        let standby = ProtectionEngine(io: idle)
        precondition(!standby.needsMonitoring)
        idle.elapsed = 60
        idle.temperature = 68
        let fresh = standby.perform(.snapshot).snapshot
        precondition(fresh.hottestTemperature == 68 && fresh.sampledAt == idle.wallTime)
        for _ in 0..<10 { _ = standby.perform(.snapshot) }
        precondition(idle.samples == 2)
        _ = standby.perform(.setKeepAwake(true))
        precondition(standby.needsMonitoring)
        idle.elapsed += 9
        idle.temperature = 90
        precondition(standby.perform(.snapshot).snapshot.safetyReason == "overTemperature")
        precondition(!standby.needsMonitoring && !idle.disabled)
        var opens = 0
        var readerFails = false
        var fan = FanSampler {
            opens += 1
            if opens == 1 { throw TestHardware.Failure.simulated }
            return {
                if readerFails { throw TestHardware.Failure.simulated }
                return 0
            }
        }
        precondition(fan.read(at: 0) == nil && opens == 1)
        precondition(fan.read(at: 29) == nil && opens == 1)
        precondition(fan.read(at: 30) == 0 && opens == 2)
        precondition(fan.read(at: 33) == 0 && opens == 2)
        readerFails = true
        precondition(fan.read(at: 36) == nil && opens == 2)
        readerFails = false
        precondition(fan.read(at: 66) == 0 && opens == 3)

        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        for _ in 0..<20 { _ = engine.perform(.snapshot) }
        precondition(device.samples == 1, "cached snapshot should not sample again")
        precondition(engine.perform(.setKeepAwake(false)).error == nil && device.writes.isEmpty)
        device.readFails = true
        precondition(engine.perform(.setKeepAwake(true)).error != nil)
        precondition(!engine.snapshot.keepAwakeEnabled && device.writes.isEmpty)
        device.readFails = false
        device.temperature = nil
        precondition(engine.perform(.setKeepAwake(true)).error != nil && device.writes.isEmpty)
        device.temperature = 62
        precondition(engine.perform(.setKeepAwake(true)).snapshot.keepAwakeEnabled)
        _ = engine.perform(.setKeepAwake(true))
        precondition(device.writes == [true])
        _ = engine.perform(.setKeepAwake(false))
        precondition(device.writes == [true, false])
        device.disabled = true
        _ = engine.perform(.setKeepAwake(true))
        _ = engine.perform(.setKeepAwake(false))
        precondition(device.disabled, "normal end did not preserve previous state")

        device.disabled = false
        _ = engine.perform(.setKeepAwake(true))
        device.writeFails = true
        device.temperature = 85
        engine.tick()
        precondition(engine.snapshot.sleepRecoveryPending == true && engine.snapshot.mayPreventSleep)
        precondition(engine.needsMonitoring)
        precondition(device.stored?.latchedReason == .overTemperature)
        precondition(device.stored?.wasActive == false)
        precondition(engine.perform(.acknowledgeSafety).error != nil)
        precondition(engine.perform(.setKeepAwake(true)).error != nil)
        let restarted = ProtectionEngine(io: device)
        precondition(restarted.snapshot.sleepRecoveryPending == true)
        device.writeFails = false
        restarted.tick()
        precondition(restarted.snapshot.sleepRecoveryPending == false && !device.disabled)
        precondition(restarted.snapshot.safetyReason == "overTemperature")
        device.saveFails = true
        precondition(restarted.perform(.acknowledgeSafety).error != nil)
        precondition(restarted.snapshot.safetyReason != nil, "failed acknowledgement lost the latch")
        precondition(restarted.perform(.setThermalLimit(75)).error != nil)
        precondition(restarted.snapshot.thermalLimit == 85)
        device.saveFails = false
        precondition(restarted.perform(.acknowledgeSafety).snapshot.safetyReason == nil)
        device.temperature = 80
        _ = restarted.perform(.setKeepAwake(true))
        _ = restarted.perform(.setThermalLimit(78))
        precondition(!device.disabled && restarted.snapshot.safetyReason == "overTemperature")
        _ = restarted.perform(.acknowledgeSafety)
        device.temperature = 55
        device.saveFails = true
        precondition(restarted.perform(.setKeepAwake(true)).error != nil)
        precondition(!device.disabled && restarted.snapshot.stateSaveFailed == true)
        device.saveFails = false
        restarted.tick()
        precondition(restarted.snapshot.stateSaveFailed == false)
        precondition(device.stored?.latchedReason == .stateVerificationFailed)

        let failedWrite = TestHardware()
        failedWrite.writeFails = true
        let failedEngine = ProtectionEngine(io: failedWrite)
        precondition(failedEngine.perform(.setKeepAwake(true)).error != nil)
        precondition(failedEngine.snapshot.sleepRecoveryPending == true)
        failedWrite.writeFails = false
        failedEngine.tick()
        precondition(!failedEngine.snapshot.mayPreventSleep && !failedWrite.disabled)

        let changed = TestHardware()
        let running = ProtectionEngine(io: changed)
        _ = running.perform(.setKeepAwake(true))
        changed.disabled = false
        changed.elapsed = 15
        running.tick()
        precondition(running.snapshot.safetyReason == "stateVerificationFailed")
        precondition(!running.snapshot.keepAwakeEnabled && !changed.disabled)

        let invalid = TestHardware()
        invalid.loadFails = true
        invalid.disabled = true
        let repaired = ProtectionEngine(io: invalid)
        precondition(!invalid.disabled && repaired.snapshot.safetyReason == "stateVerificationFailed")

        let reboot = TestHardware()
        let original = ProtectionEngine(io: reboot)
        _ = original.perform(.setRestoreAfterReboot(true))
        _ = original.perform(.setKeepAwake(true))
        reboot.bootID = "second"
        reboot.disabled = false
        reboot.temperature = nil
        reboot.writes.removeAll()
        let afterBoot = ProtectionEngine(io: reboot)
        precondition(!reboot.writes.contains(true) && afterBoot.snapshot.safetyReason == "sensorUnavailable")

        let snapshot = engine.snapshot
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(RuntimeSnapshot.self, from: encoded)
        precondition(snapshot == decoded)
        print("Protection checks passed (simulated hardware)")
    }
}
