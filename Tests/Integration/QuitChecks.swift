import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkQuit() {
        let channel = TestChannel()
        let next = TestChannel()
        let last = TestChannel()
        var channels = [channel, next, last]
        let model = AppModel(monitor: false) { channels.removeFirst() }
        var exits = 0
        var problems = [Bool]()
        var prompts = [QuitPrompt]()
        func quit(_ choice: QuitChoice) {
            model.requestUserQuit(choose: { prompts.append($0); return choice },
                                  terminate: { exits += 1 }, showProblem: { problems.append($0) })
        }
        var idle = RuntimeSnapshot(batteryPercent: 80, hottestTemperature: 55, helperConnected: true)
        idle.sleepCheckFailed = false
        idle.sleepObservation = SleepObservation(disabled: false, checkedAt: Date())
        var active = idle
        active.keepAwakeEnabled = true
        active.remainingSeconds = 1800
        active.sleepObservation = SleepObservation(disabled: true, checkedAt: Date())
        quit(.cancel)
        precondition(prompts == [.unknown] && exits == 0)
        model.refresh()
        channel.reply(idle)
        quit(.quit)
        precondition(prompts.count == 1 && exits == 1)
        model.setKeepAwake(true)
        quit(.cancel)
        precondition(prompts.last == .busy)
        channel.reply(active)
        quit(.cancel)
        quit(.quit)
        precondition(prompts.last == .active("剩余 30 分钟", waitingForUpdate: false))
        precondition(channel.requests == [.snapshot, .setKeepAwake(true)] && exits == 2)
        quit(.stopAndQuit)
        quit(.quit)
        precondition(exits == 2 && model.stoppingToQuit && channel.requests.last == .setKeepAwake(false))
        channel.reply(idle)
        channel.reply(idle)
        precondition(exits == 3 && !model.stoppingToQuit && problems.isEmpty)

        var external = idle
        external.sleepObservation = active.sleepObservation
        var recovering = idle
        recovering.sleepRecoveryPending = true
        var unsaved = idle
        unsaved.stateSaveFailed = true
        for (bad, prompt) in [(external, QuitPrompt.external), (recovering, .recovering), (unsaved, .unsaved)] {
            model.refresh()
            channel.reply(active)
            quit(.stopAndQuit)
            channel.reply(bad)
            quit(.cancel)
            precondition(prompts.last == prompt && exits == 3 && !model.stoppingToQuit)
        }
        precondition(problems == [true, false, false])
        model.refresh()
        channel.reply(active)
        quit(.stopAndQuit)
        channel.reply(idle, error: "simulated failure")
        precondition(problems.count == 4 && exits == 3)
        model.refresh()
        channel.reply(active)
        quit(.stopAndQuit)
        channel.disconnected?()
        channel.reply(idle)
        precondition(problems.count == 5 && exits == 3 && !model.stoppingToQuit)
        model.refresh()
        next.reply(active)
        quit(.stopAndQuit)
        model.refresh(at: .now + .seconds(9))
        next.reply(idle)
        precondition(problems.count == 6 && exits == 3 && !model.stoppingToQuit)
        last.reply(active)
        var installs = 0
        precondition(model.updates.postponeIfNeeded { installs += 1 })
        quit(.stopAndQuit)
        precondition(prompts.last == .active("剩余 30 分钟", waitingForUpdate: true))
        last.reply(idle)
        precondition(installs == 1 && exits == 3 && !model.stoppingToQuit && problems.count == 6)
        precondition(!model.updates.waitingForSleep, "Sparkle did not receive control")
        model.refresh()
        active.controlRevision = UUID()
        last.reply(active)
        model.requestUserQuit(choose: { _ in
            model.refresh()
            active.controlRevision = UUID()
            last.reply(active)
            return .stopAndQuit
        }, terminate: { exits += 1 }, showProblem: { problems.append($0) })
        precondition(problems.count == 7 && exits == 3 && last.requests.last == .snapshot)
        precondition(!model.stoppingToQuit && model.snapshot.keepAwakeEnabled)
        print("User-initiated quit, failure and update handoff checks passed")
    }
}
