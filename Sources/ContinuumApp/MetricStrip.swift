import ContinuumCore
import SwiftUI

extension HardwareMetric {
    var color: Color {
        switch self {
        case .temperature: return Ink.temperature
        case .fan: return Ink.fan
        case .battery: return Ink.battery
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

    func warning(_ snapshot: RuntimeSnapshot) -> String? {
        switch self {
        case .temperature where snapshot.tooHot:
            return SafetyReason.overTemperature.title(reserve: nil)
        case .battery where snapshot.batteryTooLow:
            return SafetyReason.lowBattery.title(reserve: snapshot.batteryReserve)
        default: return nil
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
    var compact = false
    let showTrend: (HardwareMetric) -> Void

    var body: some View {
        HStack(spacing: compact ? 8 : 12) {
            ForEach(HardwareMetric.allCases, id: \.self) { metric in
                if metric != .temperature { Divider() }
                Button { showTrend(metric) } label: {
                    HStack(spacing: 6) {
                        reading(metric)
                        if !compact {
                            Spacer(minLength: 0)
                            if let trend = model.history.trend(for: metric, range: .quarterHour),
                               trend.current != nil, trend.points.count >= 2 {
                                ViewThatFits(in: .horizontal) {
                                    Sparkline(trend: trend, color: metric.color)
                                        .frame(minWidth: 56, maxWidth: 84, minHeight: 34, maxHeight: 34)
                                    Color.clear.frame(width: 0, height: 0)
                                }
                            }
                            chevron
                        }
                    }
                    .padding(.horizontal, compact ? 0 : 6)
                    .padding(.vertical, compact ? 0 : 7)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ReadingStyle())
                .help(localized("查看%@趋势", metric.title))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(Ink.detail)
            .accessibilityHidden(true)
    }

    private func reading(_ metric: HardwareMetric) -> some View {
        let onAC = model.snapshot.onACPower == true
        let title = metric == .battery && onAC ? localized("电量 · 接电") : metric.title
        let warning = metric.warning(model.snapshot)
        let value = metric.reading(model.snapshot)
        let spoken = value == "—" ? localized("无读数") : value
        return VStack(alignment: compact ? .center : .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: warning != nil ? "exclamationmark.triangle.fill" : metric.symbol(model.snapshot))
                    .foregroundStyle(warning != nil ? Ink.danger : metric.color)
                Text(title).foregroundStyle(Ink.detail)
                if compact { chevron }
            }
            .font(compact ? .caption : .callout)
            Text(value)
                .font(.system(compact ? .headline : .title2, design: .rounded, weight: .semibold).monospacedDigit())
                .foregroundStyle(warning != nil ? Ink.danger : Color.primary)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue([spoken, warning].compactMap { $0 }.joined(separator: ", "))
    }
}

private struct ReadingStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : hovered ? 0.06 : 0),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onHover { hovered = $0 }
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
