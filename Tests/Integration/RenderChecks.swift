import AppKit
import ContinuumCore
import SwiftUI

extension IntegrationChecks {
    /// Host the real views off screen with an in-memory channel. Never open or install the app.
    @MainActor static func render(to directory: URL) throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        checkNativeMenu()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let channel = TestChannel()
        let suite = "com.edward.continuum.preview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(monitor: false, defaults: defaults,
                             loginItems: LoginItemManager(directory: directory)) { channel }

        @MainActor func capture<Content: View>(_ name: String, _ content: Content,
                                              size: NSSize? = nil, dark: Bool = false) throws {
            let hosting = NSHostingView(rootView: content.environment(\.colorScheme, dark ? .dark : .light))
            let target = size ?? hosting.fittingSize
            let rect = NSRect(origin: .zero, size: target)
            let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            hosting.sizingOptions = []
            window.contentView = hosting
            hosting.frame = rect
            hosting.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            guard target.width > 0, target.height > 0,
                  let bitmap = hosting.bitmapImageRepForCachingDisplay(in: rect) else {
                throw CocoaError(.fileWriteUnknown)
            }
            hosting.cacheDisplay(in: rect, to: bitmap)
            guard let data = bitmap.representation(using: .png, properties: [:]), data.count > 2_000 else {
                throw CocoaError(.fileWriteUnknown)
            }
            try data.write(to: directory.appendingPathComponent(name + ".png"))
            print("Rendered \(name) at \(Int(target.width)) × \(Int(target.height)) pt")
            window.close()
        }

        let mainSize = NSSize(width: 760, height: 370)
        let minimum = NSSize(width: 740, height: 360)
        var sample = RuntimeSnapshot(batteryPercent: 82, onACPower: true, hottestTemperature: 54,
                                     fanRPM: 2300, helperConnected: true)
        sample.sessionPolicy = SessionPolicy()
        sample.batteryReserve = 20
        sample.temporarySession = false
        sample.events = []
        @MainActor func emit() {
            model.refresh()
            channel.reply(sample)
        }
        emit()
        try capture("ready", DetailWindow(model: model), size: mainSize)
        sample.sessionPolicy?.duration = SessionDuration(rawValue: 75)!
        emit()
        try capture("custom", DetailWindow(model: model), size: minimum, dark: true)
        try capture("duration-editor", DurationPicker(model: model, duration: .hour, editing: .constant(true))
            .frame(width: 296).padding().background(Color(nsColor: .windowBackgroundColor)))
        sample.sessionPolicy?.duration = .hour
        emit()
        try capture("menu", MenuPopover(model: model, showDetails: {}))
        try capture("settings", ContinuumSettings(model: model))
        try capture("empty", DetailWindow(model: model, selection: DetailSelection(page: .events)), size: minimum)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        sample.keepAwakeEnabled = true
        sample.batteryReserve = 35
        sample.remainingSeconds = 2_124
        sample.canExtendSession = true
        sample.sessionPolicy?.requiresAC = true
        for index in -900...300 {
            let t = Double(index)
            sample.sampledAt = base.addingTimeInterval(t * 3)
            sample.hottestTemperature = (96...115).contains(index) ? nil :
                57 + 8 * sin(t / 17) + 1.8 * sin(t / 2.2) + 18 * exp(-pow((t - 150) / 15, 2))
            sample.fanRPM = Int(2550 + 350 * sin(t / 17))
            sample.batteryPercent = 82 + floor(t / 30)
            emit()
        }
        try capture("overview", DetailWindow(model: model), size: mainSize)
        try capture("active", DetailWindow(model: model), size: minimum, dark: true)
        sample.temporarySession = true
        emit()
        try capture("menu-active", MenuPopover(model: model, showDetails: {}), dark: true)
        try capture("trends", DetailWindow(model: model, selection: DetailSelection(page: .trends)), size: mainSize)
        try capture("trends-dark", DetailWindow(model: model, selection: DetailSelection(page: .trends)), size: minimum, dark: true)
        let wholeHour = DetailSelection(page: .trends, range: .hour)
        let repeats = ProcessInfo.processInfo.environment["CONTINUUM_PROFILE"] == "1" ? 5 : 1
        for _ in 0..<repeats {
            let start = ContinuousClock.now
            try capture("hour", DetailWindow(model: model, selection: wholeHour), size: mainSize)
            print("Hour chart render", ContinuousClock.now - start)
        }
        for metric in [HardwareMetric.fan, .battery] {
            var selection = DetailSelection(range: .hour)
            selection.showTrend(metric)
            try capture(metric == .fan ? "fan" : "battery", DetailWindow(model: model, selection: selection), size: mainSize)
        }
        let kinds: [ProtectionEvent.Kind] = [.protection(.overTemperature), .started(SessionPolicy(duration: .hour)),
                                             .ended(.unplugged), .started(SessionPolicy(requiresAC: true)),
                                             .ended(.timeLimit)]
        sample.events = kinds.enumerated().map { index, kind in
            var event = ProtectionEvent(date: base.addingTimeInterval(Double(-index * 1200)), kind: kind,
                                        sample: SensorSample(batteryPercent: 83, hottestTemperature: index == 0 ? 86.2 : 59.1),
                                        thermalLimit: 85)
            if index == 0 { event.recoveredAt = base.addingTimeInterval(3) }
            return event
        }
        sample.keepAwakeEnabled = false
        sample.temporarySession = false
        sample.remainingSeconds = nil
        sample.canExtendSession = nil
        emit()
        try capture("events", DetailWindow(model: model, selection: DetailSelection(page: .events)),
                    size: NSSize(width: 760, height: 426))
        sample.safetyReason = "overTemperature"
        sample.sleepRecoveryPending = true
        sample.events?[0].recoveredAt = nil
        emit()
        try capture("pending", MenuPopover(model: model, showDetails: {}))
        sample.sleepRecoveryPending = false
        emit()
        try capture("safety", DetailWindow(model: model), size: mainSize, dark: true)
        sample.safetyReason = nil
        sample.hottestTemperature = nil
        sample.fanRPM = nil
        sample.onACPower = false
        sample.batteryPercent = 18
        sample.sampledAt = base.addingTimeInterval(3_000)
        emit()
        try capture("on-battery", DetailWindow(model: model), size: minimum)
        sample.batteryPercent = 68
        sample.hottestTemperature = 46
        sample.sessionPolicy = SessionPolicy()
        sample.sleepObservation = SleepObservation(disabled: true, checkedAt: base)
        sample.sampledAt = base.addingTimeInterval(3_003)
        emit()
        try capture("external", MenuPopover(model: model, showDetails: {}))
        try capture("diagnostics", DiagnosticsView(model: model))
        if model.commandPending { channel.reply(sample) }
        channel.disconnected?()
        try capture("diagnostics-offline", DiagnosticsView(model: model), dark: true)
        try capture("offline", DetailWindow(model: model), size: mainSize)
    }
}
