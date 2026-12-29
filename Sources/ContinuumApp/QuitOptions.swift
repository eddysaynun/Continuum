import AppKit
import ContinuumCore

enum QuitChoice { case cancel, quit, stopAndQuit }

enum QuitPrompt: Equatable {
    case active(String, waitingForUpdate: Bool)
    case busy
    case unknown
    case recovering
    case external
    case unsaved

    @MainActor
    init?(model: AppModel) {
        let snapshot = model.snapshot
        if model.commandPending { self = .busy }
        else if !snapshot.helperConnected { self = .unknown }
        else if snapshot.sleepRecoveryPending == true { self = .recovering }
        else if snapshot.keepAwakeEnabled { self = .active(snapshot.timeLabel, waitingForUpdate: model.updates.waitingForSleep) }
        else if snapshot.sleepCheckFailed == true { self = .unknown }
        else if snapshot.sleepBlockedExternally { self = .external }
        else if snapshot.stateSaveFailed == true { self = .unsaved }
        else { return nil }
    }

    @MainActor
    func ask() -> QuitChoice {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = localized("仍要退出 Continuum 吗？")
        switch self {
        case .active(let time, let waiting):
            alert.messageText = localized("合盖模式正在运行（%@）", time)
            alert.informativeText = localized("仅退出应用会保留后台任务和保护，但不再发送通知。") +
                (waiting ? "\n" + localized("停止任务后将继续安装更新。") : "")
            alert.addButton(withTitle: localized("停止并退出")).keyEquivalent = ""
        case .busy:
            alert.informativeText = localized("操作尚未完成，退出后无法查看结果。")
        case .unknown:
            alert.informativeText = localized("无法确认休眠状态，请保持屏幕打开并检查保护服务。")
        case .recovering:
            alert.informativeText = localized("休眠尚未恢复，请保持屏幕打开。后台服务将继续重试。")
        case .external:
            alert.informativeText = localized("其他设置仍在阻止系统休眠。退出 Continuum 不会解除此限制。")
        case .unsaved:
            alert.informativeText = localized("状态尚未保存，后台服务将继续重试。")
        }
        alert.addButton(withTitle: localized("仅退出应用")).keyEquivalent = ""
        alert.addButton(withTitle: localized("取消")).keyEquivalent = "\u{1b}"
        let choice = alert.runModal()
        if case .active = self {
            if choice == .alertFirstButtonReturn { return .stopAndQuit }
            if choice == .alertSecondButtonReturn { return .quit }
            return .cancel
        }
        return choice == .alertFirstButtonReturn ? .quit : .cancel
    }
}

extension AppModel {
    /// Only explicit user commands go through this prompt. System shutdown, duplicate
    /// login launches and Sparkle's own termination handshake must not open a dialog.
    func requestUserQuit() {
        requestUserQuit(choose: { $0.ask() }, terminate: { NSApp.terminate(nil) }) { external in
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = localized("已保留 Continuum 菜单栏入口")
            alert.informativeText = external
                ? localized("合盖模式已停止，其他设置仍在阻止系统休眠。")
                : localized("未能确认正常休眠。请保持屏幕打开，检查服务状态后重试。")
            alert.runModal()
        }
    }

    func requestUserQuit(choose: (QuitPrompt) -> QuitChoice, terminate: @escaping () -> Void,
                         showProblem: @escaping (Bool) -> Void) {
        guard !stoppingToQuit else { return }
        guard let prompt = QuitPrompt(model: self) else { terminate(); return }
        let revision = snapshot.controlRevision
        switch choose(prompt) {
        case .cancel: return
        case .quit: terminate()
        case .stopAndQuit:
            // The timer or connection might have changed while the alert was open.
            guard case .active = prompt, canConfigure, snapshot.keepAwakeEnabled, revision == snapshot.controlRevision else {
                if hasConfirmedSleep { terminate() } else { showProblem(snapshot.sleepBlockedExternally) }
                return
            }
            stopForQuit { [weak self] success in
                guard let self else { return }
                if success { terminate() } else { showProblem(self.snapshot.sleepBlockedExternally) }
            }
        }
    }
}
