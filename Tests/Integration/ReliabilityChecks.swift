import ContinuumCore
import Foundation
import os

extension IntegrationChecks {
    static func checkCommandPipes() {
        // Harmless, fixed test tools only. No power setting is read or changed.
        let large = SystemCommand.run("/usr/bin/printf", ["%0200000d", "1"])
        precondition(large.status == 0 && large.output.utf8.count == 200_000 && large.error.isEmpty)
        let tooLarge = SystemCommand.run("/usr/bin/printf", ["%0400000d", "2"])
        precondition(tooLarge.status != 0 && tooLarge.output.isEmpty && !tooLarge.error.isEmpty)
        let invalid = SystemCommand.run("/usr/bin/printf", ["%d", "invalid"])
        precondition(invalid.status != 0 && !invalid.error.isEmpty)
        let timedOut = SystemCommand.run("/bin/sleep", ["3"], timeout: .milliseconds(50))
        precondition(timedOut.status == -1 && timedOut.output.isEmpty && timedOut.error.contains("超时"))
        let next = SystemCommand.run("/usr/bin/printf", ["ok"])
        precondition(next.status == 0 && next.output == "ok")
        print("Bounded subprocess output, error and timeout checks passed")
    }

    static func checkConcurrentCommands() throws {
        let runtime = HelperRuntime(io: TestHardware())
        func send(_ request: HelperRequest, revision: UUID? = nil, copies: Int = 1) throws -> [HelperResponse] {
            let encoder = JSONEncoder()
            let payload: Data
            if let revision {
                payload = try encoder.encode(ConditionalRequest(request, revision: revision))
            } else {
                payload = try encoder.encode(request)
            }
            let replies = OSAllocatedUnfairLock(initialState: [HelperResponse]())
            let group = DispatchGroup()
            DispatchQueue.concurrentPerform(iterations: copies) { _ in
                group.enter()
                runtime.perform(payload) { data in
                    defer { group.leave() }
                    if let response = try? JSONDecoder().decode(HelperResponse.self, from: data) {
                        replies.withLock { $0.append(response) }
                    }
                }
            }
            precondition(group.wait(timeout: .now() + 5) == .success)
            let responses = replies.withLock { $0 }
            precondition(responses.count == copies)
            return responses
        }

        let first = try send(.snapshot)[0].snapshot
        let starts = try send(.startTimed(.fifteenMinutes), revision: first.controlRevision, copies: 64)
        precondition(starts.filter { $0.error == nil }.count == 1)
        let running = starts[0].snapshot
        precondition(starts.allSatisfy { $0.snapshot == running } && running.remainingSeconds == 900)
        let extensions = try send(.extendSession, revision: running.controlRevision, copies: 64)
        precondition(extensions.filter { $0.error == nil }.count == 1)
        let extended = extensions[0].snapshot
        precondition(extensions.allSatisfy { $0.snapshot == extended } && extended.remainingSeconds == 2700)
        let stops = try send(.setKeepAwake(false), revision: extended.controlRevision, copies: 64)
        precondition(stops.filter { $0.error == nil }.count == 1)
        precondition(stops.allSatisfy { !$0.snapshot.mayPreventSleep && $0.snapshot.events?.count == 2 })
        print("Concurrent helper checks passed (192 requests, three transitions)")
    }

    /// Repeatable simulated workload. No process, system preference or wall-clock wait.
    static func checkLongRunningProtection() {
        let hardware = TestHardware()
        var engine = ProtectionEngine(io: hardware)
        var seed: UInt64 = 42
        func next(_ count: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 32) % UInt64(count))
        }
        var active = 0
        var recoveries = 0
        var failedSaves = 0
        for step in 0..<4096 {
            hardware.elapsed += Double([1, 3, 3, 6, 12, 18, 30, 180][next(8)])
            hardware.temperature = [nil, 55, 52, 61, 57, 79, 93, 63][next(8)]
            hardware.battery = [87, 70, nil, 19, 45, 22, 88, 48][next(8)]
            hardware.ac = [true, false, true, true, nil][next(5)]
            hardware.readFails = next(12) == 0
            hardware.writeFails = next(9) == 0
            hardware.saveFails = next(11) == 0
            if step.isMultiple(of: 251) {
                hardware.bootID = "boot-\(step)"
                hardware.elapsed = 0
                engine = ProtectionEngine(io: hardware)
            } else if next(20) == 0 {
                engine = ProtectionEngine(io: hardware)
            }
            if engine.snapshot.safetyReason != nil {
                _ = engine.perform(.acknowledgeSafety)
            } else {
                let action: HelperRequest
                switch next(14) {
                case 0: action = .setSessionPolicy(SessionPolicy(duration: [.unlimited, .halfHour][next(2)], requiresAC: next(2) == 1))
                case 1: action = .setRestoreAfterReboot(next(2) == 1)
                case 2: action = .setBatteryReserve([20, 40, 60][next(3)])
                case 3: action = .setThermalLimit(Double(75 + next(16)))
                case 4: action = .setKeepAwake(false)
                case 5: action = .extendSession
                case 6: action = .inspectStatus
                case 7: action = .snapshot
                case 8, 9: action = .startTimed(SessionDuration(rawValue: 1 + next(480))!)
                default: action = .setKeepAwake(true)
                }
                _ = engine.perform(action)
            }
            engine.tick()
            let result = engine.snapshot
            precondition(result.events!.count <= ProtectionEvent.limit && result.controlRevision != nil)
            if result.keepAwakeEnabled {
                active += 1
                precondition(hardware.disabled && engine.needsMonitoring && result.safetyReason == nil)
                precondition(result.sleepRecoveryPending == false && !result.tooHot && !result.batteryTooLow)
                precondition(result.sessionPolicy?.requiresAC != true || result.onACPower == true)
                if result.sessionPolicy?.duration == .unlimited {
                    precondition(result.remainingSeconds == nil && result.temporarySession == false)
                } else {
                    precondition((1...28800).contains(result.remainingSeconds ?? 0))
                }
            } else {
                precondition(result.remainingSeconds == nil && result.elapsedSeconds == nil && result.canExtendSession == nil)
            }
            if result.sleepRecoveryPending == true {
                recoveries += 1
                precondition(engine.needsMonitoring && result.safetyReason != nil && result.mayPreventSleep)
            }
            if result.stateSaveFailed == true {
                failedSaves += 1
                precondition(engine.needsMonitoring)
            } else if let persisted = hardware.stored {
                precondition(persisted.wasActive == result.keepAwakeEnabled)
                precondition(persisted.latchedReason?.rawValue == result.safetyReason)
                precondition(persisted.pendingEnd == nil && persisted.pendingStart == nil)
            }
        }
        precondition(active > 100 && recoveries > 10 && failedSaves > 10)
        hardware.readFails = false
        hardware.writeFails = false
        hardware.saveFails = false
        _ = engine.perform(.setKeepAwake(false))
        engine.tick()
        let final = ProtectionEngine(io: hardware)
        precondition(!hardware.disabled && !final.needsMonitoring && !final.snapshot.keepAwakeEnabled)
        print("4,096 mixed protection steps passed (\(active) active, \(recoveries) recovering, \(failedSaves) pending saves)")
    }
}
