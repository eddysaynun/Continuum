import ContinuumCore
import Foundation

enum MenuBarDisplay: String, CaseIterable {
    case icon, temperature, remaining

    var title: String {
        switch self {
        case .icon: return localized("仅图标")
        case .temperature: return localized("温度")
        case .remaining: return localized("剩余时间")
        }
    }
}

func durationLabel(seconds: Int) -> String {
    if seconds < 60 { return localized("%ld 秒", max(0, seconds)) }
    let minutes = seconds / 60
    if minutes < 60 { return localized("%ld 分钟", minutes) }
    let rest = minutes % 60
    return localized("%ld 小时", minutes / 60) + (rest == 0 ? "" : " " + localized("%ld 分钟", rest))
}

extension RuntimeSnapshot {
    var timeLabel: String {
        guard let seconds = remainingSeconds else { return localized("不限时") }
        if seconds <= 0 { return localized("正在结束") }
        let rounded = seconds < 60 ? seconds : ((seconds + 59) / 60) * 60
        return localized("剩余 %@", durationLabel(seconds: rounded))
    }

    var statusText: String {
        guard helperConnected else { return localized("保护服务未连接") }
        if sleepRecoveryPending == true { return localized("休眠恢复中") }
        if sleepCheckFailed == true { return localized("休眠状态未确认") }
        if sleepBlockedExternally { return localized("系统仍禁止休眠") }
        if safetyReason != nil { return localized("保护事件待确认") }
        if stateSaveFailed == true { return localized("设置保存失败") }
        if batteryTooLow { return SafetyReason.lowBattery.title(reserve: batteryReserve) }
        if tooHot { return localized("温度达到保护阈值") }
        if batteryPercent == nil || hottestTemperature == nil { return localized("等待读取传感器") }
        if keepAwakeEnabled { return localized(temporarySession == true ? "临时运行中" : "合盖运行中") }
        if let end = lastSessionEnd, end != .manual {
            return end == .unplugged ? localized("上次因断电结束") : end.title
        }
        return localized("已就绪")
    }

    var needsAttention: Bool {
        if sleepRecoveryPending == true || sleepCheckFailed == true || safetyReason != nil ||
            stateSaveFailed == true || sleepBlockedExternally { return true }
        guard helperConnected else { return false }
        return batteryPercent == nil || hottestTemperature == nil || batteryTooLow || tooHot
    }
}

struct MenuBarStatus: Equatable {
    let symbol: String
    let title: String
    let toolTip: String

    init(snapshot: RuntimeSnapshot, display: MenuBarDisplay) {
        var lines = ["Continuum · " + snapshot.statusText]
        if snapshot.helperConnected {
            if snapshot.keepAwakeEnabled {
                var time = snapshot.timeLabel
                if let elapsed = snapshot.elapsedSeconds { time += " · " + localized("已运行 %@", durationLabel(seconds: elapsed)) }
                lines.append(time)
            }
            lines.append([
                snapshot.hottestTemperature.map { HardwareMetric.temperature.format($0) },
                snapshot.fanRPM.map { HardwareMetric.fan.format(Double($0)) },
                snapshot.batteryPercent.map { HardwareMetric.battery.format($0) }
            ].compactMap { $0 }.joined(separator: " · "))
        }
        toolTip = lines.filter { !$0.isEmpty }.joined(separator: "\n")
        if !snapshot.helperConnected || snapshot.needsAttention {
            symbol = snapshot.helperConnected ? "exclamationmark.shield.fill" : "exclamationmark.circle"
            title = ""
            return
        }
        symbol = snapshot.keepAwakeEnabled ? "infinity.circle.fill" : "infinity.circle"
        switch display {
        case .icon:
            title = ""
        case .temperature:
            title = snapshot.hottestTemperature.map { String(format: "%.0f°", $0) } ?? ""
        case .remaining:
            if snapshot.keepAwakeEnabled, let remaining = snapshot.remainingSeconds {
                title = remaining < 60 ? localized("%ld秒", max(remaining, 0)) : localized("%ld分", (remaining + 59) / 60)
            } else {
                title = ""
            }
        }
    }
}
