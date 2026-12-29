import ContinuumCore
import Foundation

@main
struct IntegrationChecks {
    @MainActor static func main() throws {
        if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == "--render" {
            try render(to: URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true))
            return
        }
        try checkCatalogs()
        try checkLoginItem()
        checkClient()
        checkPolling()
        checkWake()
        checkDiagnostics()
        try checkProtection()
        checkInterruptedStarts()
        checkInterruptedStops()
        checkUpdateReadiness()
        checkQuit()
        try checkReserve()
        try checkSessions()
        try checkQuickSessions()
        try checkEvents()
        checkReminders()
        checkTrends()
        checkCommandPipes()
        try checkConcurrentCommands()
        checkLongRunningProtection()
        checkXPC()
        print("Continuum integration checks passed")
    }

    static func checkLoginItem() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let manager = LoginItemManager(directory: dir)
        precondition(!manager.isEnabled)
        try manager.setEnabled(true)
        try manager.setEnabled(true)
        precondition(manager.isEnabled)
        let data = try Data(contentsOf: dir.appendingPathComponent("com.edward.continuum.agent.plist"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
        precondition(plist["RunAtLoad"] as? Bool == true)
        precondition(plist["ProgramArguments"] as? [String] == [
            "/Applications/Continuum.app/Contents/MacOS/Continuum", "--launch-at-login"
        ])
        try manager.setEnabled(false)
        try manager.setEnabled(false)
        precondition(!manager.isEnabled)
    }

    @MainActor static func checkWake() {
        let channel = TestChannel()
        let model = AppModel(monitor: false) { channel }
        var sample = RuntimeSnapshot(batteryPercent: 80, hottestTemperature: 40, helperConnected: true)
        sample.sampledAt = Date()
        model.refresh()
        channel.reply(sample)
        let stale = sample
        model.refresh()
        model.refreshAfterWake()
        precondition(channel.requests == [.snapshot, .snapshot, .snapshot])
        sample.hottestTemperature = 65
        sample.sampledAt = sample.sampledAt?.addingTimeInterval(6)
        channel.reply(sample)
        channel.reply(stale, at: 1)
        precondition(model.snapshot == sample && !model.connectionFailed)
        let trend = model.history.trend(for: .temperature, range: .quarterHour)
        precondition(trend?.points.map(\.segment) == [1, 2])
        model.setKeepAwake(true)
        model.refreshAfterWake()
        precondition(channel.requests.count == 4 && model.commandPending)
        sample.keepAwakeEnabled = true
        channel.reply(sample)
        precondition(model.snapshot.keepAwakeEnabled && model.canConfigure)
        print("Wake refresh, stale poll and in-flight command checks passed")
    }

    @MainActor static func checkPolling() {
        let suite = "com.edward.continuum.polling." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let channel = TestChannel()
        let next = TestChannel()
        var channels = [channel, next]
        let model = AppModel(monitor: false, defaults: defaults) { channels.removeFirst() }
        let idle = RuntimeSnapshot(batteryPercent: 80, hottestTemperature: 40, helperConnected: true)
        let clock = ContinuousClock.now
        var seconds = 0
        func poll(_ snapshot: RuntimeSnapshot) {
            seconds += Int(model.pollRate.rawValue)
            model.refresh(at: clock + .seconds(seconds))
            var reading = snapshot
            reading.sampledAt = Date(timeIntervalSinceReferenceDate: Double(seconds))
            channel.reply(reading)
        }
        poll(idle)
        precondition(model.pollRate == .idle)
        for _ in 1...600 { poll(idle) }
        let hour = model.history.trend(for: .temperature, range: .hour)!
        precondition(seconds == 3603 && hour.points.count == 601 && hour.points.last?.segment == 1)
        precondition(hour.point(near: hour.points[0].date.addingTimeInterval(3)) != nil)
        for surface in [AppModel.Surface.details, .popover, .quickMenu] {
            let count = channel.requests.count
            model.setVisible(surface, true)
            model.setVisible(.settings, true)
            precondition(model.pollRate == .live && channel.requests.count == count + 1)
            channel.reply(idle)
            model.setVisible(surface, false)
            poll(idle)
            precondition(model.pollRate == .live, "settings still visible")
            model.setVisible(.settings, false)
            poll(idle)
            precondition(model.pollRate == .idle)
        }
        model.setMenuDisplay(.temperature)
        channel.reply(idle)
        precondition(model.pollRate == .live)
        model.setMenuDisplay(.remaining)
        poll(idle)
        precondition(model.pollRate == .idle)
        model.setKeepAwake(true)
        precondition(model.pollRate == .live && channel.requests.last == .setKeepAwake(true))
        var active = idle
        active.keepAwakeEnabled = true
        channel.reply(active)
        precondition(model.pollRate == .live)
        var recovery = idle
        recovery.sleepRecoveryPending = true
        poll(recovery)
        precondition(model.pollRate == .live)
        poll(idle)
        precondition(model.pollRate == .idle)
        model.refresh(at: clock)
        model.refresh(at: clock + .seconds(6))
        precondition(model.pollRate == .live && !channel.invalidated)
        model.refresh(at: clock + .seconds(9))
        precondition(channel.invalidated && model.connectionIssue == .timeout && next.requests == [.snapshot])
        print("Menu-only polling, visible windows, protection and stalled reply checks passed")
    }

    @MainActor static func checkClient() {
        let first = TestChannel()
        let second = TestChannel()
        let third = TestChannel()
        var channels = [first, second, third]
        let model = AppModel(monitor: false) { channels.removeFirst() }
        var installs = 0
        precondition(model.updates.postponeIfNeeded { installs += 1 }, "unconfirmed sleep allowed install")
        let start = ContinuousClock.now
        model.refresh(at: start)
        model.refresh(at: start + .seconds(3))
        precondition(first.requests == [.snapshot])
        let inactive = RuntimeSnapshot(batteryPercent: 80, hottestTemperature: 40, helperConnected: true)
        first.reply(inactive)
        precondition(model.canConfigure && model.snapshot == inactive)
        precondition(installs == 1 && !model.updates.waitingForSleep)
        model.refresh()
        model.setKeepAwake(true)
        precondition(model.commandPending && !model.canConfigure)
        precondition(model.updates.postponeIfNeeded { installs += 1 }, "install raced the enable command")
        model.setKeepAwake(true)
        precondition(first.requests == [.snapshot, .snapshot, .setKeepAwake(true)])
        var active = inactive
        active.keepAwakeEnabled = true
        first.reply(active, at: 2)
        first.reply(inactive, at: 1)
        precondition(model.snapshot == active && model.canConfigure, "late poll replaced a command")
        model.setThermalLimit(75)
        first.reply(active, error: "write failure")
        model.refresh()
        first.reply(active)
        precondition(model.errorMessage == "write failure", "a poll swallowed an action error")
        model.clearError()

        let staleDisconnect = first.disconnected
        model.refresh(at: start)
        model.refresh(at: start + .seconds(9))
        precondition(first.invalidated && !model.canConfigure && model.connectionFailed)
        precondition(model.snapshot.hottestTemperature == nil && model.snapshot.batteryPercent == nil)
        precondition(model.snapshot.keepAwakeEnabled, "lost active state during reconnect")
        second.reply(active)
        first.reply(inactive)
        staleDisconnect?()
        precondition(model.snapshot == active && model.canConfigure && !model.connectionFailed)
        model.setKeepAwake(false)
        second.disconnected?()
        precondition(!model.commandPending && model.errorMessage != nil)
        model.refresh()
        precondition(third.requests == [.snapshot], "command replayed after disconnect")
        var recovering = inactive
        recovering.sleepRecoveryPending = true
        third.reply(recovering)
        precondition(model.updates.waitingForSleep && installs == 1)
        model.refresh()
        third.reply(inactive)
        precondition(model.snapshot == inactive)
        model.updates.resumeIfSafe()
        precondition(!model.updates.waitingForSleep && installs == 2)
    }
}

@MainActor
final class TestChannel: HelperChannel {
    var disconnected: (() -> Void)?
    private(set) var invalidated = false
    private(set) var requests: [HelperRequest] = []
    private var replies: [HelperReply] = []

    func send(_ request: HelperRequest, revision: UUID?, reply: @escaping HelperReply) {
        requests.append(request)
        replies.append(reply)
    }

    func reply(_ snapshot: RuntimeSnapshot, error: String? = nil, at index: Int? = nil) {
        replies[index ?? (replies.count - 1)](HelperResponse(snapshot: snapshot, error: error))
    }

    func invalidate() { invalidated = true }
}
