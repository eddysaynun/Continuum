import AppKit
import ContinuumCore
import SwiftUI

extension SessionDuration {
    static let quickChoices: [Self] = [.fifteenMinutes, .halfHour, .hour, .twoHours]

    var title: String {
        if self == .unlimited { return localized("不限时") }
        return rawValue.isMultiple(of: 60) ? localized("%ld 小时", rawValue / 60) : localized("%ld 分钟", rawValue)
    }

    init?(userEntry: String) {
        let text = userEntry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.allSatisfy({ $0.isASCII && $0.isNumber }), let minutes = Int(text), minutes > 0 else { return nil }
        self.init(rawValue: minutes)
    }
}

struct DurationPicker: View {
    @ObservedObject var model: AppModel
    let duration: SessionDuration
    @Binding var editing: Bool
    @State private var minutes = ""
    @FocusState private var focused: Bool

    private func apply() {
        guard let value = SessionDuration(userEntry: minutes), model.canConfigure else { return }
        model.setDuration(value)
        editing = false
    }

    var body: some View {
        HStack {
            Text("运行时长")
            Spacer()
            if editing {
                TextField("1–480", text: $minutes)
                    .frame(width: 64)
                    .accessibilityLabel("运行时长，1 到 480 分钟")
                    .focused($focused)
                    .onAppear { focused = true }
                    .onSubmit(apply)
                    .onExitCommand { editing = false }
                Text("分钟")
                Button("取消") { editing = false }
                Button("设定", action: apply)
                    .disabled(SessionDuration(userEntry: minutes) == nil)
            } else {
                Picker("运行时长", selection: Binding(
                    get: { duration.rawValue },
                    set: { selected in
                        if let value = SessionDuration(rawValue: selected) {
                            model.setDuration(value)
                        } else {
                            minutes = duration == .unlimited ? "" : String(duration.rawValue)
                            editing = true
                        }
                    }
                )) {
                    ForEach(SessionDuration.presets, id: \.self) { preset in
                        Text(preset.title).tag(preset.rawValue)
                    }
                    if !SessionDuration.presets.contains(duration) {
                        Text(duration.title).tag(duration.rawValue)
                    }
                    if model.snapshot.temporarySession != nil {
                        Divider()
                        Text("自定…").tag(-1)
                    }
                }
                .labelsHidden().fixedSize()
            }
        }
        .frame(minHeight: 28)
    }
}

/// An item owns its action for the duration of AppKit's menu tracking loop.
/// Re-check the latest model when selected, since the helper can change while the menu is open.
@MainActor
private final class SessionMenuItem: NSMenuItem {
    private let perform: () -> Void

    init(_ title: String, perform: @escaping () -> Void) {
        self.perform = perform
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("Use init(_:perform:)") }
    @objc private func run() { perform() }
}

@MainActor
func quickSessionMenu(model: AppModel, showDetails: @escaping () -> Void) -> NSMenu {
    let menu = NSMenu()
    menu.autoenablesItems = false
    let snapshot = model.snapshot
    func action(_ title: String, _ perform: @escaping () -> Void) -> NSMenuItem {
        SessionMenuItem(title) {
            guard snapshot.controlRevision == model.snapshot.controlRevision else { return }
            perform()
        }
    }
    let title = model.errorMessage ?? model.startBlocker ?? snapshot.statusText
    let status = snapshot.keepAwakeEnabled && snapshot.helperConnected ? title + " · " + snapshot.timeLabel : title
    menu.addItem(withTitle: status, action: nil, keyEquivalent: "").isEnabled = false
    if !snapshot.helperConnected {
        menu.addItem(SessionMenuItem(localized("重新连接"), perform: model.reconnect))
    } else if model.canConfigure {
        if snapshot.sleepRecoveryPending == true {
            menu.addItem(action(localized("重试恢复休眠")) {
                guard model.snapshot.sleepRecoveryPending == true else { return }
                model.setKeepAwake(false)
            })
        } else if snapshot.keepAwakeEnabled {
            if snapshot.canExtendSession == true {
                menu.addItem(action(localized("延长 30 分钟"), model.extendSession))
            }
            menu.addItem(action(localized("停止合盖模式")) {
                guard model.snapshot.keepAwakeEnabled else { return }
                model.setKeepAwake(false)
            })
        } else if model.canStartTimed {
            for choice in SessionDuration.quickChoices {
                menu.addItem(action(localized("临时运行 %@", choice.title)) { model.startTimed(choice) })
            }
        }
    }
    menu.addItem(.separator())
    menu.addItem(SessionMenuItem(localized("打开详情"), perform: showDetails))
    return menu
}

// Both surfaces use the same authoritative helper snapshot. Never run a second
// countdown or infer the end of an extended session from the original preset.
extension RuntimeSnapshot {
    var sessionProgress: Double? {
        guard helperConnected, keepAwakeEnabled,
              let elapsed = elapsedSeconds, let remaining = remainingSeconds,
              elapsed >= 0, remaining >= 0, elapsed > 0 || remaining > 0 else { return nil }
        return Double(elapsed) / (Double(elapsed) + Double(remaining))
    }

    var sessionHeading: String {
        guard helperConnected, keepAwakeEnabled else { return localized("合盖模式") }
        if remainingSeconds != nil { return timeLabel }
        return localized(temporarySession == true ? "临时运行中" : "合盖运行中")
    }

    func sessionSummary(blocker: String?, condensed: Bool = false, at now: Date = .now) -> String {
        if !helperConnected || sleepRecoveryPending == true || safetyReason != nil { return statusText }
        if let blocker { return blocker }
        if needsAttention || !keepAwakeEnabled { return statusText }
        if let remaining = remainingSeconds {
            guard remaining > 0 else { return statusText }
            let end = now.addingTimeInterval(Double(remaining)).formatted(.dateTime.hour().minute())
            let ending = localized("%@ 结束", end)
            if condensed {
                return temporarySession == true ? localized("临时运行") + " · " + ending : ending
            }
            return statusText + " · " + ending
        }
        if let elapsed = elapsedSeconds { return localized("已运行 %@", durationLabel(seconds: elapsed)) }
        return localized("不限时")
    }
}

struct SessionHeader: View {
    @ObservedObject var model: AppModel
    let editingDuration: Bool
    var compact = false
    var narrow = false
    @Environment(\.useSolidSurfaces) private var solid

    var body: some View {
        let state = model.snapshot
        let warning = state.needsAttention || model.startBlocker != nil
        let small = compact || narrow
        HStack(spacing: small ? 12 : 18) {
            SessionArtwork(active: state.keepAwakeEnabled, progress: state.sessionProgress)
                .frame(width: small ? 56 : 88, height: small ? 38 : 58)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(state.sessionHeading)
                    .font(.system(small ? .title2 : .title, weight: .semibold))
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if warning { Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true) }
                    Text(state.sessionSummary(blocker: model.startBlocker, condensed: small))
                }
                .font(small ? .callout : .body)
                .foregroundStyle(warning ? Ink.caution : Ink.detail)
            }
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !compact {
                SessionAction(model: model, editingDuration: editingDuration)
            }
            Toggle("合盖模式", isOn: Binding(
                get: { model.snapshot.keepAwakeEnabled }, set: { model.setKeepAwake($0) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.large)
            .disabled(!model.canToggleSession || (editingDuration && !state.keepAwakeEnabled))
        }
        .padding(.horizontal, compact ? 0 : 18)
        .padding(.vertical, compact ? 0 : 14)
        .background {
            if !compact {
                let base = RoundedRectangle(cornerRadius: 18, style: .continuous)
                if solid {
                    base.fill(Color(nsColor: .windowBackgroundColor))
                    base.strokeBorder(Ink.detail, lineWidth: 1)
                } else {
                    base.fill((state.keepAwakeEnabled ? Ink.temperature : Color.primary)
                        .opacity(state.keepAwakeEnabled ? 0.08 : 0.045))
                }
            }
        }
    }
}

/// A quiet display at rest. The same display lights up while the helper is
/// keeping the Mac awake, with a determinate track only when both times exist.
private struct SessionArtwork: View {
    let active: Bool
    let progress: Double?

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            let screen = RoundedRectangle(cornerRadius: width * 0.066, style: .continuous)
            ZStack(alignment: .bottom) {
                ZStack {
                    screen.fill(.linearGradient(colors: active ? [.blue, .indigo] :
                                                    [Ink.temperature.opacity(0.05), Ink.temperature.opacity(0.17)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                    screen.strokeBorder(active ? Ink.temperature : Ink.detail, lineWidth: width * 0.03)
                    UnevenRoundedRectangle(bottomLeadingRadius: 2, bottomTrailingRadius: 2)
                        .fill(active ? Ink.temperature : Ink.detail)
                        .frame(width: width * 0.14, height: height * 0.073)
                        .frame(maxHeight: .infinity, alignment: .top)
                    Image(systemName: "infinity")
                        .font(.system(size: width * 0.30, weight: .medium, design: .rounded))
                        .foregroundStyle(active ? Color.white : Ink.temperature)
                        .offset(y: progress == nil ? 0 : -height * 0.05)
                    if let progress {
                        Capsule().fill(.white.opacity(0.35))
                            .frame(width: width * 0.53, height: max(2, height * 0.047))
                            .overlay(alignment: .leading) {
                                Capsule().fill(.white).frame(width: width * 0.53 * progress)
                            }
                            .offset(y: height * 0.31)
                    }
                }
                .frame(width: width * 0.84, height: height * 0.91)
                .padding(.bottom, height * 0.09)
                Capsule()
                    .fill(active ? Ink.temperature : Ink.detail)
                    .frame(height: height * 0.075)
            }
        }
    }
}

struct SessionAction: View {
    @ObservedObject var model: AppModel
    let editingDuration: Bool

    var body: some View {
        if model.snapshot.keepAwakeEnabled {
            if model.snapshot.canExtendSession == true {
                Button("延长 30 分钟", action: model.extendSession)
                    .disabled(!model.canConfigure)
            }
        } else if model.snapshot.temporarySession != nil {
            Menu("临时运行") {
                ForEach(SessionDuration.quickChoices, id: \.self) { choice in
                    Button(choice.title) { model.startTimed(choice) }
                }
            }
            .fixedSize()
            .disabled(!model.canStartTimed || editingDuration)
        }
    }
}

struct SessionOptions: View {
    @ObservedObject var model: AppModel
    @Binding var editing: Bool
    var compact = false

    var body: some View {
        let state = model.snapshot
        if let policy = state.sessionPolicy {
            if state.keepAwakeEnabled {
                if let seconds = state.elapsedSeconds, state.remainingSeconds != nil {
                    SettingRow(title: "已运行") { Text(durationLabel(seconds: seconds)).monospacedDigit() }
                } else {
                    SettingRow(title: "运行时长") { Text(policy.duration.title) }
                }
                SettingRow(title: "供电") {
                    Text(localized(policy.requiresAC ? "断开电源时结束" : "允许使用电池"))
                }
            } else {
                Group {
                    DurationPicker(model: model, duration: policy.duration, editing: $editing)
                        .onDisappear { editing = false }
                    SettingRow(title: "仅接电时运行") {
                        Toggle("仅接电时运行", isOn: Binding(
                            get: { policy.requiresAC }, set: { model.setRequiresAC($0) }
                        ))
                        .labelsHidden().toggleStyle(.switch)
                    }
                }
                .disabled(!model.canConfigure || state.sleepRecoveryPending == true)
            }
            if !compact {
                if policy.duration == .unlimited {
                    SettingRow(title: "重启后恢复") {
                        Toggle("重启后恢复", isOn: Binding(
                            get: { model.snapshot.restoreAfterReboot }, set: { model.setRestoreAfterReboot($0) }
                        ))
                        .labelsHidden().toggleStyle(.switch)
                        .disabled(!model.canConfigure)
                    }
                } else {
                    SettingRow(title: "重启后") { Text("结束任务") }
                }
            }
        }
    }
}
