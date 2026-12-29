import Foundation

/// Only these presets may cross the helper boundary. A zero duration means no timer.
public enum SessionDuration: Int, Codable, CaseIterable, Sendable {
    case unlimited = 0
    case fifteenMinutes = 15
    case halfHour = 30
    case hour = 60
    case twoHours = 120
    case fourHours = 240
    case eightHours = 480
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
