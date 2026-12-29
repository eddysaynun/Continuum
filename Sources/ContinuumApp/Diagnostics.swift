import AppKit
import ContinuumCore
import SwiftUI

/// Build a short report from an allowlist. Never include unfiltered errors,
/// the machine's identity, sensor values, logs, paths, or previous sessions.
struct DiagnosticReport {
    struct Row: Identifiable {
        let title: String
        let value: String
        var id: String { title }
        let attention: Bool
        init(_ title: String, _ value: String, attention: Bool = false) {
            self.attention = attention
            self.title = localized(title)
            self.value = localized(value)
        }
    }

    let rows: [Row]
    var text: String { rows.map { "\($0.title)  \($0.value)" }.joined(separator: "\n") }

    init(snapshot: RuntimeSnapshot, issue: ConnectionIssue?) {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        let os = ProcessInfo.processInfo.operatingSystemVersion
        var result = [
            Row("Continuum", version.map { "\($0) (\(build ?? "—"))" } ?? "开发构建"),
            Row("macOS", "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
            Row("保护服务", snapshot.helperConnected ? "已连接" : issue?.rawValue ?? "等待连接",
                attention: !snapshot.helperConnected && issue != nil)
        ]
        guard snapshot.helperConnected else {
            result.append(Row("系统休眠", "未确认", attention: true))
            rows = result
            return
        }
        let sleep: String
        if snapshot.sleepRecoveryPending == true {
            sleep = "恢复中"
        } else if snapshot.sleepBlockedExternally {
            sleep = "仍被其他设置阻止"
        } else if let observed = snapshot.sleepObservation {
            sleep = observed.disabled ? "已禁止" : "已允许"
        } else {
            sleep = "未确认"
        }
        result.append(Row("系统休眠", sleep, attention: snapshot.sleepRecoveryPending == true ||
                          snapshot.sleepBlockedExternally || snapshot.sleepCheckFailed == true))
        result.append(Row("合盖模式", snapshot.keepAwakeEnabled ? "已开启" : "已关闭"))
        result.append(Row("电量传感器", snapshot.batteryPercent == nil ? "无读数" : "可用",
                          attention: snapshot.batteryPercent == nil))
        result.append(Row("温度传感器", snapshot.hottestTemperature == nil ? "无读数" : "可用",
                          attention: snapshot.hottestTemperature == nil))
        result.append(Row("风扇转速", snapshot.fanRPM == nil ? "无读数" : "可用"))
        if snapshot.stateSaveFailed == true { result.append(Row("状态保存", "正在重试", attention: true)) }
        if snapshot.safetyReason != nil { result.append(Row("保护事件", "待确认", attention: true)) }
        rows = result
    }
}

struct DiagnosticsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var copied = false

    var body: some View {
        let report = DiagnosticReport(snapshot: model.snapshot, issue: model.connectionIssue)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("运行诊断").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(localized(model.snapshot.helperConnected ? "重新检查" : "重连")) {
                    copied = false
                    model.inspectStatus()
                }
                .disabled(model.commandPending)
            }
            // A sheet can stay at its original height when a reconnect adds rows.
            // Keep the actions outside the scrollable area at every window size.
            ViewThatFits(in: .vertical) {
                readings(report)
                readings(report, spacing: 2).font(.callout)
                ScrollView {
                    readings(report)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .padding(10)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if !model.snapshot.helperConnected {
                Text("请保持屏幕打开。若重连失败，请使用完整安装包重新安装应用和保护服务。")
                    .foregroundStyle(Ink.detail)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let observation = model.snapshot.sleepObservation {
                HStack {
                    Text("上次检查系统休眠")
                    Text(observation.checkedAt, format: .dateTime.hour().minute().second())
                }
                .font(.caption).foregroundStyle(Ink.detail)
            }
            HStack {
                Button(localized(copied ? "已复制" : "复制诊断信息")) {
                    let clipboard = NSPasteboard.general
                    clipboard.clearContents()
                    copied = clipboard.setString(report.text, forType: .string)
                }
                .disabled(model.commandPending)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 392)
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(Color(nsColor: .windowBackgroundColor))
        .onExitCommand { dismiss() }
        .onAppear {
            if model.canConfigure { model.inspectStatus() }
        }
        .onChange(of: model.snapshot.helperConnected) { _, connected in
            if connected { model.inspectStatus() }
        }
        .onChange(of: report.text) { _, _ in copied = false }
    }

    private func readings(_ report: DiagnosticReport, spacing: CGFloat = 6) -> some View {
        VStack(spacing: spacing) {
            ForEach(report.rows) { row in
                HStack {
                    Text(row.title).foregroundStyle(Ink.detail)
                    Spacer()
                    if row.attention {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Ink.caution)
                            .accessibilityHidden(true)
                    }
                    Text(row.value).monospacedDigit().foregroundStyle(row.attention ? Ink.caution : .primary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
