import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkSessions() throws {
        let boot = BootSession.identifier()
        precondition(boot == "unknown" || (UUID(uuidString: boot) != nil && boot == BootSession.identifier()))
        precondition(!BootPolicy.shouldRestoreKeepAwake(
            wasActive: true, savedBootID: "{ sec = 1234 }", currentBootID: UUID().uuidString,
            restoreAfterReboot: true, currentSleepDisabled: false
        ), "upgrading from a legacy state file was mistaken for reboot")
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        let timed = SessionPolicy(duration: .fifteenMinutes, requiresAC: true)
        let request = HelperRequest.setSessionPolicy(timed)
        let encoded = try JSONEncoder().encode(request)
        let decoded = try JSONDecoder().decode(HelperRequest.self, from: encoded)
        precondition(decoded == request)
        precondition(engine.snapshot.sessionPolicy == SessionPolicy())
        device.saveFails = true
        precondition(engine.perform(request).error != nil && engine.snapshot.sessionPolicy == SessionPolicy())
        device.saveFails = false
        _ = engine.perform(.setRestoreAfterReboot(true))
        precondition(engine.perform(request).snapshot.sessionPolicy == timed)
        device.ac = false
        precondition(engine.perform(.setKeepAwake(true)).error != nil && device.writes.isEmpty)
        device.ac = nil
        precondition(engine.perform(.setKeepAwake(true)).error != nil && device.writes.isEmpty)
        device.ac = true
        device.elapsed = 0.125
        let start = engine.perform(.setKeepAwake(true)).snapshot
        precondition(start.remainingSeconds == 900 && start.canExtendSession == true)
        precondition(start.sessionProgress == 0 && start.sessionHeading == start.timeLabel)
        precondition(engine.perform(.setSessionPolicy(SessionPolicy())).error != nil)
        device.elapsed += 899.5
        precondition(engine.snapshot.remainingSeconds == 1)
        let beforeExtension = engine.snapshot.sessionProgress!
        precondition(beforeExtension > 0.99 && beforeExtension < 1)
        device.saveFails = true
        precondition(engine.perform(.extendSession).error != nil && engine.snapshot.remainingSeconds == 1)
        device.saveFails = false
        let extended = engine.perform(.extendSession)
        precondition(extended.snapshot.remainingSeconds == 1801 && extended.error == nil)
        let afterExtension = extended.snapshot.sessionProgress!
        precondition(afterExtension < beforeExtension && afterExtension > 0.33 && afterExtension < 0.34)
        device.elapsed += 0.5
        let resumed = ProtectionEngine(io: device)
        precondition(resumed.snapshot.remainingSeconds == 1800 && resumed.snapshot.keepAwakeEnabled)
        device.elapsed += 1800
        precondition(resumed.perform(.extendSession).error != nil, "revived expired timer")
        precondition(!device.disabled && !resumed.snapshot.keepAwakeEnabled)
        precondition(resumed.snapshot.safetyReason == nil && resumed.snapshot.lastSessionEnd == .timeLimit)
        precondition(resumed.snapshot.sessionProgress == nil)
        precondition(device.stored?.timer == nil && device.stored?.sessionPolicy == timed)
        precondition(resumed.perform(.setKeepAwake(true)).snapshot.remainingSeconds == 900)

        device.ac = false
        resumed.tick()
        precondition(!device.disabled && resumed.snapshot.lastSessionEnd == .unplugged)
        device.ac = true
        resumed.tick()
        precondition(!device.disabled, "plugging back in restarted Keep Awake")
        _ = resumed.perform(.setKeepAwake(true))
        device.ac = nil
        resumed.tick()
        precondition(!device.disabled && resumed.snapshot.lastSessionEnd == .powerUnavailable)
        device.ac = true
        _ = resumed.perform(.setKeepAwake(true))
        device.ac = false
        device.temperature = 90
        resumed.tick()
        precondition(!device.disabled && resumed.snapshot.safetyReason == "overTemperature")
        precondition(resumed.snapshot.lastSessionEnd == nil && device.stored?.timer == nil)
        device.ac = true
        device.temperature = 50
        _ = resumed.perform(.acknowledgeSafety)
        _ = resumed.perform(.setKeepAwake(true))
        device.bootID = "new"
        device.elapsed = 1
        device.writes.removeAll()
        let rebooted = ProtectionEngine(io: device)
        precondition(!device.disabled && !device.writes.contains(true))
        precondition(rebooted.snapshot.lastSessionEnd == .restart, "timed session survived reboot")
        _ = rebooted.perform(.setKeepAwake(true))
        device.elapsed += 901
        device.writes.removeAll()
        let expired = ProtectionEngine(io: device)
        precondition(!device.disabled && !device.writes.contains(true))
        precondition(expired.snapshot.lastSessionEnd == .timeLimit)
        _ = expired.perform(.setKeepAwake(true))
        device.stored?.timer = nil
        let corruptTimer = ProtectionEngine(io: device)
        precondition(!corruptTimer.snapshot.keepAwakeEnabled && !device.disabled)

        let partial = TestHardware()
        let timedEngine = ProtectionEngine(io: partial)
        _ = timedEngine.perform(.setSessionPolicy(timed))
        _ = timedEngine.perform(.setKeepAwake(true))
        partial.stored?.sessionPolicy = nil
        partial.writes.removeAll()
        let mismatched = ProtectionEngine(io: partial)
        precondition(!partial.disabled && !partial.writes.contains(true))
        precondition(mismatched.snapshot.lastSessionEnd == .timeLimit)
        _ = mismatched.perform(.setSessionPolicy(timed))
        _ = mismatched.perform(.setKeepAwake(true))
        partial.temperature = 95
        partial.elapsed = 900
        partial.writes.removeAll()
        let simultaneous = ProtectionEngine(io: partial)
        precondition(!partial.disabled && !partial.writes.contains(true))
        precondition(simultaneous.snapshot.safetyReason == "overTemperature")

        _ = corruptTimer.perform(.setSessionPolicy(SessionPolicy(duration: .hour)))
        device.ac = false
        precondition(corruptTimer.perform(.setKeepAwake(true)).snapshot.keepAwakeEnabled)
        for _ in 0..<14 { precondition(corruptTimer.perform(.extendSession).error == nil) }
        precondition(corruptTimer.snapshot.remainingSeconds == 8 * 3600)
        precondition(corruptTimer.snapshot.canExtendSession == false)
        precondition(corruptTimer.perform(.extendSession).error != nil)
        device.elapsed += 8 * 3600
        device.writeFails = true
        corruptTimer.tick()
        precondition(corruptTimer.snapshot.sleepRecoveryPending == true)
        device.writeFails = false
        corruptTimer.tick()
        precondition(!device.disabled && !corruptTimer.snapshot.mayPreventSleep)
        _ = corruptTimer.perform(.acknowledgeSafety)
        _ = corruptTimer.perform(.setSessionPolicy(SessionPolicy()))
        _ = corruptTimer.perform(.setKeepAwake(true))
        device.elapsed += 12 * 3600
        corruptTimer.tick()
        precondition(device.disabled && corruptTimer.snapshot.remainingSeconds == nil)
        precondition(corruptTimer.perform(.extendSession).error != nil)
        device.bootID = "third"
        device.elapsed = 0
        device.disabled = false
        let unlimited = ProtectionEngine(io: device)
        precondition(unlimited.snapshot.keepAwakeEnabled && device.disabled, "opted-in unlimited restore failed")

        let channel = TestChannel()
        let client = AppModel(monitor: false) { channel }
        client.refresh()
        var snapshot = RuntimeSnapshot(batteryPercent: 80, onACPower: false, hottestTemperature: 50, helperConnected: true)
        channel.reply(snapshot)
        client.setDuration(.hour)
        precondition(channel.requests == [.snapshot], "sent a command to a legacy helper")
        snapshot.sessionPolicy = timed
        client.refresh()
        channel.reply(snapshot)
        precondition(!client.canToggleSession && client.startBlocker != nil)
        client.setRequiresAC(false)
        precondition(channel.requests.last == .setSessionPolicy(SessionPolicy(duration: .fifteenMinutes)))
        channel.reply(start)
        client.extendSession()
        precondition(channel.requests.last == .extendSession)
        snapshot.keepAwakeEnabled = true
        snapshot.hottestTemperature = nil
        channel.reply(snapshot)
        precondition(client.canToggleSession, "missing sensors prevented a manual stop")
        print("Timed session and AC checks passed (simulated clock and power)")
    }
}
