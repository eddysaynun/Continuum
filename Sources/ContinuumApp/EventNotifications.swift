import Combine
import ContinuumCore
import Foundation
import UserNotifications

extension SafetyReason {
    func title(reserve: Int?) -> String {
        switch self {
        case .lowBattery: return "电量低于 \(reserve ?? SafetyController.batteryLimit)%"
        case .overTemperature: return "温度达到保护阈值"
        case .sensorUnavailable: return "关键传感器数据不可用"
        case .stateVerificationFailed: return "休眠状态验证失败"
        }
    }
}

extension SessionEndReason {
    var title: String {
        switch self {
        case .manual: return "手动结束"
        case .timeLimit: return "定时结束"
        case .unplugged: return "已断开电源"
        case .powerUnavailable: return "无法确认供电状态"
        case .restart: return "重启后未继续运行"
        }
    }
}

struct EventAlert: Equatable {
    let id: UUID
    let title: String
    let body: String

    init?(_ event: ProtectionEvent) {
        id = event.id
        switch event.kind {
        case .started, .ended(.manual), .ended(.restart):
            return nil
        case .ended(let reason):
            title = "合盖模式已结束"
            body = reason.title + "，已允许系统休眠。"
        case .protection(let reason):
            title = reason.title(reserve: event.batteryReserve)
            body = event.recoveredAt == nil
                ? "休眠尚未恢复，请保持屏幕打开。服务会自动重试。"
                : "已恢复系统休眠。重新开启前，请在 Continuum 中确认。"
        }
    }
}

@MainActor protocol NotificationDelivery {
    func authorize(_ completion: @escaping @MainActor @Sendable (Bool) -> Void)
    func post(_ alert: EventAlert, completion: @escaping @MainActor @Sendable (Bool) -> Void)
}

private final class MacNotificationDelivery: NSObject, NotificationDelivery, UNUserNotificationCenterDelegate {
    private var center: UNUserNotificationCenter {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        return center
    }

    func authorize(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard Bundle.main.bundleIdentifier != nil else { completion(false); return }
        center.requestAuthorization(options: [.alert]) { allowed, error in
            Task { @MainActor in completion(allowed && error == nil) }
        }
    }

    func post(_ alert: EventAlert, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        guard Bundle.main.bundleIdentifier != nil else { completion(false); return }
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.body
        let request = UNNotificationRequest(identifier: alert.id.uuidString, content: content, trigger: nil)
        center.add(request) { error in
            Task { @MainActor in completion(error == nil) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                             willPresent notification: UNNotification,
                                             withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list])
    }
}

@MainActor
final class EventNotifications: ObservableObject {
    @Published private(set) var enabled: Bool
    @Published private(set) var requesting = false
    @Published private(set) var problem: String?

    private let delivery: NotificationDelivery
    private let defaults: UserDefaults
    private let preference = "notifyAutomaticEnds"
    private var initialized = false
    private var latest: ProtectionEvent?

    init(delivery: NotificationDelivery? = nil, defaults: UserDefaults = .standard) {
        self.delivery = delivery ?? MacNotificationDelivery()
        self.defaults = defaults
        enabled = defaults.bool(forKey: preference)
    }

    func setEnabled(_ value: Bool) {
        guard !requesting else { return }
        problem = nil
        if !value {
            enabled = false
            defaults.set(false, forKey: preference)
            return
        }
        requesting = true
        delivery.authorize { [weak self] allowed in
            guard let self else { return }
            self.requesting = false
            self.enabled = allowed
            self.defaults.set(allowed, forKey: self.preference)
            if !allowed { self.problem = "请在系统设置的“通知”中允许 Continuum 发送通知。" }
        }
    }

    func observe(_ snapshot: RuntimeSnapshot, now: Date = Date()) {
        guard let events = snapshot.events else { return }
        let event = events.first
        defer {
            latest = event
            initialized = true
        }
        // Establish a baseline on launch. A repeated poll or a reconnect must not
        // replay history. A pending recovery becoming verified updates the same alert.
        guard initialized, enabled, let event, event != latest,
              let alert = EventAlert(event) else { return }
        let age = now.timeIntervalSince(event.recoveredAt ?? event.date)
        guard snapshot.sleepRecoveryPending == true || (0...120).contains(age) else { return }
        delivery.post(alert) { [weak self] posted in
            guard let self, self.enabled else { return }
            self.problem = posted ? nil : "通知发送失败，请检查系统通知设置。"
        }
    }
}
