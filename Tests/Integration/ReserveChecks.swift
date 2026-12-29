import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkReserve() throws {
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        precondition(engine.snapshot.batteryReserve == 20)
        for invalid in [-1, 0, 10, 19, 22, 79, 81, 101] {
            precondition(engine.perform(.setBatteryReserve(invalid)).error != nil)
            precondition(engine.snapshot.batteryLimit == 20)
        }
        for percent in SafetyController.batteryReserves {
            precondition(engine.perform(.setBatteryReserve(percent)).snapshot.batteryLimit == percent)
            var safety = SafetyController(batteryReserve: percent)
            _ = safety.requestEnable(at: 0)
            let boundary = SensorSample(batteryPercent: Double(percent), hottestTemperature: 65)
            let below = SensorSample(batteryPercent: Double(percent) - 0.1, hottestTemperature: 65)
            precondition(safety.ingest(boundary, at: 1) == .none)
            precondition(safety.ingest(below, at: 2) == .forceSleepEnabled)
        }
        device.saveFails = true
        precondition(engine.perform(.setBatteryReserve(35)).error != nil)
        precondition(engine.snapshot.batteryLimit == 80)
        device.saveFails = false
        device.battery = 45
        device.temperature = 78
        _ = engine.perform(.setBatteryReserve(40))
        let active = engine.perform(.setKeepAwake(true)).snapshot
        precondition(active.keepAwakeEnabled && !active.batteryTooLow)
        precondition(!LimitChange.battery(45).wouldEnd(active))
        precondition(LimitChange.battery(50).wouldEnd(active))
        precondition(LimitChange.temperature(78).wouldEnd(active))
        precondition(!LimitChange.temperature(79).wouldEnd(active))
        let restart = ProtectionEngine(io: device)
        precondition(restart.snapshot.batteryLimit == 40 && restart.snapshot.keepAwakeEnabled)
        let stopped = restart.perform(.setBatteryReserve(50)).snapshot
        precondition(!device.disabled && !stopped.keepAwakeEnabled && stopped.batteryTooLow)
        precondition(stopped.safetyReason == "lowBattery" && stopped.events?.first?.batteryReserve == 50)
        _ = restart.perform(.setBatteryReserve(25))
        let latest = ProtectionEngine(io: device)
        precondition(latest.snapshot.batteryLimit == 25 && latest.snapshot.events?.first?.batteryReserve == 50)
        let event = latest.snapshot.events!.first!
        precondition(EventAlert(event)?.title.contains("50%") == true)
        precondition(!LimitChange.battery(80).wouldEnd(latest.snapshot))
        let json = try JSONEncoder().encode(event)
        var legacy = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        legacy.removeValue(forKey: "batteryReserve")
        let older = try JSONDecoder().decode(ProtectionEvent.self, from: JSONSerialization.data(withJSONObject: legacy))
        precondition(EventAlert(older)?.title.contains("20%") == true)

        let channel = TestChannel()
        let model = AppModel(monitor: false) { channel }
        model.refresh()
        channel.reply(stopped)
        precondition(!model.canToggleSession && model.startBlocker?.contains("50%") == true)
        LimitChange.battery(25).apply(to: model)
        precondition(channel.requests.last == .setBatteryReserve(25))
        channel.reply(latest.snapshot)
        precondition(model.startBlocker == nil && !model.canToggleSession, "lowering the reserve bypassed the latch")
        model.acknowledgeSafety()
        channel.reply(latest.perform(.acknowledgeSafety).snapshot)
        precondition(model.canToggleSession && model.snapshot.batteryLimit == 25)
        print("Battery reserve, threshold confirmation, and historical event checks passed")
    }
}
