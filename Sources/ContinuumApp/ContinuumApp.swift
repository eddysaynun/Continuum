import ContinuumCore
import AppKit
import SwiftUI

struct ContinuumSettings: View {
    @ObservedObject var model: AppModel
    @ObservedObject private var notices: EventNotifications

    init(model: AppModel) {
        self.model = model
        self.notices = model.notices
    }

    var body: some View {
        Form {
            Section("常规") {
                StartupOptions(model: model)
                Picker("菜单栏显示", selection: Binding(get: { model.menuDisplay }, set: { model.setMenuDisplay($0) })) {
                    ForEach(MenuBarDisplay.allCases, id: \.self) { display in
                        Text(display.title).tag(display)
                    }
                }
                NotificationOptions(notices: notices)
                if model.snapshot.helperConnected, model.snapshot.batteryReserve != nil {
                    LabeledContent("电量保护阈值") { BatteryReservePicker(model: model) }
                }
                LabeledContent("温度保护阈值") {
                    if model.snapshot.helperConnected {
                        ThermalSlider(model: model)
                            .labelsHidden()
                    } else {
                        Text("保护服务未连接").foregroundStyle(.secondary)
                    }
                }
            }
            if let error = model.errorMessage {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
            Section("软件更新") {
                UpdateOptions(updates: model.updates)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: notices.enabled ? 510 : 470)
    }
}

private struct StartupOptions: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Toggle("登录时启动", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
        Toggle("重启后恢复不限时任务", isOn: Binding(
            get: { model.snapshot.restoreAfterReboot },
            set: { model.setRestoreAfterReboot($0) }
        ))
        .disabled(!model.canConfigure)
    }
}

private struct UpdateOptions: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        if updates.waitingForSleep {
            Text("确认系统允许休眠后继续更新")
        } else {
            Button("检查更新…", action: updates.check)
                .disabled(!updates.canCheck)
        }
        Toggle("自动更新", isOn: Binding(
            get: { updates.automaticUpdates },
            set: { updates.setAutomaticUpdates($0) }
        ))
        if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           let releases = URL(string: "https://github.com/eddysaynun/Continuum/releases") {
            Link(localized("版本记录（%@）", version), destination: releases)
        }
    }
}

private struct StartupMenu: View {
    @ObservedObject var model: AppModel
    let diagnose: () -> Void

    var body: some View {
        Menu {
            SettingsLink { Label("设置…", systemImage: "gearshape") }
            Button("运行诊断…", systemImage: "stethoscope", action: diagnose)
            StartupOptions(model: model)
            Divider()
            UpdateOptions(updates: model.updates)
            Divider()
            Button("退出 Continuum", action: model.requestUserQuit)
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
                Text("暂时无法验证休眠状态，请保持屏幕打开。").font(.callout)
                Spacer()
                Button("重连", action: model.reconnect)
            }
            .padding(11)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        }
        if model.snapshot.stateSaveFailed == true {
            Label("状态保存失败，正在重试", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(.orange)
        }
        if model.snapshot.helperConnected && model.snapshot.sleepRecoveryPending == true {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill").foregroundStyle(.red)
                Text("尚未确认休眠已恢复，请保持屏幕打开。").font(.callout)
                Spacer()
                Button("重试") { model.setKeepAwake(false) }.disabled(!model.canConfigure)
            }
            .padding(11)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        } else if model.snapshot.sleepBlockedExternally || model.snapshot.sleepCheckFailed == true {
            HStack(spacing: 10) {
                Image(systemName: "moon.zzz").foregroundStyle(.orange)
                Text(localized(model.snapshot.sleepBlockedExternally
                     ? "合盖已关，其他设置仍在阻止系统休眠。"
                     : "休眠状态未确认，请保持屏幕打开。")).font(.callout)
                Spacer()
                Button("复查", action: model.inspectStatus).disabled(!model.canConfigure)
            }
            .padding(11)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        } else if let reason = model.snapshot.safetyReason {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                VStack(alignment: .leading, spacing: 2) {
                    Text("已恢复系统休眠").fontWeight(.medium)
                    Text(SafetyReason(rawValue: reason)?.title(reserve: model.snapshot.events?.first?.batteryReserve) ?? reason)
                        .font(.caption)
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

struct MenuPopover: View {
    @ObservedObject var model: AppModel
    let showDetails: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            IdentityHeader(snapshot: model.snapshot) {
                if model.canStartTimed {
                    Menu("临时运行") {
                        ForEach(SessionDuration.quickChoices, id: \.self) { choice in
                            Button(choice.title) { model.startTimed(choice) }
                        }
                    }
                    .fixedSize()
                }
            }
            StatusBanners(model: model)
            if model.snapshot.helperConnected {
                MetricStrip(model: model)
                LidModeCard(model: model)
                Panel {
                    HStack(spacing: 12) {
                        Label("温度保护", systemImage: "shield.lefthalf.filled")
                        ThermalSlider(model: model)
                    }
                }
            }
            HStack {
                Button("退出 Continuum", systemImage: "power", action: model.requestUserQuit)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("打开详情", action: showDetails)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
            }
        }
        .padding(16)
        .frame(width: 400)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

enum DetailPage: String, CaseIterable {
    case overview = "概览"
    case trends = "趋势"
    case events = "记录"
}

struct DetailSelection {
    var page: DetailPage = .overview
    var metric: HardwareMetric = .temperature
    var range: TrendRange = .quarterHour

    mutating func showTrend(_ selected: HardwareMetric) {
        metric = selected
        page = .trends
    }
}

struct DetailWindow: View {
    @ObservedObject var model: AppModel
    @State var selection = DetailSelection()
    @State private var showDiagnostics = false

    var body: some View {
        VStack(spacing: 0) {
            IdentityHeader(snapshot: model.snapshot) {
                Picker("视图", selection: $selection.page) {
                    ForEach(DetailPage.allCases, id: \.self) { page in
                        Text(localized(page.rawValue)).tag(page)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                StartupMenu(model: model) { showDiagnostics = true }
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            GeometryReader { geometry in
                let emptyHistory = selection.page == .events && model.snapshot.events?.isEmpty == true
                ScrollView {
                    VStack(spacing: 12) {
                        StatusBanners(model: model)
                        switch selection.page {
                        case .overview:
                            overview
                        case .trends:
                            HardwareTrends(model: model, metric: $selection.metric, range: $selection.range,
                                           height: max(144, geometry.size.height - 155))
                        case .events:
                            EventHistory(model: model)
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height,
                           alignment: emptyHistory ? .center : .top)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $showDiagnostics) {
            DiagnosticsView(model: model).presentationSizing(.fitted)
        }
    }

    @ViewBuilder private var overview: some View {
        if model.snapshot.helperConnected {
            MetricStrip(model: model) { selection.showTrend($0) }
            HStack(alignment: .top, spacing: 12) {
                LidModeCard(model: model, expanded: true)
                ProtectionCard(model: model)
            }
        } else if model.connectionFailed {
            ContentUnavailableView {
                Label("保护服务未连接", systemImage: "bolt.slash")
            } actions: {
                Button("运行诊断…") { showDiagnostics = true }
            }
            .frame(minHeight: 178)
        } else {
            ProgressView("正在连接保护服务").frame(maxWidth: .infinity, minHeight: 200)
        }
    }
}

private struct IdentityHeader<Trailing: View>: View {
    let snapshot: RuntimeSnapshot
    @ViewBuilder let trailing: Trailing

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
                        .fill(snapshot.needsAttention ? Color.orange : snapshot.helperConnected ? Color.green : Color.secondary)
                        .frame(width: 6, height: 6)
                    Text(snapshot.statusText).lineLimit(1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            trailing
        }
    }
}

struct Panel<Content: View>: View {
    var inset: CGFloat = 14
    var minimumHeight: CGFloat = 0
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
            .padding(inset)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
            .overlay {
                RoundedRectangle(cornerRadius: 15).stroke(Color(nsColor: .separatorColor).opacity(0.65))
            }
    }
}

enum LimitChange: Equatable {
    case battery(Int)
    case temperature(Double)

    func wouldEnd(_ snapshot: RuntimeSnapshot) -> Bool {
        guard snapshot.keepAwakeEnabled else { return false }
        switch self {
        case .battery(let percent):
            return snapshot.batteryPercent.map { $0 < Double(percent) } ?? false
        case .temperature(let degrees):
            return snapshot.hottestTemperature.map { $0 >= degrees } ?? false
        }
    }

    @MainActor func apply(to model: AppModel) {
        switch self {
        case .battery(let percent): model.setBatteryReserve(percent)
        case .temperature(let degrees): model.setThermalLimit(degrees)
        }
    }
}

private struct ConfirmLimitChange: ViewModifier {
    @ObservedObject var model: AppModel
    @Binding var change: LimitChange?

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "当前读数会触发新阈值，应用后将结束合盖模式。",
            isPresented: Binding(get: { change != nil }, set: { if !$0 { change = nil } }),
            titleVisibility: .visible, presenting: change
        ) { selection in
            Button("应用并结束", role: .destructive) { selection.apply(to: model) }
                .disabled(!model.canConfigure)
            Button("取消", role: .cancel) {}
        }
        .onChange(of: model.snapshot.controlRevision) { _, _ in change = nil }
    }
}

private struct BatteryReservePicker: View {
    @ObservedObject var model: AppModel
    @State private var confirm: LimitChange?

    var body: some View {
        Picker("电量保护阈值", selection: Binding(get: { model.snapshot.batteryLimit }, set: { percent in
            let change = LimitChange.battery(percent)
            if change.wouldEnd(model.snapshot) { confirm = change } else { change.apply(to: model) }
        })) {
            ForEach(SafetyController.batteryReserves, id: \.self) { percent in
                Text("\(percent)%").tag(percent)
            }
        }
        .labelsHidden().fixedSize()
        .disabled(!model.canConfigure)
        .modifier(ConfirmLimitChange(model: model, change: $confirm))
    }
}

private struct ThermalSlider: View {
    @ObservedObject var model: AppModel
    @State private var draft: Double?
    @State private var confirm: LimitChange?

    var body: some View {
        let value = draft ?? model.snapshot.thermalLimit
        HStack(spacing: 12) {
            Slider(value: Binding(get: { value }, set: { draft = $0 }),
                   in: SafetyController.minimumThermalLimit...SafetyController.maximumThermalLimit,
                   step: 1) { editing in
                if !editing, let draft {
                    let change = LimitChange.temperature(draft)
                    if change.wouldEnd(model.snapshot) { confirm = change } else { change.apply(to: model) }
                    if !model.commandPending { self.draft = nil }
                }
            }
            .disabled(!model.canConfigure)
            .accessibilityLabel("温度保护阈值")
            .accessibilityValue(localized("%ld 摄氏度", Int(value)))
            Text("\(Int(value))°C").monospacedDigit()
        }
        .modifier(ConfirmLimitChange(model: model, change: $confirm))
        .onChange(of: model.commandPending) { _, pending in
            if !pending { draft = nil }
        }
        .onChange(of: model.snapshot.helperConnected) { _, _ in draft = nil }
    }
}

private struct ProtectionCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Panel(minimumHeight: 110) {
            Label("自动恢复休眠", systemImage: "shield.lefthalf.filled")
                .font(.system(.body, weight: .medium)).frame(height: 24)
            Divider()
            HStack(spacing: 14) {
                Text("温度达到").foregroundStyle(.secondary)
                ThermalSlider(model: model)
            }
            .frame(height: 24)
            HStack {
                Text("电量低于").foregroundStyle(.secondary)
                Spacer()
                if model.snapshot.batteryReserve != nil {
                    BatteryReservePicker(model: model)
                } else {
                    Text("\(model.snapshot.batteryLimit)%").monospacedDigit()
                }
            }
            .frame(height: 24)
            HStack {
                Text("电量或温度缺失").foregroundStyle(.secondary)
                Spacer()
                Text(localized("%ld 秒", Int(SafetyController.staleInterval))).monospacedDigit()
            }
            .frame(height: 24)
        }
    }
}

private struct LidModeCard: View {
    @ObservedObject var model: AppModel
    var expanded = false
    @State private var editingDuration = false

    var body: some View {
        let snapshot = model.snapshot
        Panel(minimumHeight: expanded ? 110 : 0) {
            HStack {
                Label("合盖模式", systemImage: "laptopcomputer")
                    .font(.system(.body, weight: .medium))
                Spacer()
                if let message = model.startBlocker, snapshot.safetyReason == nil {
                    Text(message).font(.callout).foregroundStyle(.orange)
                }
                Toggle("合盖模式", isOn: Binding(
                    get: { model.snapshot.keepAwakeEnabled }, set: { model.setKeepAwake($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!model.canToggleSession || (editingDuration && !snapshot.keepAwakeEnabled))
            }
            .frame(height: 24)
            if let policy = snapshot.sessionPolicy {
                if expanded { Divider() }
                if snapshot.keepAwakeEnabled {
                    HStack {
                        Label(snapshot.timeLabel, systemImage: "timer").monospacedDigit()
                        Spacer()
                        if snapshot.canExtendSession == true {
                            Button("延长 30 分钟", action: model.extendSession)
                                .disabled(!model.canConfigure)
                        } else if snapshot.remainingSeconds == nil, let elapsed = snapshot.elapsedSeconds {
                            Text(localized("已运行 %@", durationLabel(seconds: elapsed))).monospacedDigit()
                        }
                    }
                    .frame(height: 24)
                    HStack {
                        Label(localized(policy.requiresAC ? "断开电源时结束" : "允许使用电池"), systemImage: "powerplug")
                        Spacer()
                        if let seconds = snapshot.remainingSeconds, seconds > 0 {
                            let end = Date.now.addingTimeInterval(Double(seconds))
                            Text(localized("%@ 结束", end.formatted(.dateTime.hour().minute())))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(.secondary)
                    .frame(height: 24)
                } else {
                    Group {
                        DurationPicker(model: model, duration: policy.duration, editing: $editingDuration)
                            .onDisappear { editingDuration = false }
                        HStack {
                            Text("仅接电时运行")
                            Spacer()
                            Toggle("仅接电时运行", isOn: Binding(
                                get: { policy.requiresAC }, set: { model.setRequiresAC($0) }
                            ))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                        }
                        .frame(height: 24)
                    }
                    .disabled(!model.canConfigure || snapshot.sleepRecoveryPending == true)
                }
                if expanded {
                    HStack {
                        if policy.duration == .unlimited {
                            Text("重启后恢复")
                            Spacer()
                            Toggle("重启后恢复", isOn: Binding(
                                get: { model.snapshot.restoreAfterReboot }, set: { model.setRestoreAfterReboot($0) }
                            ))
                            .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            .disabled(!model.canConfigure)
                        } else {
                            Text("重启后").foregroundStyle(.secondary)
                            Spacer()
                            Text("结束任务")
                        }
                    }
                    .frame(height: 24)
                }
            }
        }
    }
}
