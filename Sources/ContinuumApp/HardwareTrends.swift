import Charts
import ContinuumCore
import SwiftUI
import UniformTypeIdentifiers

struct HardwareTrends: View {
    @ObservedObject var model: AppModel
    @Binding var metric: HardwareMetric
    @Binding var range: TrendRange
    var height: CGFloat = 196

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    metricPicker.pickerStyle(.segmented).fixedSize()
                    metricPicker.pickerStyle(.menu).fixedSize()
                }
                Spacer(minLength: 0)
                Picker("时间范围", selection: $range) {
                    Text("近 15 分钟").tag(TrendRange.quarterHour)
                    Text("近 1 小时").tag(TrendRange.hour)
                }
                .pickerStyle(.menu)
                .fixedSize()
                TrendDataControls(model: model, range: range)
            }
            .labelsHidden()

            if let trend = model.history.trend(for: metric, range: range) {
                TrendChart(trend: trend, metric: metric, connected: model.snapshot.helperConnected,
                           threshold: threshold, height: height)
                    .id(metric.rawValue + String(range.rawValue))
            } else {
                ContentUnavailableView {
                    Label(localized("暂无%@数据", metric.title), systemImage: "chart.xyaxis.line")
                        .foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, minHeight: height + 56)
            }
        }
    }

    private var metricPicker: some View {
        Picker("指标", selection: $metric) {
            ForEach(HardwareMetric.allCases, id: \.self) { metric in
                Text(metric.title).tag(metric)
            }
        }
    }

    private var threshold: Double? {
        switch metric {
        case .temperature: return model.snapshot.thermalLimit
        case .battery: return Double(model.snapshot.batteryLimit)
        case .fan: return nil
        }
    }
}

private struct TrendFile: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { $0.data }
    }
}

private struct TrendDataControls: View {
    @ObservedObject var model: AppModel
    let range: TrendRange
    @State private var file: TrendFile?
    @State private var exporting = false
    @State private var exportFailed = false
    @State private var confirmingClear = false

    var body: some View {
        HStack(spacing: 8) {
            Button("导出 CSV…", systemImage: "square.and.arrow.up") {
                // Freeze the selected interval before presenting the system save panel.
                guard let data = model.history.csv(in: range) else { return }
                file = TrendFile(data: data)
                exporting = true
            }
            .labelStyle(.iconOnly)
            .help("导出此时段的温度、风扇转速和电量")
            .fileExporter(isPresented: $exporting, item: file, contentTypes: [.commaSeparatedText],
                          defaultFilename: "Continuum-\(range.rawValue / 60)min") { result in
                file = nil
                if case .failure = result { exportFailed = true }
            } onCancellation: {
                file = nil
            }
            .alert("未能导出趋势，请检查保存位置后重试。", isPresented: $exportFailed) {
                Button("好", role: .cancel) {}
            }
            Button("清空趋势…", systemImage: "trash") { confirmingClear = true }
                .labelStyle(.iconOnly)
                .help("清空所有趋势")
                .confirmationDialog("清空本次打开应用以来的所有趋势？", isPresented: $confirmingClear,
                                    titleVisibility: .visible) {
                    Button("清空趋势", role: .destructive, action: model.clearTrends)
                    Button("取消", role: .cancel) {}
                }
        }
        .disabled(model.history.isEmpty || exporting)
    }
}

/// Selection is tied to an actual timestamp, so polling can't move a pinned reading.
enum TrendCursor: Equatable {
    case live
    case hovering(Date)
    case pinned(Date)

    var date: Date? {
        switch self {
        case .live: nil
        case .hovering(let date), .pinned(let date): date
        }
    }

    var isPinned: Bool {
        if case .pinned = self { return true }
        return false
    }

    mutating func preview(_ date: Date?) {
        guard !isPinned, date != self.date else { return }
        self = date.map(Self.hovering) ?? .live
    }

    mutating func select(_ date: Date?) {
        guard let date, self != .pinned(date) else { self = .live; return }
        self = .pinned(date)
    }

    mutating func move(in trend: Trend, forward: Bool) {
        if let point = trend.adjacent(to: date, forward: forward) { self = .pinned(point.date) }
    }
}

struct TrendChart: View {
    let trend: Trend
    let metric: HardwareMetric
    let connected: Bool
    let threshold: Double?
    let height: CGFloat
    @State var cursor = TrendCursor.live
    @FocusState private var focused: Bool

    private var color: Color { metric.color }

    private var yDomain: ClosedRange<Double> {
        switch metric {
        case .battery: return 0...100
        case .fan: return 0...max(500, ceil(trend.high / 500 + 0.2) * 500)
        case .temperature:
            let low = min(trend.low, threshold ?? trend.low)
            let high = max(trend.high, threshold ?? trend.high)
            return max(0, floor(low / 5 - 0.5) * 5)...(ceil(high / 5 + 0.5) * 5)
        }
    }

    var body: some View {
        let selection = trend.point(at: cursor.date)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                if let selection {
                    Text(selection.date, format: .dateTime.hour().minute().second())
                } else {
                    Text(localized(connected ? "当前" : "最后采样"))
                }
                Text(metric.format(selection?.value ?? trend.current))
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .foregroundStyle(color)
            }
            .frame(minWidth: 112, alignment: .leading)
            .accessibilityElement(children: .combine)
            statistic("最低", trend.low)
            statistic("平均", trend.average)
            statistic("最高", trend.high)
            Spacer(minLength: 0)
            if cursor.isPinned {
                Button("返回实时", systemImage: "arrow.uturn.backward") { cursor = .live }
                    .labelStyle(.iconOnly)
                    .help("取消选中读数（Esc）")
            }
            if let threshold {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 6) {
                        Line().stroke(Ink.caution, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                            .frame(width: 20, height: 2)
                        Text("保护阈值")
                    }
                    Text(metric.format(threshold)).fontWeight(.medium).foregroundStyle(Ink.caution)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(.callout)
        .foregroundStyle(Ink.detail)
        .monospacedDigit()
        chart(selection: selection)
            .frame(height: height)
            .chartYScale(domain: yDomain)
            .chartXScale(domain: trend.dates)
            .chartLegend(.hidden)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                    AxisGridLine()
                    if trend.dates.upperBound.timeIntervalSince(trend.dates.lowerBound) < 240 {
                        AxisValueLabel(format: .dateTime.hour().minute().second())
                            .foregroundStyle(Ink.detail)
                    } else {
                        AxisValueLabel(format: .dateTime.hour().minute())
                            .foregroundStyle(Ink.detail)
                    }
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) {
                    AxisGridLine()
                    AxisValueLabel().foregroundStyle(Ink.detail)
                }
            }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Color.clear.contentShape(Rectangle())
                        .onContinuousHover { phase in
                            guard !cursor.isPinned else { return }
                            guard case .active(let location) = phase else { cursor.preview(nil); return }
                            cursor.preview(reading(at: location, proxy: proxy, geometry: geometry))
                        }
                        .onTapGesture { location in
                            cursor.select(reading(at: location, proxy: proxy, geometry: geometry))
                            if cursor.isPinned { focused = true }
                        }
                        // The first click may also bring this read-only chart to the front.
                        .allowsWindowActivationEvents()
                        .accessibilityHidden(true)
                }
            }
            .focusable()
            .focused($focused)
            .onKeyPress(.leftArrow) { cursor.move(in: trend, forward: false); return .handled }
            .onKeyPress(.rightArrow) { cursor.move(in: trend, forward: true); return .handled }
            .onKeyPress(.escape) {
                guard cursor.isPinned else { return .ignored }
                cursor = .live
                return .handled
            }
            .onChange(of: trend.points.first?.date) { _, _ in
                if cursor.date != nil, trend.point(at: cursor.date) == nil { cursor = .live }
            }
            .accessibilityLabel(localized("%@变化", metric.title))
            .accessibilityValue(readout(selection))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: cursor.move(in: trend, forward: true)
                case .decrement: cursor.move(in: trend, forward: false)
                @unknown default: break
                }
            }
            .help("点按固定读数，按左右方向键逐点查看")
    }

    private func readout(_ selection: TrendPoint?) -> String {
        guard let selection else {
            return trend.current == nil ? localized("无读数") : metric.format(trend.current)
        }
        return selection.date.formatted(.dateTime.hour().minute().second()) + ", " + metric.format(selection.value)
    }

    private func reading(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
        guard let anchor = proxy.plotFrame, geometry[anchor].contains(location) else { return nil }
        let date = proxy.value(atX: location.x - geometry[anchor].minX, as: Date.self)
        return trend.point(near: date)?.date
    }

    private func statistic(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(localized(label))
            Text(metric.format(value)).fontWeight(.medium).foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
    }

    private func chart(selection: TrendPoint?) -> some View {
        let baseline = yDomain.lowerBound
        return Chart {
            AreaPlot(trend.points, x: .value("时间", \.date),
                     yStart: .value("基线", baseline), yEnd: .value(metric.title, \.value),
                     series: .value("区段", \.segment))
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.20), color.opacity(0.01)],
                                                 startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            LinePlot(trend.points, x: .value("时间", \.date), y: .value(metric.title, \.value),
                     series: .value("区段", \.segment))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            if let threshold {
                RuleMark(y: .value("保护阈值", threshold))
                    .foregroundStyle(Ink.caution)
                    .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [5, 3]))
            }
            if let selection {
                RuleMark(x: .value("时间", selection.date))
                    .foregroundStyle(.secondary)
            }
            if let point = selection ?? trend.points.last {
                PointMark(x: .value("时间", point.date), y: .value(metric.title, point.value))
                    .symbolSize(45)
                    .foregroundStyle(color)
            }
        }
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
