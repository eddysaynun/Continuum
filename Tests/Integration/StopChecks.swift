import ContinuumCore
import Foundation

extension IntegrationChecks {
    static func checkInterruptedStops() {
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        _ = engine.perform(.setRestoreAfterReboot(true))
        _ = engine.perform(.setKeepAwake(true))
        var interrupted: PersistedState?
        device.onVerifiedWrite = { [weak device] disabled in
            if !disabled { interrupted = device?.stored }
        }
        device.elapsed += 187
        let stopped = engine.perform(.setKeepAwake(false))
        precondition(stopped.error == nil && stopped.snapshot.sleepObservation?.disabled == false)
        precondition(interrupted?.pendingEnd == .manual && interrupted?.wasActive == false)
        precondition(device.stored?.pendingEnd == nil)
        for bootID in ["first", "second"] {
            for alreadyApplied in [false, true] {
                let afterCrash = TestHardware()
                afterCrash.disabled = !alreadyApplied
                afterCrash.bootID = bootID
                afterCrash.stored = interrupted
                let recovered = ProtectionEngine(io: afterCrash)
                precondition(!afterCrash.disabled && !afterCrash.writes.contains(true))
                precondition(!recovered.snapshot.keepAwakeEnabled && recovered.snapshot.lastSessionEnd == .manual)
                precondition(afterCrash.stored?.pendingEnd == nil && afterCrash.stored?.wasActive == false)
                precondition(recovered.snapshot.events?.first?.elapsedSeconds == 187)
                let nextStart = ProtectionEngine(io: afterCrash)
                precondition(nextStart.snapshot.events == recovered.snapshot.events)
            }
        }
        let failed = TestHardware()
        failed.disabled = true
        failed.stored = interrupted
        failed.writeFails = true
        let retrying = ProtectionEngine(io: failed)
        precondition(retrying.snapshot.sleepRecoveryPending == true && failed.stored?.pendingEnd == nil)
        precondition(retrying.snapshot.sleepObservation == nil && retrying.needsMonitoring)
        failed.writeFails = false
        retrying.tick()
        precondition(!failed.disabled && retrying.snapshot.sleepObservation?.disabled == false)
        failed.disabled = true
        precondition(retrying.perform(.acknowledgeSafety).error != nil)
        precondition(!failed.disabled && retrying.snapshot.safetyReason != nil)
        precondition(retrying.perform(.acknowledgeSafety).error == nil)

        // Another tool may already have blocked sleep. Never re-apply that
        // prohibition after it was removed during a session.
        let external = TestHardware()
        external.disabled = true
        let observing = ProtectionEngine(io: external)
        precondition(observing.perform(.inspectStatus).snapshot.sleepBlockedExternally)
        precondition(external.writes.isEmpty && external.stored == nil)
        _ = observing.perform(.setKeepAwake(true))
        external.disabled = false
        external.writes.removeAll()
        let result = observing.perform(.setKeepAwake(false))
        precondition(result.error == nil && external.writes.isEmpty && !external.disabled)
        precondition(!result.snapshot.sleepBlockedExternally)
        external.disabled = true
        _ = observing.perform(.setKeepAwake(true))
        precondition(observing.perform(.setKeepAwake(false)).snapshot.sleepBlockedExternally)
        external.elapsed += 16
        external.disabled = false
        precondition(!observing.perform(.snapshot).snapshot.sleepBlockedExternally)
        let priorWrites = external.writes
        external.readFails = true
        let unknown = observing.perform(.inspectStatus)
        precondition(unknown.error != nil && unknown.snapshot.sleepObservation == nil && external.writes == priorWrites)
        external.readFails = false
        _ = observing.perform(.setKeepAwake(true))
        external.disabled = false
        let inspection = observing.perform(.inspectStatus).snapshot
        precondition(inspection.keepAwakeEnabled && inspection.sleepObservation?.disabled == false)
        observing.tick()
        precondition(!observing.snapshot.keepAwakeEnabled && !external.disabled)
        print("Interrupted stop and external sleep setting checks passed")
    }
}
