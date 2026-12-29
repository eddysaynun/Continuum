import ContinuumCore
import Foundation

enum MenuBarDisplay: String, CaseIterable {
    case icon, temperature, remaining

    var title: String {
        switch self {
        case .icon: return "仅图标"
        case .temperature: return "温度"
        case .remaining: return "剩余时间"
        }
    }
}

extension RuntimeSnapshot {
    var timeLabel: String {
        guard let seconds = remainingSeconds else { return "不限时" }
        if seconds <= 0 { return "正在结束" }
        if seconds < 60 { return "剩余 \(seconds) 秒" }
        let minutes = (seconds + 59) / 60
        if minutes < 60 { return "剩余 \(minutes) 分钟" }
        let rest = minutes % 60
        return "剩余 \(minutes / 60) 小时" + (rest == 0 ? "" : " \(rest) 分钟")
    }

    var statusText: String {
        guard helperConnected else { return "保护服务未连接" }
        if sleepRecoveryPending == true { return "休眠恢复中" }
        if sleepBlockedExternally { return "系统仍禁止休眠" }
        if safetyReason != nil { return "保护事件待确认" }
        if stateSaveFailed == true { return "设置保存失败" }
        if let batteryPercent, batteryPercent < SafetyController.batteryLimit { return "电量过低" }
        if let hottestTemperature, hottestTemperature >= thermalLimit { return "温度达到保护阈值" }
        if batteryPercent == nil || hottestTemperature == nil { return "等待读取传感器" }
        if keepAwakeEnabled { return "合盖运行中" }
        if let end = lastSessionEnd, end != .manual {
            return end == .unplugged ? "上次因断电结束" : end.title
        }
        return "已就绪"
    }

    var needsAttention: Bool {
        if sleepRecoveryPending == true || safetyReason != nil || stateSaveFailed == true || sleepBlockedExternally { return true }
        guard helperConnected else { return false }
        guard let batteryPercent, let hottestTemperature else { return true }
        return batteryPercent < SafetyController.batteryLimit || hottestTemperature >= thermalLimit
    }
}

struct MenuBarStatus: Equatable {
    let symbol: String
    let title: String
    let toolTip: String

    init(snapshot: RuntimeSnapshot, display: MenuBarDisplay) {
        var lines = ["Continuum · " + snapshot.statusText]
        if snapshot.helperConnected {
            if snapshot.keepAwakeEnabled { lines.append(snapshot.timeLabel) }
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
                title = remaining < 60 ? "\(max(remaining, 0))秒" : "\((remaining + 59) / 60)分"
            } else {
                title = ""
            }
        }
    }
}
