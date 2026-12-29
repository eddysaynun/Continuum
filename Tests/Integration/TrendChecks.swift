import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkTrends() {
        let origin = Date(timeIntervalSinceReferenceDate: 50_000)
        var selection = DetailSelection(range: .hour)
        precondition(selection.page == .overview)
        for metric in HardwareMetric.allCases {
            selection.showTrend(metric)
            precondition(selection.page == .trends && selection.metric == metric && selection.range == .hour)
        }
        var history = HardwareHistory()
        var sample = RuntimeSnapshot(batteryPercent: 99, onACPower: true, hottestTemperature: 50, fanRPM: 0,
                                     helperConnected: true)
        func add(_ offset: TimeInterval) {
            sample.sampledAt = origin.addingTimeInterval(offset)
            history.append(sample)
        }
        func trend(_ metric: HardwareMetric = .temperature, range: TrendRange = .quarterHour) -> Trend {
            history.trend(for: metric, range: range)!
        }
        precondition(history.trend(for: .temperature, range: .hour) == nil)
        add(0)
        add(0)
        precondition(trend().points.count == 1, "repeated cached reading counted twice")
        precondition(trend(.fan).current == 0 && trend(.fan).high == 0)
        sample.hottestTemperature = 60
        add(3)
        sample.hottestTemperature = nil
        sample.fanRPM = -1
        add(6)
        precondition(trend().current == nil && trend(.fan).current == nil)
        sample.hottestTemperature = 70
        add(9)
        precondition(trend().low == 50 && trend().average == 60 && trend().high == 70)
        precondition(trend().points.map(\.segment) == [1, 1, 2])
        precondition(trend(.battery).points.map(\.segment) == [1, 1, 1, 1])
        history.interrupt()
        add(12)
        add(42)
        precondition(trend().points.map(\.segment) == [1, 1, 2, 3, 4])
        precondition(trend().point(near: origin.addingTimeInterval(30)) == nil)
        precondition(trend().point(near: origin.addingTimeInterval(6)) == nil, "hover fabricated a missing sample")
        precondition(trend().point(near: origin.addingTimeInterval(3.1))?.value == 60)
        precondition(trend().point(near: origin.addingTimeInterval(44))?.value == 70)
        add(-1)
        precondition(trend().points.count == 1, "timestamps crossed a clock adjustment")
        for tick in 0...1_500 { add(Double(tick * 3)) }
        precondition(trend().points.count == 301)
        precondition(trend(range: .hour).points.count == 1_201)
        precondition(trend(range: .hour).points.first?.date == origin.addingTimeInterval(900))
        add(9000)
        precondition(trend(range: .hour).points.count == 1)
        sample.hottestTemperature = .nan
        sample.batteryPercent = -1
        add(9003)
        precondition(trend().current == nil && trend(.battery).current == nil)
        precondition(history.trend(for: .fan, range: .hour) == nil)

        let suite = "com.edward.continuum.trends.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let channel = TestChannel()
        let model = AppModel(monitor: false, defaults: defaults) { channel }
        precondition(model.menuDisplay == .icon)
        model.setMenuDisplay(.temperature)
        let relaunched = AppModel(monitor: false, defaults: defaults) { channel }
        precondition(relaunched.menuDisplay == .temperature)
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        _ = engine.perform(.setSessionPolicy(SessionPolicy(duration: .hour)))
        func reply() {
            model.refresh()
            channel.reply(engine.snapshot)
        }
        reply()
        device.elapsed += 1
        _ = engine.perform(.setRestoreAfterReboot(true))
        reply()
        precondition(model.history.trend(for: .temperature, range: .hour)?.points.count == 1)
        precondition(MenuBarStatus(snapshot: model.snapshot, display: .temperature).title == "50°")
        precondition(MenuBarStatus(snapshot: model.snapshot, display: .remaining).title.isEmpty)
        _ = engine.perform(.setKeepAwake(true))
        reply()
        let active = MenuBarStatus(snapshot: model.snapshot, display: .remaining)
        precondition(active.title == "60分" && active.toolTip.contains("1 小时"))
        device.elapsed += 3_595
        engine.tick()
        reply()
        precondition(MenuBarStatus(snapshot: model.snapshot, display: .remaining).title == "5秒")
        device.battery = 10
        engine.tick()
        reply()
        let warning = MenuBarStatus(snapshot: model.snapshot, display: .temperature)
        precondition(warning.title.isEmpty && warning.symbol.contains("exclamationmark"))
        channel.disconnected?()
        let offline = MenuBarStatus(snapshot: model.snapshot, display: .temperature)
        precondition(offline.title.isEmpty && !offline.toolTip.contains("°"))
        print("Trend, sampling and menu bar checks passed")
    }
}
