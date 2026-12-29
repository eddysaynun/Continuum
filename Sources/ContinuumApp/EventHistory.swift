import ContinuumCore
import SwiftUI

struct NotificationOptions: View {
    @ObservedObject var notices: EventNotifications

    var body: some View {
        Toggle("自动结束或触发保护时通知", isOn: Binding(
            get: { notices.enabled }, set: { notices.setEnabled($0) }
        ))
        .disabled(notices.requesting)
        if notices.enabled {
            Toggle("限时任务结束前 5 分钟提醒", isOn: Binding(
                get: { notices.remindBeforeEnd }, set: { notices.setRemindBeforeEnd($0) }
            ))
        }
        if let problem = notices.problem {
            Text(problem).font(.callout).foregroundStyle(Ink.caution)
        }
    }
}

struct EventHistory: View {
    @ObservedObject var model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        if let events = model.snapshot.events {
            if events.isEmpty {
                ContentUnavailableView {
                    Label("暂无运行记录", systemImage: "clock.arrow.circlepath").foregroundStyle(.primary)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                        if index == 0 || !Calendar.current.isDate(event.date, inSameDayAs: events[index - 1].date) {
                            HStack {
                                Text(event.date, format: .dateTime.year().month(.wide).day().weekday(.wide))
                                    .font(.headline)
                                    .accessibilityAddTraits(.isHeader)
                                Spacer()
                                if index == 0 { clearButton }
                            }
                            .padding(.top, index == 0 ? 0 : 16)
                            .padding(.bottom, 6)
                        } else {
                            Divider().padding(.leading, 42)
                        }
                        EventRow(event: event)
                            .padding(.vertical, 11)
                    }
                }
            }
        } else {
            ContentUnavailableView(localized(model.snapshot.helperConnected ? "请更新保护服务以查看记录" : "无法读取运行记录"),
                                   systemImage: "clock.badge.exclamationmark")
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private var clearButton: some View {
        Button("清空…") { confirmingClear = true }
            .disabled(!model.canConfigure || model.snapshot.safetyReason != nil ||
                      model.snapshot.sleepRecoveryPending == true)
            .onChange(of: model.snapshot.controlRevision) { _, _ in confirmingClear = false }
            .confirmationDialog("清空这台 Mac 的所有运行记录？", isPresented: $confirmingClear, titleVisibility: .visible) {
                Button("清空记录", role: .destructive, action: model.clearEvents)
                Button("取消", role: .cancel) {}
            }
    }
}

private struct EventRow: View {
    let event: ProtectionEvent

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.10), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(title).fontWeight(.medium)
                    Spacer(minLength: 0)
                    Text(event.date, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                        .fixedSize()
                }
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(detail).fixedSize()
                        Spacer(minLength: 12)
                        Text(measurements).monospacedDigit().fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(detail)
                        if !measurements.isEmpty { Text(measurements).monospacedDigit() }
                    }
                }
                .font(.callout)
                .foregroundStyle(Ink.detail)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch event.kind {
        case .started: return localized("开启合盖模式")
        case .ended(let reason): return reason.title
        case .protection(let reason): return reason.title(reserve: event.batteryReserve)
        }
    }

    private var detail: String {
        switch event.kind {
        case .started(let policy):
            return policy.duration.title + " · " + localized(policy.requiresAC ? "仅接电" : "允许使用电池")
        case .ended:
            return event.elapsedSeconds.map { localized("运行 %@", durationLabel(seconds: $0)) } ?? localized("合盖模式已结束")
        case .protection:
            let status = localized(event.recoveredAt == nil ? "休眠恢复中" : "已恢复系统休眠")
            return event.elapsedSeconds.map { localized("运行 %@", durationLabel(seconds: $0)) + " · " + status } ?? status
        }
    }

    private var measurements: String {
        var parts = [String]()
        if let percent = event.batteryPercent { parts.append(String(format: "%.0f%%", percent)) }
        if let temperature = event.hottestTemperature {
            var temperatureText = String(format: "%.1f°C", temperature)
            if case .protection(.overTemperature) = event.kind {
                temperatureText += localized("（阈值 %.0f°C）", event.thermalLimit)
            }
            parts.append(temperatureText)
        }
        return parts.joined(separator: "  ·  ")
    }

    private var symbol: String {
        switch event.kind {
        case .started: return "play.fill"
        case .ended(.timeLimit): return "timer"
        case .ended(.powerUnavailable), .ended(.unplugged): return "powerplug"
        case .ended: return "stop.fill"
        case .protection: return "shield.lefthalf.filled"
        }
    }

    private var tint: Color {
        switch event.kind {
        case .started: return Ink.temperature
        case .ended: return Ink.detail
        case .protection: return event.recoveredAt == nil ? Ink.danger : Ink.caution
        }
    }
}
