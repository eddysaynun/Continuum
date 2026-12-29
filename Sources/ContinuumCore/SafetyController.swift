import Foundation

public enum SafetyReason: String, Codable, Equatable, Sendable {
    case lowBattery
    case overTemperature
    case sensorUnavailable
    case stateVerificationFailed
}
public enum SafetyAction: Equatable, Sendable {
    case none
    case enableKeepAwake
    case restoreOriginalSleepState
    case forceSleepEnabled
}

public struct SensorSample: Equatable, Sendable {
    public let batteryPercent: Double?
    public let hottestTemperature: Double?

    public init(batteryPercent: Double?, hottestTemperature: Double?) {
        self.batteryPercent = batteryPercent.flatMap { (0...100).contains($0) ? $0 : nil }
        self.hottestTemperature = hottestTemperature.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    }
}

public struct SafetyController: Equatable, Sendable {
    public static let batteryLimit = 20
    public static let batteryReserves = Array(stride(from: batteryLimit, through: 80, by: 5))
    public static let minimumThermalLimit = 75.0
    public static let maximumThermalLimit = 90.0
    public static let staleInterval = 15.0

    public private(set) var keepAwakeRequested = false
    public private(set) var latchedReason: SafetyReason?
    public private(set) var thermalLimit: Double
    public private(set) var batteryReserve: Int

    private var monitoringStartedAt: TimeInterval?
    private var lastBatteryAt: TimeInterval?
    private var lastTemperatureAt: TimeInterval?

    public init(thermalLimit: Double = 85, batteryReserve: Int? = nil, latchedReason: SafetyReason? = nil) {
        self.thermalLimit = Self.clampedThermalLimit(thermalLimit)
        self.batteryReserve = batteryReserve.flatMap { Self.batteryReserves.contains($0) ? $0 : nil } ?? Self.batteryLimit
        self.latchedReason = latchedReason
    }

    public static func clampedThermalLimit(_ value: Double) -> Double {
        guard value.isFinite else { return 85 }
        return min(max(value, minimumThermalLimit), maximumThermalLimit)
    }

    public mutating func setBatteryReserve(_ percent: Int) {
        guard Self.batteryReserves.contains(percent) else { return }
        batteryReserve = percent
    }

    public mutating func setThermalLimit(_ value: Double) {
        thermalLimit = Self.clampedThermalLimit(value)
    }

    public mutating func requestEnable(at time: TimeInterval) -> SafetyAction {
        guard !keepAwakeRequested, latchedReason == nil else { return .none }
        keepAwakeRequested = true
        monitoringStartedAt = time
        lastBatteryAt = nil
        lastTemperatureAt = nil
        return .enableKeepAwake
    }

    public mutating func requestDisable() -> SafetyAction {
        guard keepAwakeRequested else { return .none }
        keepAwakeRequested = false
        monitoringStartedAt = nil
        return .restoreOriginalSleepState
    }

    public mutating func acknowledgeSafety() {
        latchedReason = nil
    }

    public mutating func ingest(_ sample: SensorSample, at time: TimeInterval) -> SafetyAction {
        if sample.batteryPercent != nil { lastBatteryAt = time }
        if sample.hottestTemperature != nil { lastTemperatureAt = time }
        guard keepAwakeRequested else { return .none }

        if let battery = sample.batteryPercent, battery < Double(batteryReserve) {
            return trip(.lowBattery)
        }
        if let temperature = sample.hottestTemperature, temperature >= thermalLimit {
            return trip(.overTemperature)
        }

        let start = monitoringStartedAt ?? time
        if time - (lastBatteryAt ?? start) >= Self.staleInterval ||
            time - (lastTemperatureAt ?? start) >= Self.staleInterval {
            return trip(.sensorUnavailable)
        }
        return .none
    }

    public mutating func stateVerificationFailed() -> SafetyAction {
        guard keepAwakeRequested else { return .none }
        return trip(.stateVerificationFailed)
    }

    private mutating func trip(_ reason: SafetyReason) -> SafetyAction {
        keepAwakeRequested = false
        latchedReason = reason
        monitoringStartedAt = nil
        return .forceSleepEnabled
    }
}

public enum BootPolicy {
    public static func shouldRestoreKeepAwake(
        wasActive: Bool,
        savedBootID: String,
        currentBootID: String,
        restoreAfterReboot: Bool,
        currentSleepDisabled: Bool
    ) -> Bool {
        guard wasActive, !savedBootID.isEmpty, !currentBootID.isEmpty,
              savedBootID != "unknown", currentBootID != "unknown" else { return false }
        // Upgrading from a formatted boot time to a boot UUID isn't proof of a reboot.
        if UUID(uuidString: currentBootID) != nil && UUID(uuidString: savedBootID) == nil { return false }
        return savedBootID == currentBootID ? currentSleepDisabled : restoreAfterReboot
    }
}
