import AppKit
import ContinuumCore
import Foundation

extension IntegrationChecks {
    @MainActor static func checkQuickSessions() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for minutes in 0...SessionDuration.maximumMinutes {
            let duration = try decoder.decode(SessionDuration.self, from: Data(String(minutes).utf8))
            let encoded = try encoder.encode(duration)
            precondition(encoded == Data(String(minutes).utf8) && duration.rawValue == minutes)
            if minutes > 0 {
                let timer = SessionTimer(duration: duration, now: 100)!
                precondition(timer.remaining(at: 100) == 60 * minutes)
                precondition(timer.remaining(at: 100 + Double(minutes * 60)) == 0)
                precondition(timer.matches(duration) && (timer.extended(at: 101) != nil) == (minutes <= 450))
            }
        }
        for invalid in ["-1", "481", "1.2", "null", "99999999999999999999999999"] {
            precondition((try? decoder.decode(SessionDuration.self, from: Data(invalid.utf8))) == nil)
        }
        for invalid in ["", "0", "00", "-1", "1.2", "1 2", "+19", "四", "481", String(repeating: "9", count: 80)] {
            precondition(SessionDuration(userEntry: invalid) == nil)
        }
        let custom = SessionDuration(userEntry: " 75 ")!
        precondition(custom.title == "75 分钟" && SessionDuration.twoHours.title == "2 小时")
        let request = HelperRequest.startTimed(custom)
        let decoded = try decoder.decode(HelperRequest.self, from: encoder.encode(request))
        precondition(request == decoded)

        let hardware = TestHardware()
        let engine = ProtectionEngine(io: hardware)
        let regular = SessionPolicy(duration: .unlimited, requiresAC: true)
        _ = engine.perform(.setRestoreAfterReboot(true))
        _ = engine.perform(.setSessionPolicy(regular))
        precondition(engine.perform(.startTimed(.unlimited)).error != nil)
        hardware.ac = false
        precondition(engine.perform(request).error != nil && hardware.writes.isEmpty)
        hardware.ac = true
        let active = engine.perform(request).snapshot
        precondition(active.sessionPolicy == SessionPolicy(duration: custom, requiresAC: true))
        precondition(active.temporarySession == true && active.remainingSeconds == 4500)
        precondition(active.statusText == "临时运行中" && hardware.stored?.sessionPolicy == regular)
        precondition(engine.perform(.startTimed(.hour)).error != nil && engine.snapshot.remainingSeconds == 4500)
        hardware.elapsed += 20
        let extended = engine.perform(.extendSession).snapshot
        precondition(extended.remainingSeconds == 6280 && extended.temporarySession == true)
        let resumed = ProtectionEngine(io: hardware)
        precondition(resumed.snapshot.remainingSeconds == 6280 && resumed.snapshot.temporarySession == true)
        hardware.elapsed += 6280
        resumed.tick()
        precondition(!hardware.disabled && resumed.snapshot.temporarySession == false)
        precondition(resumed.snapshot.sessionPolicy == regular && hardware.stored?.temporaryDuration == nil)
        precondition(resumed.perform(.setKeepAwake(true)).snapshot.remainingSeconds == nil)
        _ = resumed.perform(.setKeepAwake(false))
        _ = resumed.perform(request)
        hardware.bootID = "second"
        let rebooted = ProtectionEngine(io: hardware)
        precondition(!hardware.disabled && rebooted.snapshot.lastSessionEnd == .restart)
        precondition(rebooted.snapshot.sessionPolicy == regular)
        let saved = SessionPolicy(duration: custom, requiresAC: true)
        _ = rebooted.perform(.setSessionPolicy(saved))
        _ = rebooted.perform(.startTimed(.halfHour))
        precondition(rebooted.perform(.setKeepAwake(false)).snapshot.sessionPolicy == saved)
        precondition(rebooted.perform(.setKeepAwake(true)).snapshot.remainingSeconds == 4500)
        _ = rebooted.perform(.setKeepAwake(false))
        hardware.temperature = 95
        let hot = rebooted.perform(request).snapshot
        precondition(!hot.keepAwakeEnabled && hot.safetyReason == "overTemperature" && hot.sessionPolicy == saved)

        let channel = TestChannel()
        let client = AppModel(monitor: false) { channel }
        var idle = active
        idle.keepAwakeEnabled = false
        idle.sessionPolicy = regular
        idle.temporarySession = nil
        client.refresh()
        channel.reply(idle)
        client.setDuration(custom)
        client.startTimed(.hour)
        precondition(channel.requests == [.snapshot], "legacy helper received unsupported duration")
        idle.temporarySession = false
        client.refresh()
        channel.reply(idle)
        client.startTimed(.unlimited)
        client.startTimed(custom)
        client.startTimed(.hour)
        precondition(channel.requests == [.snapshot, .snapshot, request])
        channel.reply(active)
        client.startTimed(.hour)
        precondition(channel.requests.count == 3)
        print("Custom duration and one-off session checks passed")
    }

    @MainActor static func checkNativeMenu() {
        let channel = TestChannel()
        let model = AppModel(monitor: false) { channel }
        let device = TestHardware()
        let engine = ProtectionEngine(io: device)
        model.refresh()
        channel.reply(engine.snapshot)
        var opened = 0
        let menu = quickSessionMenu(model: model) { opened += 1 }
        func select(_ title: String, from menu: NSMenu) {
            let index = menu.indexOfItem(withTitle: title)
            precondition(index >= 0 && menu.items[index].isEnabled)
            menu.performActionForItem(at: index)
        }
        let english = Bundle.main.preferredLocalizations.first == "en"
        select(english ? "Run for 30 min" : "临时运行 30 分钟", from: menu)
        precondition(channel.requests.last == .startTimed(.halfHour))
        channel.reply(engine.perform(channel.requests.last!).snapshot)
        select(english ? "Run for 1 hr" : "临时运行 1 小时", from: menu)
        precondition(channel.requests.count == 2, "stale menu replaced a running task")
        let active = quickSessionMenu(model: model) {}
        select(english ? "Add 30 min" : "延长 30 分钟", from: active)
        channel.reply(engine.perform(channel.requests.last!).snapshot)
        precondition(model.snapshot.remainingSeconds == 3600)
        select(english ? "Stop Keep Awake" : "停止合盖模式", from: active)
        precondition(channel.requests.last == .extendSession, "old menu stopped a changed session")
        select(english ? "Stop Keep Awake" : "停止合盖模式", from: quickSessionMenu(model: model) {})
        channel.reply(engine.perform(channel.requests.last!).snapshot)
        precondition(!model.snapshot.keepAwakeEnabled && !device.disabled)
        select(english ? "Open Details" : "打开详情", from: menu)
        precondition(opened == 1)
        print("Native quick-menu actions passed")
    }
}
