import ContinuumCore
import Foundation

enum HardwareMetric: String, CaseIterable {
    case temperature = "温度"
    case fan = "风扇"
    case battery = "电量"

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

    func point(near date: Date?) -> TrendPoint? {
        guard let date else { return nil }
        let next = points.firstIndex { $0.date >= date } ?? points.endIndex
        let neighbors = points[max(0, next - 1)..<min(points.endIndex, next + 1)]
        let spansGap = neighbors.first?.segment != neighbors.last?.segment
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
    private static let maximumCount = TrendRange.hour.rawValue / 3 + 1

    mutating func interrupt() { interrupted = true }

    mutating func append(_ snapshot: RuntimeSnapshot) {
        guard snapshot.helperConnected, let date = snapshot.sampledAt else { return }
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

    func trend(for metric: HardwareMetric, range: TrendRange) -> Trend? {
        guard let latest = samples.last else { return nil }
        let cutoff = latest.date.addingTimeInterval(-Double(range.rawValue))
        var segment = 0
        var needsBreak = true
        var points = [TrendPoint]()
        for sample in samples where sample.date >= cutoff {
            guard let value = sample.value(for: metric) else {
                needsBreak = true
                continue
            }
            if sample.startsSegment || needsBreak { segment += 1 }
            needsBreak = false
            points.append(TrendPoint(date: sample.date, value: value, segment: segment))
        }
        guard let first = points.first else { return nil }
        let values = points.map(\.value)
        // Use the available history while the first few minutes are still accumulating.
        let start = min(first.date, latest.date.addingTimeInterval(-60))
        return Trend(points: points, dates: start...latest.date, current: latest.value(for: metric),
                     low: values.min()!, high: values.max()!, average: values.reduce(0, +) / Double(points.count))
    }
}
