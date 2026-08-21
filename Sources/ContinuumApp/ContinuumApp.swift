import ContinuumCore
import AppKit
import SwiftUI

@main
struct ContinuumApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        Window("Continuum", id: "details") {
            DetailWindow(model: model)
                .frame(minWidth: 820, minHeight: 570)
        }
        .defaultSize(width: 860, height: 620)
        .windowResizability(.contentMinSize)
    }
}

struct MenuPopover: View {
    @ObservedObject var model: AppModel
    let showDetails: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            IdentityHeader(snapshot: model.snapshot) {
                Button(action: showDetails) {
                    Image(systemName: "slider.horizontal.3")
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.roundedRectangle(radius: 9))
                .controlSize(.regular)
                .accessibilityLabel("打开设置")
            }

            StatusBanners(model: model)

            HStack(spacing: 8) {
                MetricTile(title: "温度", value: temperatureText, icon: "thermometer.medium")
                MetricTile(title: "风扇", value: fanText, icon: "fan")
                MetricTile(title: "电源", value: powerText, icon: "bolt.fill")
            }

            ThermaCard {
                HStack(alignment: .top, spacing: 12) {
                    ComponentTitle(
                        title: "盒盖后继续运行",
                        subtitle: "外接显示器和后台任务均保持",
                        icon: "laptopcomputer"
                    )
                    Spacer()
                    Toggle(
                        "盒盖后继续运行",
                        isOn: Binding(
                            get: { model.snapshot.keepAwakeEnabled },
                            set: model.setKeepAwake
                        )
                    )
                    .labelsHidden()
                    .disabled(!canEnableKeepAwake)
                    .accessibilityLabel("盒盖后继续运行")
                }
            }

            HStack(alignment: .top, spacing: 10) {
                ThermaCard {
                    Label("风扇", systemImage: "fan")
                        .font(.system(.body, weight: .medium))
                    HStack {
                        Text("智能散热").foregroundStyle(.secondary)
                        Spacer()
                        Text(fanDetailText)
                            .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
                    }
                    SegmentedModes(first: "自动", second: "手动", secondEnabled: model.snapshot.fanControlAvailable)
                }

                ThermaCard {
                    Label("温度保护", systemImage: "shield.checkered")
                        .font(.system(.body, weight: .medium))
                    HStack {
                        Text("自动休眠").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Int(model.snapshot.thermalLimit))°C")
                            .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
                    }
                    ThermalSlider(model: model)
                }
            }

            Button { showDetails() } label: {
                Text("打开详情")
                    .frame(maxWidth: .infinity)
            }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .accessibilityHint("打开 Continuum 详情窗口")
        }
        .padding(16)
        .frame(width: 400)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var canEnableKeepAwake: Bool {
        model.snapshot.helperConnected && model.snapshot.safetyReason == nil
    }

    private var temperatureText: String {
        model.snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—"
    }

    private var fanText: String {
        model.snapshot.fanRPM.map { "\($0)" } ?? "自动"
    }

    private var fanDetailText: String {
        model.snapshot.fanRPM.map { "\($0.formatted()) RPM" } ?? "系统自动"
    }

    private var powerText: String {
        guard let onACPower = model.snapshot.onACPower else { return "—" }
        return onACPower ? "已连接" : "电池"
    }

}

private struct DetailWindow: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                IdentityHeader(snapshot: model.snapshot, detailed: true) {
                    StartupMenu(model: model)
                }

                StatusBanners(model: model)

                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 12) {
                        FanControlCard(snapshot: model.snapshot)
                        ThermalProtectionCard(model: model)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 12) {
                        LidModeCard(model: model)
                        RuntimePolicyCard(snapshot: model.snapshot)
                    }
                    .frame(width: 300)
                }
            }
            .padding(18)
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
                        .fill(snapshot.helperConnected ? Color.green : Color.secondary)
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
        if snapshot.keepAwakeEnabled {
            guard detailed else { return "保护已启用" }
            let temperature = snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—"
            let fan = snapshot.fanRPM.map { "\($0.formatted()) RPM" } ?? "系统自动"
            return "保护中 · \(temperature) · \(fan)"
        }
        return "已就绪"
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

private struct ThermaCard<Content: View>: View {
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

private struct SegmentedModes: View {
    let first: String
    let second: String
    let secondEnabled: Bool

    var body: some View {
        HStack(spacing: 3) {
            Text(first)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            Text(second)
                .foregroundStyle(secondEnabled ? .primary : .tertiary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
        }
        .font(.callout)
        .padding(3)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(secondEnabled ? "风扇模式，自动" : "风扇模式，自动；手动模式不可用")
    }
}

private struct ThermalSlider: View {
    @ObservedObject var model: AppModel
    @State private var pendingLimit = 85.0

    var body: some View {
        Slider(value: $pendingLimit, in: 75...90, step: 1) { editing in
            if !editing { model.setThermalLimit(pendingLimit) }
        }
        .accessibilityLabel("温度保护阈值")
        .accessibilityValue("\(Int(pendingLimit)) 摄氏度")
        .onAppear { pendingLimit = model.snapshot.thermalLimit }
        .onChange(of: model.snapshot.thermalLimit) { _, value in pendingLimit = value }
    }
}

private struct FanControlCard: View {
    let snapshot: RuntimeSnapshot

    var body: some View {
        ThermaCard {
            HStack(alignment: .top, spacing: 12) {
                ComponentTitle(
                    title: "智能风扇",
                    subtitle: "随温度调整，系统硬件保护始终优先",
                    icon: "fan"
                )
                Spacer()
                Text(snapshot.fanRPM.map { "\($0.formatted()) RPM" } ?? "系统自动")
                    .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
            }
            FanCurve()
                .frame(height: 118)
            SegmentedModes(first: "自动曲线", second: "固定转速", secondEnabled: snapshot.fanControlAvailable)
            if !snapshot.fanControlAvailable {
                Text("此 Mac 未通过手动风扇安全验证")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FanCurve: View {
    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height * 0.80))
                    path.addLine(to: CGPoint(x: width, y: height * 0.80))
                    path.move(to: CGPoint(x: 0, y: height * 0.46))
                    path.addLine(to: CGPoint(x: width, y: height * 0.46))
                }
                .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)

                Path { path in
                    path.move(to: CGPoint(x: 0, y: height * 0.80))
                    path.addCurve(
                        to: CGPoint(x: width * 0.52, y: height * 0.57),
                        control1: CGPoint(x: width * 0.22, y: height * 0.78),
                        control2: CGPoint(x: width * 0.38, y: height * 0.68)
                    )
                    path.addCurve(
                        to: CGPoint(x: width, y: height * 0.14),
                        control1: CGPoint(x: width * 0.72, y: height * 0.43),
                        control2: CGPoint(x: width * 0.86, y: height * 0.22)
                    )
                }
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))

                Circle()
                    .fill(Color.accentColor)
                    .overlay(Circle().stroke(Color(nsColor: .controlBackgroundColor), lineWidth: 3))
                    .frame(width: 11, height: 11)
                    .position(x: width * 0.52, y: height * 0.57)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("温度升高时风扇转速平滑增加")
    }
}

private struct ThermalProtectionCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ThermaCard {
            HStack(alignment: .top, spacing: 12) {
                ComponentTitle(
                    title: "过热保护",
                    subtitle: "达到阈值后恢复系统休眠并通知",
                    icon: "shield.checkered"
                )
                Spacer()
                Text("\(Int(model.snapshot.thermalLimit))°C")
                    .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
            }
            ThermalSlider(model: model)
            Label("保护优先于手动转速", systemImage: "checkmark.circle.fill")
                .font(.callout)
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.accentColor.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
        }
    }
}

private struct LidModeCard: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ThermaCard {
            HStack(alignment: .top, spacing: 12) {
                ComponentTitle(title: "盒盖模式", subtitle: "盒盖后允许继续运行", icon: "laptopcomputer")
                Spacer()
                Toggle(
                    "盒盖模式",
                    isOn: Binding(
                        get: { model.snapshot.keepAwakeEnabled },
                        set: model.setKeepAwake
                    )
                )
                .labelsHidden()
                .disabled(!model.snapshot.helperConnected || model.snapshot.safetyReason != nil)
                .accessibilityLabel("盒盖模式")
            }
            OptionRow(title: "外接显示器", icon: "display", value: "checkmark")
            OptionRow(title: "纯后台任务", icon: "moon.stars", value: "checkmark")
        }
    }
}

private struct RuntimePolicyCard: View {
    let snapshot: RuntimeSnapshot

    var body: some View {
        ThermaCard {
            Label("运行策略", systemImage: "gauge.with.dots.needle.50percent")
                .font(.system(.body, weight: .medium))
            PolicyRow(title: "接入电源", value: "持续运行")
            PolicyRow(title: "使用电池", value: "持续运行")
            PolicyRow(title: "低于 20%", value: "自动休眠")
            PolicyRow(title: "温度阈值", value: "\(Int(snapshot.thermalLimit))°C")
        }
    }
}

private struct OptionRow: View {
    let title: String
    let icon: String
    let value: String

    var body: some View {
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            Image(systemName: value)
                .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12))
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

private struct StartupMenu: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Menu {
            Toggle(
                "登录时启动",
                isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin)
            )
            Toggle(
                "重启后恢复盒盖模式",
                isOn: Binding(
                    get: { model.snapshot.restoreAfterReboot },
                    set: model.setRestoreAfterReboot
                )
            )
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
        if let reason = model.snapshot.safetyReason {
            HStack(spacing: 10) {
                Image(systemName: "shield.lefthalf.filled")
                VStack(alignment: .leading, spacing: 2) {
                    Text("已为安全恢复系统休眠").fontWeight(.medium)
                    Text(safetyReason(reason)).font(.caption)
                }
                Spacer()
                Button("确认") { model.acknowledgeSafety() }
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

    private func safetyReason(_ value: String) -> String {
        switch value {
        case "lowBattery": return "电量已低于 20%"
        case "overTemperature": return "温度已达到保护阈值"
        case "sensorUnavailable": return "关键传感器数据不可用"
        case "stateVerificationFailed": return "无法验证系统休眠状态"
        default: return value
        }
    }
}
