import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkTrends() {
        let origin = Date(timeIntervalSinceReferenceDate: 50_000)
        let selection = DetailSelection(range: .hour)
        precondition(selection.page == .overview)
        for metric in HardwareMetric.allCases {
            selection.showTrend(metric)
            precondition(selection.page == .trends && selection.metric == metric && selection.range == .hour)
        }
        var history = HardwareHistory()
        var sample = RuntimeSnapshot(batteryPercent: 99, onACPower: true, hottestTemperature: 50, fanRPM: 0,
                                     helperConnected: true)
        var critical = sample
        critical.batteryReserve = 35
        critical.batteryPercent = 35
        precondition(HardwareMetric.battery.warning(critical) == nil)
        critical.batteryPercent = 34
        critical.hottestTemperature = critical.thermalLimit
        precondition(HardwareMetric.battery.warning(critical) == SafetyReason.lowBattery.title(reserve: 35))
        precondition(HardwareMetric.temperature.warning(critical) == SafetyReason.overTemperature.title(reserve: nil))
        precondition(HardwareMetric.fan.warning(critical) == nil)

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
        precondition(trend().point(near: sample.sampledAt) == nil, "hover replaced a missing last reading")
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
        let samples = trend()
        precondition(samples.adjacent(to: nil, forward: true) == samples.points.first)
        precondition(samples.adjacent(to: nil, forward: false) == samples.points.last)
        for (index, point) in samples.points.enumerated() {
            precondition(samples.point(at: point.date) == point)
            precondition(samples.adjacent(to: point.date, forward: true) == samples.points[min(index + 1, 4)])
            precondition(samples.adjacent(to: point.date, forward: false) == samples.points[max(index - 1, 0)])
        }
        precondition(samples.point(at: origin.addingTimeInterval(3.1)) == nil)
        precondition(samples.point(at: origin.addingTimeInterval(45)) == nil)
        precondition(samples.adjacent(to: origin.addingTimeInterval(6), forward: false)?.value == 60)
        precondition(samples.adjacent(to: origin.addingTimeInterval(6), forward: true)?.value == 70)
        var cursor = TrendCursor.live
        cursor.preview(samples.points[1].date)
        precondition(!cursor.isPinned && cursor.date == samples.points[1].date)
        cursor.select(cursor.date)
        cursor.preview(nil)
        cursor.preview(origin)
        precondition(cursor == .pinned(samples.points[1].date))
        cursor.move(in: samples, forward: true)
        precondition(cursor == .pinned(samples.points[2].date))
        cursor.move(in: samples, forward: false)
        precondition(cursor == .pinned(samples.points[1].date))
        cursor.select(cursor.date)
        precondition(cursor == .live)
        cursor.move(in: samples, forward: false)
        precondition(cursor.date == samples.points.last?.date)
        cursor.select(nil)
        precondition(cursor == .live)
        add(-1)
        precondition(trend().points.count == 1, "timestamps crossed a clock adjustment")
        for tick in 0...1_500 { add(Double(tick * 3)) }
        precondition(trend().points.count == 301)
        precondition(trend(range: .hour).points.count == 1_201)
        precondition(trend(range: .hour).points.first?.date == origin.addingTimeInterval(900))
        let full = trend(range: .hour)
        for point in full.points {
            precondition(full.point(near: point.date) == point)
            precondition(full.point(near: point.date.addingTimeInterval(0.9)) == point)
        }
        let header = "timestamp_utc,temperature_c,fan_rpm,battery_percent"
        let hour = String(decoding: history.csv(in: .hour)!, as: UTF8.self).components(separatedBy: "\r\n")
        let short = String(decoding: history.csv(in: .quarterHour)!, as: UTF8.self).components(separatedBy: "\r\n")
        precondition(hour.count == 1203 && short.count == 303 && hour.first == header && short.first == header)
        precondition(hour.last == "" && Array(hour.suffix(302)) == Array(short.dropFirst()))
        precondition(short[1].hasSuffix("Z,70.0,,99.0"))
        add(9000)
        precondition(trend(range: .hour).points.count == 1)
        sample.hottestTemperature = .nan
        sample.batteryPercent = -1
        add(9003)
        precondition(trend().current == nil && trend(.battery).current == nil)
        precondition(history.trend(for: .fan, range: .hour) == nil)
        let missing = String(decoding: history.csv(in: .hour)!, as: UTF8.self)
        precondition(missing.hasSuffix("Z,,,\r\n") && !missing.contains("nan"))
        history.clear()
        history.append(sample)
        precondition(history.isEmpty && history.csv(in: .hour) == nil)
        history.clear()
        sample.hottestTemperature = 46.75
        sample.fanRPM = 0
        sample.batteryPercent = 42
        sample.fanControlReason = "private text"
        sample.sampledAt = Date(timeIntervalSince1970: 0.125)
        history.append(sample)
        let csv = String(decoding: history.csv(in: .hour)!, as: UTF8.self)
        precondition(csv == header + "\r\n1970-01-01T00:00:00.125Z,46.75,0,42.0\r\n")
        precondition(trend().points.count == 1)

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
        let beforeClear = channel.requests.count
        let events = model.snapshot.events
        model.clearTrends()
        precondition(model.history.isEmpty && model.snapshot.keepAwakeEnabled)
        precondition(channel.requests.count == beforeClear && model.snapshot.events == events)
        precondition(active.title == "60分" && active.toolTip.contains("1 小时"))
        device.elapsed += 3_595
        engine.tick()
        reply()
        precondition(MenuBarStatus(snapshot: model.snapshot, display: .remaining).title == "5秒")
        precondition(model.history.trend(for: .battery, range: .hour)?.points.count == 1)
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
