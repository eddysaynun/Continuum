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
            }
            Section("通知") {
                NotificationOptions(notices: notices)
            }
            Section("自动恢复休眠") {
                if model.snapshot.helperConnected, model.snapshot.batteryReserve != nil {
                    LabeledContent("电量保护阈值") { BatteryReservePicker(model: model) }
                }
                LabeledContent("温度保护阈值") {
                    if model.snapshot.helperConnected {
                        ThermalSlider(model: model)
                            .labelsHidden()
                    } else {
                        Text("保护服务未连接").foregroundStyle(Ink.detail)
                    }
                }
            }
            if let error = model.errorMessage {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Ink.caution) }
            }
            Section("软件更新") {
                AutomaticUpdatesToggle(updates: model.updates)
                HStack {
                    ReleaseNotesLink().fixedSize()
                    Spacer(minLength: 12)
                    CheckForUpdatesButton(updates: model.updates)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 470, height: 580)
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

struct CheckForUpdatesButton: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        if updates.waitingForSleep {
            Text("确认系统允许休眠后继续更新")
        } else {
            Button("检查更新…", action: updates.check)
                .disabled(!updates.canCheck)
        }
    }
}

private struct AutomaticUpdatesToggle: View {
    @ObservedObject var updates: UpdateController

    var body: some View {
        Toggle("自动更新", isOn: Binding(
            get: { updates.automaticUpdates },
            set: { updates.setAutomaticUpdates($0) }
        ))
    }
}

private struct ReleaseNotesLink: View {
    var body: some View {
        if let releases = URL(string: "https://github.com/eddysaynun/Continuum/releases") {
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            Link(version.map { localized("版本记录（%@）", $0) } ?? localized("版本记录"), destination: releases)
        }
    }
}

private struct StartupMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            SettingsLink { Label("设置…", systemImage: "gearshape") }
            StartupOptions(model: model)
            Divider()
            CheckForUpdatesButton(updates: model.updates)
            AutomaticUpdatesToggle(updates: model.updates)
            ReleaseNotesLink()
            Divider()
            Button("退出 Continuum", action: model.requestUserQuit)
        } label: {
            Label("更多设置", systemImage: "ellipsis")
        }
        .help("更多设置")
    }
}

private struct StatusBanners: View {
    @ObservedObject var model: AppModel

    var body: some View {
        if model.connectionFailed {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Ink.caution)
                Text("暂时无法验证休眠状态，请保持屏幕打开。").font(.callout)
                Spacer()
                Button("重连", action: model.reconnect)
            }
            .padding(11)
            .background(Color.orange.opacity(0.11), in: RoundedRectangle(cornerRadius: 12))
        }
        if model.snapshot.stateSaveFailed == true {
            Label("状态保存失败，正在重试", systemImage: "exclamationmark.triangle")
                .font(.callout).foregroundStyle(Ink.caution)
        }
        if model.snapshot.helperConnected && model.snapshot.sleepRecoveryPending == true {
            HStack(spacing: 10) {
                Image(systemName: "exclamationmark.shield.fill").foregroundStyle(Ink.danger)
                Text("尚未确认休眠已恢复，请保持屏幕打开。").font(.callout)
                Spacer()
                Button("重试") { model.setKeepAwake(false) }.disabled(!model.canConfigure)
            }
            .padding(11)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        } else if model.snapshot.sleepBlockedExternally || model.snapshot.sleepCheckFailed == true {
            HStack(spacing: 10) {
                Image(systemName: "moon.zzz").foregroundStyle(Ink.caution)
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
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Ink.danger)
                Text(error).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button { model.clearError() } label: { Image(systemName: "xmark").frame(width: 26, height: 26).contentShape(Rectangle()) }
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
    let showDetails: (HardwareMetric?) -> Void
    @State private var editingDuration = false
    @Environment(\.useSolidSurfaces) private var solid

    var body: some View {
        VStack(spacing: 12) {
            if model.snapshot.helperConnected {
                SessionHeader(model: model, editingDuration: editingDuration, compact: true)
            } else if !model.connectionFailed {
                ProgressView("正在连接保护服务").controlSize(.small)
            }
            StatusBanners(model: model)
            if model.snapshot.helperConnected {
                Divider()
                VStack(spacing: 6) {
                    SessionOptions(model: model, editing: $editingDuration, compact: true)
                    HStack(spacing: 16) {
                        Text("温度保护")
                        ThermalSlider(model: model)
                    }
                    .frame(minHeight: 28)
                }
                Divider()
                MetricStrip(model: model, compact: true) { showDetails($0) }
            }
            Divider()
            HStack(spacing: 12) {
                Button(action: model.requestUserQuit) {
                    Label("退出 Continuum", systemImage: "power")
                        .labelStyle(.iconOnly)
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("退出 Continuum")
                Spacer(minLength: 4)
                if model.snapshot.helperConnected {
                    SessionAction(model: model, editingDuration: editingDuration)
                }
                Button("打开详情") { showDetails(nil) }
            }
        }
        .padding(16)
        .frame(width: 368)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            if solid { Color(nsColor: .windowBackgroundColor) }
        }
    }
}

enum DetailPage: String, CaseIterable {
    case overview = "概览"
    case trends = "趋势"
    case events = "记录"
}

@MainActor
final class DetailSelection: ObservableObject {
    @Published var page: DetailPage
    @Published var metric: HardwareMetric
    @Published var range: TrendRange
    @Published var showDiagnostics = false

    init(page: DetailPage = .overview, metric: HardwareMetric = .temperature, range: TrendRange = .quarterHour) {
        self.page = page
        self.metric = metric
        self.range = range
    }

    func showTrend(_ selected: HardwareMetric) {
        metric = selected
        page = .trends
    }
}

struct DetailWindow: View {
    // The full-size content area includes the unified window toolbar.
    static let initialSize = NSSize(width: 744, height: 416)
    static let minimumSize = NSSize(width: 520, height: 344)

    @ObservedObject var model: AppModel
    @ObservedObject var selection = DetailSelection()
    @State private var editingDuration = false

    var body: some View {
        GeometryReader { geometry in
            let narrow = geometry.size.width < 660
            let empty = selection.page == .events && (model.snapshot.events?.isEmpty ?? true)
            ScrollView {
                VStack(spacing: 16) {
                    StatusBanners(model: model)
                    switch selection.page {
                    case .overview:
                        overview(narrow: narrow)
                    case .trends:
                        HardwareTrends(model: model, metric: $selection.metric, range: $selection.range,
                                       height: max(152, geometry.size.height - 144))
                    case .events:
                        EventHistory(model: model)
                    }
                }
                .padding(.horizontal, narrow ? 16 : 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: empty ? .center : .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .id(selection.page)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .navigationTitle(localized(selection.page.rawValue))
        .toolbar {
            if selection.page != .overview && model.snapshot.helperConnected && model.snapshot.keepAwakeEnabled {
                ToolbarItem(placement: .navigation) {
                    Button { selection.page = .overview } label: {
                        Label(model.snapshot.sessionHeading, systemImage: "timer")
                    }
                    .help(model.snapshot.sessionHeading)
                }
            }
            ToolbarItem(placement: .principal) {
                Picker("视图", selection: $selection.page) {
                    ForEach(DetailPage.allCases, id: \.self) { page in
                        Text(localized(page.rawValue)).tag(page)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Button("运行诊断…", systemImage: "stethoscope") { selection.showDiagnostics = true }
                    .help("运行诊断…")
                StartupMenu(model: model)
            }
        }
        .sheet(isPresented: $selection.showDiagnostics) {
            DiagnosticsView(model: model).presentationSizing(.fitted)
        }
    }

    @ViewBuilder private func overview(narrow: Bool) -> some View {
        if model.snapshot.helperConnected {
            SessionHeader(model: model, editingDuration: editingDuration, narrow: narrow)
            overviewControls(narrow: narrow)
            Divider()
            MetricStrip(model: model) { selection.showTrend($0) }
        } else if model.connectionFailed {
            ContentUnavailableView {
                Label("保护服务未连接", systemImage: "bolt.slash").foregroundStyle(.primary)
            } actions: {
                Button("运行诊断…") { selection.showDiagnostics = true }
            }
            .frame(minHeight: 178)
        } else {
            ProgressView("正在连接保护服务").frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    func overviewControls(narrow: Bool) -> some View {
        let layout = narrow ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) :
                              AnyLayout(HStackLayout(alignment: .top, spacing: 22))
        return layout {
            if model.snapshot.sessionPolicy != nil {
                ControlSection(title: model.snapshot.keepAwakeEnabled ? "当前任务" : "运行设置", symbol: "timer") {
                    SessionOptions(model: model, editing: $editingDuration)
                }
                Divider()
            }
            ProtectionOptions(model: model)
        }
        .padding(.horizontal, 6)
        .fixedSize(horizontal: false, vertical: true)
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
            Text("\(Int(value))°C").monospacedDigit().foregroundStyle(Ink.detail)
        }
        .modifier(ConfirmLimitChange(model: model, change: $confirm))
        .onChange(of: model.commandPending) { _, pending in
            if !pending { draft = nil }
        }
        .onChange(of: model.snapshot.helperConnected) { _, _ in draft = nil }
    }
}

private struct ProtectionOptions: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ControlSection(title: "自动恢复休眠", symbol: "shield.lefthalf.filled") {
            HStack(spacing: 16) {
                Text("温度达到")
                ThermalSlider(model: model)
            }
            .frame(minHeight: 28)
            SettingRow(title: "电量低于") {
                if model.snapshot.batteryReserve != nil {
                    BatteryReservePicker(model: model)
                } else {
                    Text("\(model.snapshot.batteryLimit)%").monospacedDigit()
                }
            }
            SettingRow(title: "电量或温度缺失") {
                Text(localized("%ld 秒", Int(SafetyController.staleInterval))).monospacedDigit()
            }
        }
    }
}
