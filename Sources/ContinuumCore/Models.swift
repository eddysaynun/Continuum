import Foundation
import CHIDSensors

public struct TemperatureReading: Codable, Equatable, Sendable {
    public let name: String
    public let celsius: Double

    public init(name: String, celsius: Double) {
        self.name = name
        self.celsius = celsius
    }
}

public enum SensorError: LocalizedError {
    case unavailable

    public var errorDescription: String? {
        "Temperature sensors are unavailable on this Mac."
    }
}

public enum TemperatureSensors {
    public static func hottest() throws -> Double {
        let value = continuum_hottest_temperature()
        guard value > 0 else { throw SensorError.unavailable }
        return value
    }

    public static func read() throws -> [TemperatureReading] {
        var buffer = Array(
            repeating: ContinuumTemperatureReading(),
            count: 256
        )
        let count = continuum_read_temperatures(&buffer, buffer.count)
        guard count >= 0 else { throw SensorError.unavailable }
        return buffer.prefix(Int(count)).map { reading in
            let name = withUnsafeBytes(of: reading.name) { rawBuffer in
                String(cString: rawBuffer.baseAddress!.assumingMemoryBound(to: CChar.self))
            }
            return TemperatureReading(name: name, celsius: reading.celsius)
        }
    }
}

public struct PowerReading: Codable, Equatable, Sendable {
    public let percent: Double
    public let onACPower: Bool
}

public enum PowerSensors {
    public static func read() throws -> PowerReading {
        var reading = ContinuumPowerReading()
        guard continuum_read_power(&reading) == 0 else { throw SensorError.unavailable }
        return PowerReading(percent: reading.percent, onACPower: reading.on_ac_power != 0)
    }
}

public enum FanMode: String, Codable, Equatable, Sendable {
    case automatic
    case fixed
}

public struct SleepObservation: Codable, Equatable, Sendable {
    public let disabled: Bool
    public let checkedAt: Date

    public init(disabled: Bool, checkedAt: Date) {
        self.disabled = disabled
        self.checkedAt = checkedAt
    }
}

public struct RuntimeSnapshot: Codable, Equatable, Sendable {
    /// Changes only when the service or its controlled state changes, never on a sensor poll.
    public var controlRevision: UUID?
    public var keepAwakeEnabled: Bool
    public var sampledAt: Date?
    public var batteryPercent: Double?
    public var onACPower: Bool?
    public var hottestTemperature: Double?
    public var fanRPM: Int?
    public var thermalLimit: Double
    public var batteryReserve: Int?
    public var batteryLimit: Int { batteryReserve ?? SafetyController.batteryLimit }
    public var batteryTooLow: Bool { batteryPercent.map { $0 < Double(batteryLimit) } ?? false }
    public var tooHot: Bool { hottestTemperature.map { $0 >= thermalLimit } ?? false }
    public var safetyReason: String?
    public var sleepRecoveryPending: Bool?
    public var sleepObservation: SleepObservation?
    public var sleepCheckFailed: Bool?
    public var sleepBlockedExternally: Bool {
        helperConnected && !keepAwakeEnabled && sleepRecoveryPending != true && sleepObservation?.disabled == true
    }
    public var stateSaveFailed: Bool?
    public var sessionPolicy: SessionPolicy?
    public var temporarySession: Bool?
    public var elapsedSeconds: Int?
    public var remainingSeconds: Int?
    public var canExtendSession: Bool?
    public var events: [ProtectionEvent]?
    public var lastSessionEnd: SessionEndReason? {
        guard case .ended(let reason) = events?.first?.kind else { return nil }
        return reason
    }
    public var mayPreventSleep: Bool {
        keepAwakeEnabled || sleepRecoveryPending == true || sleepBlockedExternally || sleepCheckFailed == true
    }
    public var helperConnected: Bool
    public var restoreAfterReboot: Bool
    public var fanControlAvailable: Bool
    public var fanControlReason: String?
    public var fanMode: FanMode

    public init(
        keepAwakeEnabled: Bool = false,
        batteryPercent: Double? = nil,
        onACPower: Bool? = nil,
        hottestTemperature: Double? = nil,
        fanRPM: Int? = nil,
        thermalLimit: Double = 85,
        safetyReason: String? = nil,
        helperConnected: Bool = false,
        restoreAfterReboot: Bool = false,
        fanControlAvailable: Bool = false,
        fanControlReason: String? = "Manual fan control is unavailable on this Mac.",
        fanMode: FanMode = .automatic
    ) {
        self.keepAwakeEnabled = keepAwakeEnabled
        self.batteryPercent = batteryPercent
        self.onACPower = onACPower
        self.hottestTemperature = hottestTemperature
        self.fanRPM = fanRPM
        self.thermalLimit = thermalLimit
        self.safetyReason = safetyReason
        self.helperConnected = helperConnected
        self.restoreAfterReboot = restoreAfterReboot
        self.fanControlAvailable = fanControlAvailable
        self.fanControlReason = fanControlReason
        self.fanMode = fanMode
    }
}

public enum HelperRequest: Codable, Equatable, Sendable {
    case snapshot
    case inspectStatus
    case setKeepAwake(Bool)
    case startTimed(SessionDuration)
    case acknowledgeSafety
    case setThermalLimit(Double)
    case setBatteryReserve(Int)
    case setRestoreAfterReboot(Bool)
    case setSessionPolicy(SessionPolicy)
    case extendSession
    case clearEvents
    case setFanMode(FanMode, rpm: Int?)
}

/// Mutations from a matching app carry the revision the user saw. Read-only
/// polling and legacy clients retain the original HelperRequest encoding.
public struct ConditionalRequest: Codable, Equatable, Sendable {
    public let request: HelperRequest
    public let revision: UUID

    public init(_ request: HelperRequest, revision: UUID) {
        self.request = request
        self.revision = revision
    }
}

public struct HelperResponse: Codable, Equatable, Sendable {
    public let snapshot: RuntimeSnapshot
    public let error: String?

    public init(snapshot: RuntimeSnapshot, error: String? = nil) {
        self.snapshot = snapshot
        self.error = error
    }
}

@objc public protocol ContinuumHelperProtocol {
    func perform(_ request: Data, withReply reply: @escaping @Sendable (Data) -> Void)
}
