import ContinuumCore
import Foundation

/// A timer is meaningful only in its original boot session. Wall clock changes
/// have no effect. Extensions increase the original allowance, not the start time.
struct SessionTimer: Codable {
    let started: TimeInterval
    private(set) var minutes: Int
    private static let maximum = SessionDuration.eightHours.rawValue
    private static let increment = SessionDuration.halfHour.rawValue

    init?(duration: SessionDuration, now: TimeInterval) {
        guard duration != .unlimited else { return nil }
        started = now
        minutes = duration.rawValue
    }

    func matches(_ duration: SessionDuration) -> Bool {
        duration != .unlimited && minutes >= duration.rawValue && minutes <= Self.maximum &&
            (minutes - duration.rawValue).isMultiple(of: Self.increment)
    }

    func remaining(at now: TimeInterval) -> Int {
        guard started.isFinite, started >= 0, now >= started,
              (1...Self.maximum).contains(minutes) else { return 0 }
        let remaining = Double(minutes * 60) - (now - started)
        return remaining > 0 ? Int(ceil(remaining)) : 0
    }

    func extended(at now: TimeInterval) -> SessionTimer? {
        guard remaining(at: now) > 0, minutes <= Self.maximum - Self.increment else { return nil }
        var timer = self
        timer.minutes += Self.increment
        return timer
    }
}
