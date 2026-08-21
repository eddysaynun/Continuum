import ContinuumCore
import SwiftUI

@main
struct ContinuumApplication: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Continuum", id: "details") {
            DetailWindow(model: model)
                .frame(minWidth: 720, minHeight: 520)
        }
        .defaultSize(width: 760, height: 560)
        .windowResizability(.contentMinSize)

        MenuBarExtra("Continuum", systemImage: "infinity") {
            MenuPopover(model: model)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuPopover: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 12) {
            HeaderView(snapshot: model.snapshot)
            if let reason = model.snapshot.safetyReason {
                SafetyBanner(reason: reason, acknowledge: model.acknowledgeSafety)
            }
            if let error = model.errorMessage {
                ErrorBanner(message: error, dismiss: model.clearError)
            }
            HStack(spacing: 8) {
                MetricView(title: "Temperature", value: temperatureText, icon: "thermometer.medium")
                MetricView(title: "Battery", value: batteryText, icon: model.snapshot.onACPower == true ? "bolt.fill" : "battery.75percent")
                MetricView(title: "Fan", value: fanText, icon: "fan")
            }
            KeepAwakeCard(
                enabled: model.snapshot.keepAwakeEnabled,
                available: model.snapshot.helperConnected && model.snapshot.safetyReason == nil,
                changed: model.setKeepAwake
            )
            HStack(spacing: 10) {
                FanSummaryCard(snapshot: model.snapshot)
                SafetySummaryCard(snapshot: model.snapshot)
            }
            Button {
                openWindow(id: "details")
                NSApplication.shared.activate(ignoringOtherApps: true)
            } label: {
                HStack { Text("Open Details"); Spacer(); Image(systemName: "arrow.up.right") }
            }
            .buttonStyle(.borderless)
            .padding(.horizontal, 4)
            Divider()
            HStack {
                StatusLabel(connected: model.snapshot.helperConnected)
                Spacer()
                Button("Quit") { NSApplication.shared.terminate(nil) }.buttonStyle(.borderless)
            }
        }
        .padding(16)
        .frame(width: 390)
    }

    private var temperatureText: String {
        model.snapshot.hottestTemperature.map { String(format: "%.0f°C", $0) } ?? "—"
    }
    private var batteryText: String {
        model.snapshot.batteryPercent.map { String(format: "%.0f%%", $0) } ?? "—"
    }
    private var fanText: String { model.snapshot.fanRPM.map(String.init) ?? "Auto" }
}

private struct DetailWindow: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HeaderView(snapshot: model.snapshot, detailed: true)
                if let error = model.errorMessage { ErrorBanner(message: error, dismiss: model.clearError) }
                if let reason = model.snapshot.safetyReason { SafetyBanner(reason: reason, acknowledge: model.acknowledgeSafety) }
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                    KeepAwakeSettings(model: model)
                    FanSettings(snapshot: model.snapshot)
                    ThermalSettings(model: model)
                    StartupSettings(model: model)
                }
            }
            .padding(24)
        }
        .background(.background)
    }
}

private struct HeaderView: View {
    let snapshot: RuntimeSnapshot
    var detailed = false
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "infinity")
                .font(.system(size: detailed ? 24 : 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: detailed ? 42 : 32, height: detailed ? 42 : 32)
                .background(Color.accentColor, in: RoundedRectangle(cornerRadius: detailed ? 12 : 9))
            VStack(alignment: .leading, spacing: 2) {
                Text("Continuum").font(detailed ? .title2.weight(.semibold) : .headline)
                Text(snapshot.keepAwakeEnabled ? "Keeping this Mac awake" : "Ready when you need it")
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Circle().fill(snapshot.helperConnected ? Color.green : Color.secondary).frame(width: 8, height: 8)
                .accessibilityLabel(snapshot.helperConnected ? "Protection connected" : "Protection disconnected")
        }
    }
}

private struct MetricView: View {
    let title: String
    let value: String
    let icon: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(value).font(.system(.body, design: .rounded, weight: .medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct KeepAwakeCard: View {
    let enabled: Bool
    let available: Bool
    let changed: (Bool) -> Void
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: enabled ? "moon.stars.fill" : "moon")
                .font(.title2).foregroundStyle(enabled ? Color.accentColor : .secondary).frame(width: 34)
            VStack(alignment: .leading, spacing: 3) {
                Text("Keep Awake").font(.headline)
                Text("Continue working after the lid closes").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Keep Awake", isOn: Binding(get: { enabled }, set: changed)).labelsHidden().disabled(!available)
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay { RoundedRectangle(cornerRadius: 16).stroke(enabled ? Color.accentColor.opacity(0.45) : Color.secondary.opacity(0.12)) }
    }
}

private struct FanSummaryCard: View {
    let snapshot: RuntimeSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Fan", systemImage: "fan").font(.subheadline.weight(.medium))
            Text(snapshot.fanControlAvailable ? "Automatic" : "System automatic").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct SafetySummaryCard: View {
    let snapshot: RuntimeSnapshot
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Safety", systemImage: "shield.checkered").font(.subheadline.weight(.medium))
            Text("20% · \(Int(snapshot.thermalLimit))°C").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 13))
    }
}

private struct SettingsCard<Content: View>: View {
    let title: String
    let icon: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(title, systemImage: icon).font(.headline)
            content
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .topLeading)
        .padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}

private struct KeepAwakeSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        SettingsCard(title: "Keep Awake", icon: "moon.stars") {
            Text("Prevent lid-close sleep while safety monitoring stays healthy.").foregroundStyle(.secondary)
            Toggle("Keep Awake", isOn: Binding(get: { model.snapshot.keepAwakeEnabled }, set: model.setKeepAwake))
                .disabled(!model.snapshot.helperConnected || model.snapshot.safetyReason != nil)
        }
    }
}

private struct FanSettings: View {
    let snapshot: RuntimeSnapshot
    var body: some View {
        SettingsCard(title: "Fan", icon: "fan") {
            Text("macOS automatic control")
            Text(snapshot.fanControlReason ?? "Manual control is available.").foregroundStyle(.secondary)
            if let rpm = snapshot.fanRPM { Text("\(rpm) RPM").font(.title3.monospacedDigit()) }
        }
    }
}

private struct ThermalSettings: View {
    @ObservedObject var model: AppModel
    @State private var pendingLimit = 85.0
    var body: some View {
        SettingsCard(title: "Thermal Protection", icon: "thermometer.medium") {
            HStack { Text("Restore sleep at"); Spacer(); Text("\(Int(pendingLimit))°C").monospacedDigit() }
            Slider(value: $pendingLimit, in: 75...90, step: 1) { editing in
                if !editing { model.setThermalLimit(pendingLimit) }
            }
            Text("Manual fan settings never override this limit.").foregroundStyle(.secondary)
        }
        .onAppear { pendingLimit = model.snapshot.thermalLimit }
        .onChange(of: model.snapshot.thermalLimit) { _, value in pendingLimit = value }
    }
}

private struct StartupSettings: View {
    @ObservedObject var model: AppModel
    var body: some View {
        SettingsCard(title: "Startup", icon: "power") {
            Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLaunchAtLogin))
            Toggle("Restore Keep Awake after reboot", isOn: Binding(get: { model.snapshot.restoreAfterReboot }, set: model.setRestoreAfterReboot))
            Text("Restore after reboot is off by default.").foregroundStyle(.secondary)
        }
    }
}

private struct SafetyBanner: View {
    let reason: String
    let acknowledge: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
            VStack(alignment: .leading, spacing: 2) {
                Text("Sleep restored for safety").font(.subheadline.weight(.medium))
                Text(reason.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression).capitalized).font(.caption)
            }
            Spacer()
            Button("Acknowledge", action: acknowledge)
        }
        .padding(12).background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            Text(message).font(.caption).lineLimit(3)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless).accessibilityLabel("Dismiss error")
        }
        .padding(12).background(Color.red.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct StatusLabel: View {
    let connected: Bool
    var body: some View {
        Label(connected ? "Protection active" : "Helper not installed", systemImage: connected ? "checkmark.shield" : "shield.slash")
            .font(.caption).foregroundStyle(.secondary)
    }
}
