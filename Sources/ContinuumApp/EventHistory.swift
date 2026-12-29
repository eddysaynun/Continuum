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
            Text(problem).font(.callout).foregroundStyle(.orange)
        }
    }
}

struct EventHistory: View {
    @ObservedObject var model: AppModel
    @State private var confirmingClear = false

    var body: some View {
        if let events = model.snapshot.events {
            if events.isEmpty {
                ContentUnavailableView("暂无运行记录", systemImage: "clock")
                    .frame(minHeight: 200)
            } else {
                Panel {
                    HStack {
                        Label("本机运行记录", systemImage: "clock.arrow.circlepath")
                            .fontWeight(.medium)
                        Spacer()
                        Button("清空…") { confirmingClear = true }
                            .disabled(!model.canConfigure || model.snapshot.safetyReason != nil ||
                                      model.snapshot.sleepRecoveryPending == true)
                            .onChange(of: model.snapshot.controlRevision) { _, _ in confirmingClear = false }
                            .confirmationDialog("清空这台 Mac 的所有运行记录？", isPresented: $confirmingClear, titleVisibility: .visible) {
                                Button("清空记录", role: .destructive, action: model.clearEvents)
                                Button("取消", role: .cancel) {}
                            }
                    }
                    ForEach(events) { event in
                        Divider()
                        EventRow(event: event)
                    }
                }
            }
        } else {
            ContentUnavailableView(localized(model.snapshot.helperConnected ? "请更新保护服务以查看记录" : "无法读取运行记录"),
                                   systemImage: "clock.badge.exclamationmark")
                .frame(minHeight: 200)
        }
    }
}

private struct EventRow: View {
    let event: ProtectionEvent

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.10), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Text(measurements)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(event.date, format: .dateTime.month(.twoDigits).day(.twoDigits).hour().minute().second())
                .monospacedDigit()
                .frame(minWidth: 136, alignment: .trailing)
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
        case .started: return .accentColor
        case .ended: return .secondary
        case .protection: return event.recoveredAt == nil ? .red : .orange
        }
    }
}
