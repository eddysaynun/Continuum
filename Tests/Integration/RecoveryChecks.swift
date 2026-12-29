import ContinuumCore
import Foundation

extension IntegrationChecks {
    static func checkInterruptedStarts() {
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        _ = engine.perform(.setRestoreAfterReboot(true))
        var interrupted: PersistedState?
        device.onVerifiedWrite = { [weak device] disabled in
            if disabled { interrupted = device?.stored }
        }
        precondition(engine.perform(.setKeepAwake(true)).snapshot.keepAwakeEnabled)
        precondition(interrupted?.pendingStart == true && interrupted?.wasActive == true)
        precondition(device.stored?.pendingStart == nil)
        device.writes.removeAll()
        let verified = ProtectionEngine(io: device)
        precondition(verified.snapshot.keepAwakeEnabled && device.writes.isEmpty)
        precondition(verified.snapshot.events?.count == 1)
        for currentBoot in ["first", "next"] {
            for applied in [false, true] {
                let afterCrash = TestHardware()
                afterCrash.disabled = applied
                afterCrash.bootID = currentBoot
                afterCrash.stored = interrupted
                let recovered = ProtectionEngine(io: afterCrash)
                precondition(!afterCrash.disabled && !afterCrash.writes.contains(true))
                precondition(!recovered.snapshot.keepAwakeEnabled && recovered.snapshot.lastSessionEnd == .restart)
                precondition(afterCrash.stored?.pendingStart == nil && afterCrash.stored?.wasActive == false)
                let again = ProtectionEngine(io: afterCrash)
                precondition(again.snapshot.events == recovered.snapshot.events)
            }
        }
        let external = TestHardware()
        external.stored = interrupted
        external.stored?.originalSleepDisabled = true
        external.disabled = true
        let preserved = ProtectionEngine(io: external)
        precondition(preserved.snapshot.sleepBlockedExternally && external.writes.isEmpty)
        let unavailable = TestHardware()
        unavailable.stored = interrupted
        unavailable.disabled = true
        unavailable.writeFails = true
        let pending = ProtectionEngine(io: unavailable)
        precondition(pending.snapshot.sleepRecoveryPending == true && !pending.snapshot.keepAwakeEnabled)
        unavailable.writeFails = false
        pending.tick()
        precondition(!unavailable.disabled && !pending.snapshot.mayPreventSleep)

        // The first save succeeded but committing the verified activation failed.
        let full = TestHardware()
        full.onVerifiedWrite = { [weak full] enabled in
            if enabled { full?.saveFails = true }
        }
        let started = ProtectionEngine(io: full)
        _ = started.perform(.setKeepAwake(true))
        precondition(started.snapshot.stateSaveFailed == true && full.stored?.pendingStart == true)
        full.saveFails = false
        let stopped = ProtectionEngine(io: full)
        precondition(!full.disabled && !stopped.snapshot.keepAwakeEnabled && full.stored?.pendingStart == nil)
        print("Interrupted activation and restart checks passed")
    }

    @MainActor static func checkUpdateReadiness() {
        let hardware = TestHardware()
        let service = ProtectionEngine(io: hardware)
        let channel = TestChannel()
        let model = AppModel(monitor: false) { channel }
        model.refresh()
        channel.reply(service.snapshot)
        precondition(!model.hasConfirmedSleep)
        var installs = 0
        precondition(model.updates.postponeIfNeeded { installs += 1 })
        model.refresh()
        precondition(channel.requests.last == .inspectStatus)
        hardware.readFails = true
        let failed = service.perform(.inspectStatus)
        precondition(failed.error != nil && failed.snapshot.sleepCheckFailed == true)
        precondition(failed.snapshot.mayPreventSleep && failed.snapshot.needsAttention)
        channel.reply(failed.snapshot, error: failed.error)
        precondition(installs == 0 && model.updates.waitingForSleep)
        hardware.readFails = false
        hardware.disabled = true
        hardware.elapsed += 14
        model.refresh()
        precondition(channel.requests.last == .snapshot)
        channel.reply(service.perform(.snapshot).snapshot)
        precondition(model.snapshot.sleepCheckFailed == true)
        hardware.elapsed += 1
        model.refresh()
        channel.reply(service.perform(.snapshot).snapshot)
        precondition(model.snapshot.sleepBlockedExternally && model.snapshot.sleepCheckFailed == false)
        precondition(installs == 0 && hardware.writes.isEmpty)
        hardware.disabled = false
        hardware.elapsed += 15
        model.refresh()
        channel.reply(service.perform(.snapshot).snapshot)
        precondition(!model.hasConfirmedSleep && installs == 0, "stale observation allowed install")
        var ready = service.snapshot
        for age in [10.0, -10.0, 0.0] {
            model.refresh()
            precondition(channel.requests.last == .inspectStatus)
            ready.sleepObservation = SleepObservation(disabled: false, checkedAt: Date.now.addingTimeInterval(age))
            ready.stateSaveFailed = age == 0
            channel.reply(ready)
            precondition(installs == 0, "invalid timestamp or state failure allowed install")
        }
        model.refresh()
        precondition(channel.requests.last == .snapshot)
        ready.stateSaveFailed = false
        channel.reply(ready)
        model.updates.resumeIfSafe()
        precondition(model.hasConfirmedSleep && !model.updates.waitingForSleep && installs == 1)
        precondition(hardware.writes.isEmpty)
        print("Update sleep verification, backoff and single-resume checks passed")
    }
}
