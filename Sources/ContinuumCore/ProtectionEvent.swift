import Foundation

/// A bounded, device-local history. No usernames, process names, or hardware identifiers.
public struct ProtectionEvent: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: Codable, Equatable, Sendable {
        case started(SessionPolicy)
        case ended(SessionEndReason)
        case protection(SafetyReason)
    }

    public static let limit = 20

    public let id: UUID
    public let date: Date
    public let kind: Kind
    public let batteryPercent: Double?
    public let hottestTemperature: Double?
    public let thermalLimit: Double
    public let batteryReserve: Int?
    public let elapsedSeconds: Int?
    public var recoveredAt: Date?

    public init(date: Date, kind: Kind, sample: SensorSample, thermalLimit: Double,
                batteryReserve: Int? = nil, elapsedSeconds: Int? = nil) {
        id = UUID()
        self.date = date
        self.kind = kind
        batteryPercent = sample.batteryPercent
        hottestTemperature = sample.hottestTemperature
        self.thermalLimit = thermalLimit
        self.batteryReserve = batteryReserve
        self.elapsedSeconds = elapsedSeconds
    }
}
