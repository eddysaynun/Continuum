import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkDiagnostics() {
        var sample = RuntimeSnapshot(batteryPercent: 38, onACPower: true, hottestTemperature: 67.4,
                                     fanRPM: 2385, safetyReason: "/Users/example/private-label",
                                     helperConnected: true, fanControlReason: "private log")
        sample.sleepObservation = SleepObservation(disabled: true, checkedAt: Date())
        sample.events = [ProtectionEvent(date: Date(), kind: .protection(.overTemperature),
                                         sample: SensorSample(batteryPercent: 36, hottestTemperature: 97),
                                         thermalLimit: 86)]
        let report = DiagnosticReport(snapshot: sample, issue: nil)
        precondition(report.text.contains("仍被其他设置阻止") && report.text.contains("已连接"))
        for secret in ["/Users/", "private", "67.4", "2385", "36%", "overTemperature", sample.events!.first!.id.uuidString] {
            precondition(!report.text.contains(secret))
        }
        precondition(sample.mayPreventSleep && sample.needsAttention)
        let initial = TestChannel()
        let stalled = TestChannel()
        let final = TestChannel()
        var channels = [initial, stalled, final]
        let model = AppModel(monitor: false) { channels.removeFirst() }
        let start = ContinuousClock.now
        model.refresh(at: start)
        model.refresh(at: start + .seconds(9))
        precondition(model.connectionIssue == .timeout && stalled.requests == [.snapshot])
        let offlineReport = DiagnosticReport(snapshot: model.snapshot, issue: model.connectionIssue)
        precondition(offlineReport.text.contains("请求超时") && !offlineReport.text.contains("可用"))
        model.reconnect()
        precondition(stalled.invalidated && final.requests == [.snapshot])
        stalled.reply(sample)
        precondition(model.connectionFailed && model.snapshot.sleepObservation == nil)
        final.reply(sample)
        precondition(!model.connectionFailed && model.snapshot.sleepBlockedExternally)
        var installs = 0
        precondition(model.updates.postponeIfNeeded { installs += 1 })
        model.inspectStatus()
        precondition(final.requests.last == .inspectStatus && !model.canConfigure)
        sample.sleepObservation = SleepObservation(disabled: false, checkedAt: Date())
        final.reply(sample)
        precondition(installs == 1 && !model.snapshot.sleepBlockedExternally)
        precondition(!model.commandPending && !model.updates.waitingForSleep)
        final.disconnected?()
        precondition(model.connectionIssue == .interrupted && model.snapshot.sleepObservation == nil)
        print("Diagnostic report privacy and explicit connection retry checks passed")
    }
}
