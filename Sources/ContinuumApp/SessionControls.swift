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
        .frame(height: 24)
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
