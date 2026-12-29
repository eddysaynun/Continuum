import ContinuumCore
import Foundation

enum HardwareMetric: String, CaseIterable {
    case temperature = "温度"
    case fan = "风扇"
    case battery = "电量"

    var title: String { localized(rawValue) }

    func format(_ value: Double?) -> String {
        guard let value else { return "—" }
        switch self {
        case .temperature: return String(format: "%.1f°C", value)
        case .fan: return String(format: "%.0f RPM", value)
        case .battery: return String(format: "%.0f%%", value)
        }
    }
}

enum TrendRange: Int, CaseIterable {
    case quarterHour = 900
    case hour = 3600
}

struct TrendPoint: Identifiable, Equatable {
    let date: Date
    let value: Double
    let segment: Int
    var id: Date { date }
}

struct Trend {
    let points: [TrendPoint]
    let dates: ClosedRange<Date>
    let current: Double?
    let low: Double
    let high: Double
    let average: Double

    private func lowerBound(_ date: Date) -> Int {
        var next = points.startIndex
        var end = points.endIndex
        while next < end {
            let mid = next + (end - next) / 2
            if points[mid].date < date { next = mid + 1 } else { end = mid }
        }
        return next
    }

    // Keep a pinned reading attached to its timestamp as the time window moves.
    // A selection that expired must never silently jump to a newer reading.
    func point(at date: Date?) -> TrendPoint? {
        guard let date else { return nil }
        let index = lowerBound(date)
        guard index < points.endIndex, points[index].date == date else { return nil }
        return points[index]
    }

    func adjacent(to date: Date?, forward: Bool) -> TrendPoint? {
        guard !points.isEmpty else { return nil }
        guard let date else { return forward ? points.first : points.last }
        let index = lowerBound(date)
        if !forward { return points[max(0, index - 1)] }
        guard index < points.count else { return points.last }
        return points[points[index].date == date ? min(points.count - 1, index + 1) : index]
    }

    func point(near date: Date?) -> TrendPoint? {
        guard let date else { return nil }
        // Pointer events are more frequent than samples. Search only the two
        // bracketing measurements, even with a full hour of data.
        let next = lowerBound(date)
        let neighbors = points[max(0, next - 1)..<min(points.endIndex, next + 1)]
        let spansGap = neighbors.first?.segment != neighbors.last?.segment ||
            (next == points.endIndex && current == nil)
        guard let nearest = neighbors.min(by: {
            abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date))
        }), abs(nearest.date.timeIntervalSince(date)) <= (spansGap ? 1.5 : 4) else { return nil }
        return nearest
    }
}

/// Keep only measurements. A sample never retains the helper's event list or preferences.
struct HardwareHistory {
    private struct Sample {
        let date: Date
        let temperature: Double?
        let fan: Double?
        let battery: Double?
        let startsSegment: Bool

        func value(for metric: HardwareMetric) -> Double? {
            switch metric {
            case .temperature: return temperature
            case .fan: return fan
            case .battery: return battery
            }
        }
    }

    private var samples: [Sample] = []
    private var interrupted = true
    private var lastCleared: Date?
    private static let maximumCount = TrendRange.hour.rawValue / 3 + 1

    var isEmpty: Bool { samples.isEmpty }

    mutating func interrupt() { interrupted = true }

    mutating func clear() {
        // Ignore a settings reply returning the same sample that was just cleared.
        if let last = samples.last { lastCleared = last.date }
        samples.removeAll()
        interrupt()
    }

    mutating func append(_ snapshot: RuntimeSnapshot) {
        guard snapshot.helperConnected, let date = snapshot.sampledAt, date != lastCleared else { return }
        lastCleared = nil
        // Polls, acknowledgments and preference changes can return the same cached sample.
        if let previous = samples.last {
            let interval = date.timeIntervalSince(previous.date)
            if interval == 0 { return }
            if interval < 0 { samples.removeAll(keepingCapacity: true) }
            if interval > 8 { interrupted = true }
        }
        let sensors = SensorSample(batteryPercent: snapshot.batteryPercent,
                                   hottestTemperature: snapshot.hottestTemperature)
        samples.append(Sample(date: date, temperature: sensors.hottestTemperature,
                              fan: snapshot.fanRPM.flatMap { $0 >= 0 ? Double($0) : nil },
                              battery: sensors.batteryPercent, startsSegment: interrupted))
        interrupted = false
        let cutoff = date.addingTimeInterval(-Double(TrendRange.hour.rawValue))
        let oldCount = samples.prefix { $0.date < cutoff }.count
        let excess = max(oldCount, samples.count - Self.maximumCount)
        if excess > 0 { samples.removeFirst(excess) }
    }

    private func readings(in range: TrendRange) -> ArraySlice<Sample> {
        guard let latest = samples.last else { return [] }
        let cutoff = latest.date.addingTimeInterval(-Double(range.rawValue))
        return samples.drop { $0.date < cutoff }
    }

    /// Only timestamps and finite numeric readings. Preserve missing channels as empty cells.
    func csv(in range: TrendRange) -> Data? {
        let readings = readings(in: range)
        guard !readings.isEmpty else { return nil }
        let format = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        var output = "timestamp_utc,temperature_c,fan_rpm,battery_percent\r\n"
        for reading in readings {
            let fields = [
                reading.date.formatted(format),
                reading.temperature.map { String($0) } ?? "",
                reading.fan.map { String(format: "%.0f", $0) } ?? "",
                reading.battery.map { String($0) } ?? ""
            ]
            output += fields.joined(separator: ",") + "\r\n"
        }
        return Data(output.utf8)
    }

    func trend(for metric: HardwareMetric, range: TrendRange) -> Trend? {
        let readings = readings(in: range)
        guard let latest = readings.last else { return nil }
        var segment = 0
        var needsBreak = true
        var points = [TrendPoint]()
        points.reserveCapacity(readings.count)
        var low = Double.infinity
        var high = -Double.infinity
        var total = 0.0
        for sample in readings {
            guard let value = sample.value(for: metric) else {
                needsBreak = true
                continue
            }
            if sample.startsSegment || needsBreak { segment += 1 }
            needsBreak = false
            low = min(low, value)
            high = max(high, value)
            total += value
            points.append(TrendPoint(date: sample.date, value: value, segment: segment))
        }
        guard let first = points.first else { return nil }
        // Use the available history while the first few minutes are still accumulating.
        let start = min(first.date, latest.date.addingTimeInterval(-60))
        return Trend(points: points, dates: start...latest.date, current: latest.value(for: metric),
                     low: low, high: high, average: total / Double(points.count))
    }
}
