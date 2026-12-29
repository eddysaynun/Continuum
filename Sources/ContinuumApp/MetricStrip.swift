import ContinuumCore
import SwiftUI

extension HardwareMetric {
    var color: Color {
        switch self {
        case .temperature: return .blue
        case .fan: return .teal
        case .battery: return .green
        }
    }

    func symbol(_ snapshot: RuntimeSnapshot) -> String {
        switch self {
        case .temperature: return "thermometer.medium"
        case .fan: return "fan"
        case .battery:
            if snapshot.onACPower == true { return "bolt.fill" }
            guard let battery = snapshot.batteryPercent else { return "battery.0percent" }
            let level = Int((battery / 25).rounded()) * 25
            return "battery.\(level)percent"
        }
    }

    func warns(_ snapshot: RuntimeSnapshot) -> Bool {
        switch self {
        case .temperature: return (snapshot.hottestTemperature ?? 0) >= snapshot.thermalLimit
        case .battery: return (snapshot.batteryPercent ?? 100) < SafetyController.batteryLimit
        case .fan: return false
        }
    }

    func reading(_ snapshot: RuntimeSnapshot) -> String {
        switch self {
        case .temperature: return format(snapshot.hottestTemperature)
        case .fan: return format(snapshot.fanRPM.map(Double.init))
        case .battery: return format(snapshot.batteryPercent)
        }
    }
}

struct MetricStrip: View {
    @ObservedObject var model: AppModel
    var showTrend: ((HardwareMetric) -> Void)?

    var body: some View {
        HStack(spacing: showTrend == nil ? 8 : 12) {
            ForEach(HardwareMetric.allCases, id: \.self) { metric in
                if let showTrend {
                    Button { showTrend(metric) } label: {
                        Panel {
                            HStack(spacing: 8) {
                                reading(metric, compact: false)
                                Spacer(minLength: 0)
                                if let trend = model.history.trend(for: metric, range: .quarterHour),
                                   trend.current != nil, trend.points.count >= 2 {
                                    Sparkline(trend: trend, color: metric.color)
                                        .frame(maxWidth: 88, idealHeight: 36, maxHeight: 36)
                                }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .help("查看\(metric.rawValue)趋势")
                } else {
                    Panel(inset: 10) { reading(metric, compact: true) }
                }
            }
        }
    }

    private func reading(_ metric: HardwareMetric, compact: Bool) -> some View {
        let onAC = model.snapshot.onACPower == true
        let title = metric == .battery && onAC ? "电量 · 接电" : metric.rawValue
        let warning = metric.warns(model.snapshot)
        return VStack(alignment: .leading, spacing: compact ? 5 : 9) {
            HStack(spacing: 5) {
                Image(systemName: metric.symbol(model.snapshot))
                    .foregroundStyle(warning ? .red : metric.color)
                Text(title).foregroundStyle(.secondary)
            }
            .font(compact ? .caption : .callout)
            Text(metric.reading(model.snapshot))
                .font(.system(compact ? .body : .title2, design: .rounded, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(warning ? Color.red : Color.primary)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }
}

private struct Sparkline: View {
    let trend: Trend
    let color: Color

    var body: some View {
        Canvas { context, size in
            let interval = trend.dates.upperBound.timeIntervalSince(trend.dates.lowerBound)
            let span = max(trend.high - trend.low, 1)
            var path = Path()
            var previous = 0
            for point in trend.points {
                let x = point.date.timeIntervalSince(trend.dates.lowerBound) / interval
                let y = 0.5 - (point.value - (trend.high + trend.low) / 2) / span
                let position = CGPoint(x: x * size.width, y: 2 + y * (size.height - 4))
                if previous != point.segment { path.move(to: position) } else { path.addLine(to: position) }
                previous = point.segment
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
