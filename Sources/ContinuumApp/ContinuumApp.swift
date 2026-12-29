import ContinuumCore
import AppKit
import SwiftUI

@main
struct ContinuumApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { ContinuumSettings(model: .shared) }
    }
}

private struct ContinuumSettings: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Form {
            Section("常规") {
                StartupOptions(model: model)
                NotificationOptions(notices: model.notices)
                LabeledContent("温度保护阈值") {
                    if model.snapshot.helperConnected {
                        ThermalSlider(model: model, showsValue: true)
                            .labelsHidden()
                    } else {
                        Text("保护服务未连接").foregroundStyle(.secondary)
                    }
                }
            }
            Section("软件更新") {
                UpdateOptions(updates: model.updates)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 405)
    }
}

struct MenuPopover: View {
    @ObservedObject var model: AppModel
    let showDetails: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            IdentityHeader(snapshot: model.snapshot) { EmptyView() }

            StatusBanners(model: model)

            HStack(spacing: 8) {
                MetricTile(title: "温度", value: temperatureText, icon: "thermometer.medium")
                MetricTile(title: "风扇", value: fanText, icon: "fan")
                MetricTile(title: "电源", value: powerText, icon: "bolt.fill")
            }

            LidModeCard(model: model)

            ThermaCard {
                HStack {
                    Label("温度保护", systemImage: "shield.checkered")
                        .font(.system(.body, weight: .medium))
                    Spacer()
                    Text("\(Int(model.snapshot.thermalLimit))°C")
                        .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
                }
                ThermalSlider(model: model)
            }

            Button { showDetails() } label: {
                Text("打开详情")
                    .frame(maxWidth: .infinity)
            }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .accessibilityHint("打开 Continuum 详情窗口")

            Divider()
            HStack {
                Spacer()
                Button("退出 Continuum", systemImage: "power") {
                    NSApplication.shared.terminate(nil)
                }
                .buttonStyle(.borderless)
                .accessibilityHint("退出菜单栏程序；保护服务继续执行已启用的安全策略")
            }
        }
        .padding(16)
        .frame(width: 400)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var temperatureText: String {
        model.snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—"
    }

    private var fanText: String {
        model.snapshot.fanRPM.map { "\($0) RPM" } ?? "—"
    }

    private var powerText: String {
        guard let onACPower = model.snapshot.onACPower else { return "—" }
        return onACPower ? "已连接" : "电池"
    }

}

enum DetailPage: String, CaseIterable {
    case overview = "概览"
    case events = "记录"
}

struct DetailWindow: View {
    @ObservedObject var model: AppModel
    @State var page: DetailPage = .overview

    var body: some View {
        VStack(spacing: 0) {
            IdentityHeader(snapshot: model.snapshot, detailed: true) {
                Picker("视图", selection: $page) {
                    ForEach(DetailPage.allCases, id: \.self) { page in
                        Text(page.rawValue).tag(page)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: CGFloat(DetailPage.allCases.count * 70))
                StartupMenu(model: model)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            ScrollView {
                VStack(spacing: 12) {
                    StatusBanners(model: model)
                    switch page {
                    case .overview:
                        HStack(alignment: .top, spacing: 12) {
                            HardwareStatusCard(snapshot: model.snapshot)
                            LidModeCard(model: model)
                        }
                        HStack(alignment: .top, spacing: 12) {
                            ThermalProtectionCard(model: model)
                            RuntimePolicyCard(snapshot: model.snapshot)
                        }
                    case .events:
                        EventHistory(model: model)
                    }
                }
                .padding(18)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct IdentityHeader<Trailing: View>: View {
    let snapshot: RuntimeSnapshot
    var detailed = false
    @ViewBuilder let trailing: Trailing

    init(
        snapshot: RuntimeSnapshot,
        detailed: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.snapshot = snapshot
        self.detailed = detailed
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "infinity")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Continuum").font(.system(.body, weight: .medium))
                HStack(spacing: 6) {
                    Circle()
                        .fill(snapshot.safetyReason != nil || snapshot.sleepRecoveryPending == true ? Color.orange : snapshot.helperConnected ? Color.green : Color.secondary)
                        .frame(width: 6, height: 6)
                    Text(statusText)
                        .lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            trailing
        }
    }

    private var statusText: String {
        guard snapshot.helperConnected else { return "保护服务未连接" }
        if snapshot.sleepRecoveryPending == true { return "休眠恢复中" }
        if snapshot.safetyReason != nil { return "保护事件待确认" }
        if snapshot.keepAwakeEnabled {
            guard detailed else { return "保护已启用" }
            let temperature = snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—"
            let fan = snapshot.fanRPM.map { "\($0.formatted()) RPM" } ?? "风扇不可用"
            return "保护中 · \(temperature) · \(fan)"
        }
        switch snapshot.lastSessionEnd {
        case .timeLimit: return "定时已结束"
        case .unplugged: return "已断开电源，盒盖模式已结束"
        case .powerUnavailable: return "无法确认供电，盒盖模式已结束"
        case .restart: return "重启后已结束盒盖模式"
        default: return "已就绪"
        }
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(.body, design: .rounded, weight: .medium).monospacedDigit())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55))
        }
    }
}

struct ThermaCard<Content: View>: View {
    @ViewBuilder let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .stroke(Color(nsColor: .separatorColor).opacity(0.55))
        }
    }
}

private struct ComponentTitle: View {
    let title: String
    let subtitle: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.system(.body, weight: .medium))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }
}

private struct ThermalSlider: View {
    @ObservedObject var model: AppModel
    var showsValue = false
    @State private var pendingLimit = 85.0

    var body: some View {
        HStack {
            Slider(value: $pendingLimit, in: 75...90, step: 1) { editing in
                if !editing { model.setThermalLimit(pendingLimit) }
            }
            .disabled(!model.canConfigure)
            .accessibilityLabel("温度保护阈值")
            .accessibilityValue("\(Int(pendingLimit)) 摄氏度")
            if showsValue {
                Text("\(Int(pendingLimit))°C").monospacedDigit()
            }
        }
        .onAppear { pendingLimit = model.snapshot.thermalLimit }
        .onChange(of: model.snapshot.thermalLimit) { _, value in pendingLimit = value }
    }
}

private struct HardwareStatusCard: View {
    let snapshot: RuntimeSnapshot

    var body: some View {
        ThermaCard {
            ComponentTitle(title: "实时状态", subtitle: "关键硬件只读监测", icon: "waveform.path.ecg")
            HStack(spacing: 8) {
                CompactMetric(
                    title: "风扇",
                    value: snapshot.fanRPM.map { "\($0.formatted()) RPM" } ?? "不可用",
                    icon: "fan"
                )
                CompactMetric(
                    title: "温度",
                    value: snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—",
                    icon: "thermometer.medium"
                )
                CompactMetric(title: "电源", value: powerText, icon: "bolt.fill")
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var powerText: String {
        guard let onACPower = snapshot.onACPower else { return "—" }
        if onACPower { return "已连接" }
        return snapshot.batteryPercent.map { "\($0)%" } ?? "电池"
    }
}

private struct CompactMetric: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ThermalProtectionCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ThermaCard {
            HStack(alignment: .top, spacing: 12) {
                ComponentTitle(
                    title: "过热保护",
                    subtitle: "达到阈值后恢复系统休眠",
                    icon: "shield.checkered"
                )
                Spacer()
                Text("\(Int(model.snapshot.thermalLimit))°C")
                    .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
            }
            ThermalSlider(model: model)
            Label("保护优先于防休眠策略", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct LidModeCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let snapshot = model.snapshot
        ThermaCard {
            HStack {
                Label("盒盖模式", systemImage: "laptopcomputer")
                    .font(.system(.body, weight: .medium))
                Spacer()
                if let message = model.startBlocker, snapshot.safetyReason == nil {
                    Text(message).font(.callout).foregroundStyle(.secondary)
                }
                Toggle("盒盖模式", isOn: Binding(
                    get: { model.snapshot.keepAwakeEnabled }, set: model.setKeepAwake
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!model.canToggleSession)
            }
            if let policy = snapshot.sessionPolicy {
                if snapshot.keepAwakeEnabled {
                    HStack {
                        Label(snapshot.timeLabel, systemImage: "timer")
                            .monospacedDigit()
                        Spacer()
                        if snapshot.canExtendSession == true {
                            Button("延长 30 分钟", action: model.extendSession)
                                .disabled(!model.canConfigure)
                        }
                    }
                    Label(policy.requiresAC ? "断开电源时结束" : "允许使用电池", systemImage: "powerplug")
                        .foregroundStyle(.secondary)
                } else {
                    Group {
                        Picker("运行时长", selection: Binding(
                            get: { policy.duration }, set: model.setDuration
                        )) {
                            ForEach(SessionDuration.allCases, id: \.self) { duration in
                                Text(duration.title).tag(duration)
                            }
                        }
                        .pickerStyle(.menu)
                        Toggle("仅接电时运行", isOn: Binding(
                            get: { policy.requiresAC }, set: model.setRequiresAC
                        ))
                        .toggleStyle(.checkbox)
                    }
                    .disabled(!model.canConfigure || snapshot.sleepRecoveryPending == true)
                }
            }
        }
    }
}

extension SessionDuration {
    var title: String {
        if self == .unlimited { return "不限时" }
        return rawValue < 60 ? "\(rawValue) 分钟" : "\(rawValue / 60) 小时"
    }
}

extension RuntimeSnapshot {
    var timeLabel: String {
        guard let seconds = remainingSeconds else { return "不限时" }
        if seconds == 0 { return "正在结束" }
        if seconds < 60 { return "剩余 \(seconds) 秒" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "剩余 \(minutes) 分钟" }
        let rest = minutes % 60
        return "剩余 \(minutes / 60) 小时" + (rest == 0 ? "" : " \(rest) 分钟")
    }
}

private struct RuntimePolicyCard: View {
    let snapshot: RuntimeSnapshot

    var body: some View {
        ThermaCard {
            Label("运行策略", systemImage: "gauge.with.dots.needle.50percent")
                .font(.system(.body, weight: .medium))
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow {
                    PolicyRow(title: "时长", value: snapshot.sessionPolicy?.duration.title ?? "—")
                    PolicyRow(title: "拔电后", value: snapshot.sessionPolicy?.requiresAC == true ? "结束" : "继续")
                }
                GridRow {
                    PolicyRow(title: "低于 20%", value: "允许休眠")
                    PolicyRow(title: "温度阈值", value: "\(Int(snapshot.thermalLimit))°C")
                }
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct PolicyRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct StartupOptions: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle("登录时启动", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
        Toggle("重启后恢复不限时的盒盖模式", isOn: Binding(
            get: { model.snapshot.restoreAfterReboot },
            set: model.setRestoreAfterReboot
        ))
        .disabled(!model.canConfigure)
    }
}

private struct UpdateOptions: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        if updates.waitingForSleep {
            Text("关闭盒盖模式后将继续更新")
        } else {
            Button("检查更新…", action: updates.check)
                .disabled(!updates.canCheck)
        }
        Toggle("自动更新", isOn: Binding(
            get: { updates.automaticUpdates },
            set: updates.setAutomaticUpdates
        ))
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           let releases = URL(string: "https://github.com/eddysaynun/Continuum/releases") {
            Link("版本记录（\(version) · \(build)）", destination: releases)
        }
    }
}

private struct StartupMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            StartupOptions(model: model)
            NotificationOptions(notices: model.notices)
            Divider()
            UpdateOptions(updates: model.updates)
            Divider()
            Button("退出 Continuum") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .frame(width: 30)
        .accessibilityLabel("更多设置")
    }
}

private struct StatusBanners: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.connectionFailed {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text("无法读取保护状态").font(.callout)
                Spacer()
                Button("重连") { model.refresh() }
            }
            .padding(11)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        }
        if model.snapshot.stateSaveFailed == true {
            Label("状态保存失败，正在重试", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange)
        }
        if model.snapshot.sleepRecoveryPending == true {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.red)
                Text("尚未确认休眠已恢复，请保持屏幕打开。").font(.callout)
                Spacer()
                Button("重试") { model.setKeepAwake(false) }.disabled(!model.canConfigure)
            }
            .padding(11)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        } else if let reason = model.snapshot.safetyReason {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                VStack(alignment: .leading, spacing: 2) {
                    Text("已为安全恢复系统休眠").fontWeight(.medium)
                    Text(SafetyReason(rawValue: reason)?.title ?? reason).font(.caption)
                }
                Spacer()
                Button("确认") { model.acknowledgeSafety() }.disabled(!model.canConfigure)
            }
            .padding(11)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        }

        if let error = model.errorMessage {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                Text(error).font(.caption).lineLimit(3)
                Spacer()
                Button { model.clearError() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("关闭错误提示")
            }
            .padding(11)
            .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}
