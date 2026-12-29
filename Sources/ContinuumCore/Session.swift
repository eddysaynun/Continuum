import Foundation

/// Persist and transmit whole minutes, preserving the original preset encoding.
/// Zero is reserved for an explicit unlimited preference, never a quick session.
public struct SessionDuration: RawRepresentable, Codable, Hashable, Sendable {
    public static let maximumMinutes = 480
    public static let unlimited = SessionDuration(minutes: 0)
    public static let fifteenMinutes = SessionDuration(minutes: 15)
    public static let halfHour = SessionDuration(minutes: 30)
    public static let hour = SessionDuration(minutes: 60)
    public static let twoHours = SessionDuration(minutes: 120)
    public static let fourHours = SessionDuration(minutes: 240)
    public static let eightHours = SessionDuration(minutes: maximumMinutes)
    public static let presets: [Self] = [.unlimited, .fifteenMinutes, .halfHour, .hour, .twoHours, .fourHours, .eightHours]

    public let rawValue: Int
    private init(minutes: Int) { rawValue = minutes }

    public init?(rawValue: Int) {
        guard (0...Self.maximumMinutes).contains(rawValue) else { return nil }
        self.init(minutes: rawValue)
    }

    public init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        let minutes = try value.decode(Int.self)
        guard let duration = Self(rawValue: minutes) else {
            throw DecodingError.dataCorruptedError(in: value, debugDescription: "Invalid session duration")
        }
        self = duration
    }

    public func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        try value.encode(rawValue)
    }
}

public struct SessionPolicy: Codable, Equatable, Sendable {
    public var duration: SessionDuration
    public var requiresAC: Bool

    public init(duration: SessionDuration = .unlimited, requiresAC: Bool = false) {
        self.duration = duration
        self.requiresAC = requiresAC
    }
}

public enum SessionEndReason: String, Codable, Sendable {
    case manual
    case timeLimit
    case unplugged
    case powerUnavailable
    case restart
}
