import ContinuumCore
import Foundation

@MainActor private final class TestNotifications: NotificationDelivery {
    var allow = false
    var postSucceeds = true
    var requests = 0
    var received = [EventAlert]()

    func authorize(_ completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        requests += 1
        completion(allow)
    }

    func post(_ alert: EventAlert, completion: @escaping @MainActor @Sendable (Bool) -> Void) {
        received.append(alert)
        completion(postSucceeds)
    }
}

extension IntegrationChecks {
    @MainActor static func checkEvents() throws {
        let hardware = TestHardware()
        let engine = ProtectionEngine(io: hardware)
        let suite = "com.edward.continuum.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let delivery = TestNotifications()
        let notices = EventNotifications(delivery: delivery, defaults: defaults)
        func observe(_ engine: ProtectionEngine) {
            notices.observe(engine.snapshot, now: hardware.wallTime)
        }
        let timed = SessionPolicy(duration: .fifteenMinutes, requiresAC: true)
        _ = engine.perform(.setSessionPolicy(timed))
        observe(engine)
        _ = engine.perform(.setKeepAwake(true))
        hardware.elapsed += 900
        engine.tick()
        observe(engine)
        precondition(delivery.requests == 0 && delivery.received.isEmpty)
        precondition(engine.snapshot.events?.map(\.kind) == [.ended(.timeLimit), .started(timed)])
        notices.setEnabled(true)
        precondition(!notices.enabled && notices.problem != nil)
        delivery.allow = true
        notices.setEnabled(true)
        precondition(notices.enabled && notices.problem == nil)
        let relaunched = EventNotifications(delivery: delivery, defaults: defaults)
        precondition(relaunched.enabled)
        relaunched.observe(engine.snapshot, now: hardware.wallTime)
        observe(engine)
        precondition(delivery.received.isEmpty && delivery.requests == 2, "replayed history or reprompted")
        _ = engine.perform(.setKeepAwake(true))
        observe(engine)
        _ = engine.perform(.setKeepAwake(false))
        observe(engine)
        precondition(delivery.received.isEmpty, "sent a notification for a manual change")
        _ = engine.perform(.setKeepAwake(true))
        hardware.ac = false
        engine.tick()
        observe(engine)
        observe(engine)
        precondition(delivery.received.count == 1 && delivery.received.last?.body.contains("电源") == true)
        hardware.ac = true
        _ = engine.perform(.setKeepAwake(true))
        let count = engine.snapshot.events!.count
        hardware.elapsed += 10
        hardware.temperature = 86
        hardware.writeFails = true
        engine.tick()
        let event = engine.snapshot.events!.first!
        precondition(event.recoveredAt == nil && event.kind == .protection(.overTemperature))
        precondition(event.hottestTemperature == 86 && event.batteryPercent == 75 && event.thermalLimit == 85)
        precondition(event.date == hardware.wallTime && event.kind != .ended(.manual))
        precondition(engine.perform(.clearEvents).error != nil)
        observe(engine)
        precondition(delivery.received.count == 2 && delivery.received.last?.body.contains("尚未恢复") == true)
        let restart = ProtectionEngine(io: hardware)
        for _ in 0..<10 {
            hardware.elapsed += 3
            restart.tick()
            observe(restart)
        }
        precondition(delivery.received.count == 2 && restart.snapshot.events?.count == count + 1)
        hardware.writeFails = false
        restart.tick()
        observe(restart)
        observe(restart)
        let recovered = restart.snapshot.events!.first!
        precondition(recovered.id == event.id && recovered.recoveredAt == hardware.wallTime)
        precondition(delivery.received.count == 3 && delivery.received.last?.id == event.id)
        precondition(delivery.received.last?.body.contains("已恢复") == true)
        precondition(restart.perform(.clearEvents).error != nil)
        _ = restart.perform(.acknowledgeSafety)
        hardware.saveFails = true
        precondition(restart.perform(.clearEvents).error != nil && restart.snapshot.events?.first == recovered)
        hardware.saveFails = false
        hardware.temperature = 70
        precondition(restart.perform(.clearEvents).snapshot.events == [])
        precondition(hardware.stored?.events == [])
        observe(restart)
        _ = restart.perform(.setKeepAwake(true))
        hardware.elapsed += 900
        restart.tick()
        hardware.elapsed += 121
        observe(restart)
        precondition(delivery.received.count == 3, "sent stale alert after reconnect")
        delivery.postSucceeds = false
        _ = restart.perform(.setKeepAwake(true))
        hardware.elapsed += 900
        restart.tick()
        observe(restart)
        precondition(notices.problem != nil && delivery.received.count == 4)
        notices.setEnabled(false)
        precondition(!notices.enabled && notices.problem == nil)
        for _ in 0...ProtectionEvent.limit {
            _ = restart.perform(.setKeepAwake(true))
            hardware.elapsed += 900
            restart.tick()
            observe(restart)
        }
        let history = restart.snapshot.events!
        precondition(history.count == ProtectionEvent.limit && history == hardware.stored?.events)
        precondition(Set(history.map(\.id)).count == history.count)
        precondition(history.map(\.date) == history.map(\.date).sorted(by: >))
        precondition(delivery.received.count == 4)
        let latest = ProtectionEngine(io: hardware)
        precondition(latest.snapshot.events == history)
        let payload = try JSONEncoder().encode(latest.snapshot)
        let roundTrip = try JSONDecoder().decode(RuntimeSnapshot.self, from: payload)
        precondition(latest.snapshot == roundTrip)
        print("Event history and notification checks passed (isolated delivery)")
    }
}
