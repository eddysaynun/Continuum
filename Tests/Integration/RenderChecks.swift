import AppKit
import ContinuumCore
import SwiftUI

extension IntegrationChecks {
    // A solid background can produce a valid, large PNG. Sample the interior for
    // contrasting ink instead of depending on a particular macOS font or accent color.
    @MainActor static func hasVisibleContent(_ bitmap: NSBitmapImageRep, rows: Range<Int>) -> Bool {
        var light = 0
        var dark = 0
        let margin = bitmap.pixelsWide / 24
        // Sparse empty states have no in-content navigation. Sample small text
        // closely enough that the grid can't step across an entire caption.
        for y in stride(from: rows.lowerBound, to: rows.upperBound, by: max(1, rows.count / 180)) {
            for x in stride(from: margin, to: bitmap.pixelsWide - margin, by: max(1, bitmap.pixelsWide / 300)) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.alphaComponent > 0.7 else { continue }
                let luma = 0.21 * color.redComponent + 0.72 * color.greenComponent + 0.07 * color.blueComponent
                if luma < 0.4 { dark += 1 }
                if luma > 0.6 { light += 1 }
                if light >= 5 && dark >= 5 { return true }
            }
        }
        return false
    }

    // Sample in points so the same checks work on Retina and non-Retina runners.
    @MainActor static func checkPlacement(_ name: String, bitmap: NSBitmapImageRep, size: NSSize) {
        let width = Int(size.width)
        let height = Int(size.height)
        func brightness(_ x: Int, _ y: Int) -> CGFloat {
            bitmap.colorAt(x: x * bitmap.pixelsWide / width, y: y * bitmap.pixelsHigh / height)!
                .usingColorSpace(.sRGB)!.brightnessComponent
        }
        let background = brightness(8, height / 2)
        func ink(_ x: Int, _ y: Int) -> Bool { abs(brightness(x, y) - background) > 0.15 }
        if name == "ready-accessible" {
            precondition(abs(brightness(260, 35) - background) < 0.01, "Expected a solid session background")
            precondition((14...18).contains { ink($0, 50) }, "Missing high-contrast session outline")
        } else if name == "menu-accessible" {
            // A solid popover must completely cover the bright test backdrop.
            precondition(brightness(8, 8) < 0.4, "Popover leaked its backdrop")
        } else if name == "empty" || name == "empty-dark" {
            var bounds = CGRect.null
            for y in stride(from: 12, to: height - 12, by: 2) {
                for x in stride(from: 16, to: width - 16, by: 2) where ink(x, y) {
                    bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
            precondition(!bounds.isNull && abs(bounds.midX - size.width / 2) < 10 &&
                         abs(bounds.midY - size.height / 2) < 12, "Off-center history: \(bounds)")
        } else if name.hasPrefix("diagnostics-") && name != "diagnostics-offline" {
            // The area to the right of the timestamp and above Done must be clear.
            for y in (height - 72)..<(height - 48) {
                for x in (width - 112)..<(width - 24) {
                    precondition(!ink(x, y), "A diagnostic value overlaps the footer at \(x), \(y)")
                }
            }
        }
    }

    /// Host the real views off screen with an in-memory channel. Never open or install the app.
    @MainActor static func render(to directory: URL) throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        checkReadingContrast()
        checkLocalizedUI(english: CommandLine.arguments.contains("(en)"))
        checkNativeMenu()
        checkPopoverDismissal()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let channel = TestChannel()
        let suite = "com.edward.continuum.preview.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(monitor: false, defaults: defaults,
                             loginItems: LoginItemManager(directory: directory)) { channel }

        @MainActor func capture<Content: View>(_ name: String, _ content: Content,
                                              size: NSSize? = nil, dark: Bool = false,
                                              highContrast: Bool = false) throws {
            // A live NSPopover supplies the backdrop. A borderless off-screen host has none.
            let hosting = NSHostingView(rootView: content
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light)
                // Changing NSWindow.appearance alone doesn't change SwiftUI's accessibility flags.
                .environment(\.useSolidSurfaces, highContrast)
                .environment(\.appearsActive, true))
            let target = size ?? hosting.fittingSize
            let rect = NSRect(origin: .zero, size: target)
            let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            if highContrast {
                window.appearance = NSAppearance(named: dark ? .accessibilityHighContrastDarkAqua : .accessibilityHighContrastAqua)
            } else {
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            }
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
            checkPlacement(name, bitmap: bitmap, size: target)
            let height = bitmap.pixelsHigh
            let zones = name.hasPrefix("settings") ? [0..<(height / 2), (height / 2)..<height] : [0..<height]
            for zone in zones {
                precondition(hasVisibleContent(bitmap, rows: zone), "Blank view: \(name) in rows \(zone)")
            }
            guard let data = bitmap.representation(using: .png, properties: [:]), data.count > 2_000 else {
                throw CocoaError(.fileWriteUnknown)
            }
            try data.write(to: directory.appendingPathComponent(name + ".png"))
            print("Rendered \(name) at \(Int(target.width)) × \(Int(target.height)) pt")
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
        // A short window must scroll instead of squeezing the panels beneath their last row.
        for narrow in [false, true] {
            let columns = DetailWindow(model: model).overviewControls(narrow: narrow)
            let controls = NSHostingController(rootView: columns)
            let width = narrow ? DetailWindow.minimumSize.width - 32 : minimum.width - 40
            let required = controls.sizeThatFits(in: NSSize(width: width, height: 80))
            let groupHeight: CGFloat = 3 * 28 + 3 * 6 + 14
            precondition(required.height >= groupHeight * (narrow ? 2 : 1), "Clipped controls: \(required)")
        }
        try capture("ready", DetailWindow(model: model), size: mainSize)
        try checkDetailToolbar(model: model, to: directory)
        try capture("ready-narrow", DetailWindow(model: model), size: NSSize(width: 520, height: 540))
        try capture("ready-small", DetailWindow(model: model), size: DetailWindow.minimumSize)
        try capture("ready-accessible", DetailWindow(model: model).dynamicTypeSize(.accessibility5),
                    size: NSSize(width: 520, height: 600), highContrast: true)
        sample.sessionPolicy?.duration = SessionDuration(rawValue: 75)!
        emit()
        try capture("custom", DetailWindow(model: model), size: minimum, dark: true)
        try capture("duration-editor", DurationPicker(model: model, duration: .hour, editing: .constant(true))
            .frame(width: 296).padding().background(Color(nsColor: .windowBackgroundColor)))
        sample.sessionPolicy?.duration = .hour
        emit()
        try capture("menu", MenuPopover(model: model) { _ in })
        try capture("menu-accessible", MenuPopover(model: model) { _ in }
            .dynamicTypeSize(.accessibility5).background(Color.white), dark: true, highContrast: true)
        try capture("settings", ContinuumSettings(model: model))
        try capture("settings-dark", ContinuumSettings(model: model), dark: true)
        try capture("settings-accessible", ContinuumSettings(model: model).dynamicTypeSize(.accessibility5),
                    highContrast: true)
        defaults.set(true, forKey: "notifyAutomaticEnds")
        let enabledChannel = TestChannel()
        let enabledAlerts = AppModel(monitor: false, defaults: defaults,
                                     loginItems: LoginItemManager(directory: directory)) { enabledChannel }
        enabledAlerts.refresh()
        enabledChannel.reply(sample)
        enabledAlerts.notices.setRemindBeforeEnd(true)
        try capture("settings-reminders", ContinuumSettings(model: enabledAlerts))
        sample.keepAwakeEnabled = true
        sample.sessionPolicy?.duration = .unlimited
        sample.elapsedSeconds = 3885
        emit()
        try capture("unlimited", MenuPopover(model: model) { _ in })
        sample.keepAwakeEnabled = false
        sample.sessionPolicy?.duration = .hour
        sample.elapsedSeconds = nil
        emit()
        let emptyHistory = DetailWindow(model: model, selection: DetailSelection(page: .events))
        try capture("empty", emptyHistory, size: minimum)
        try capture("empty-dark", emptyHistory, size: NSSize(width: 1000, height: 560), dark: true)
        try capture("trends-empty", DetailWindow(model: model, selection: DetailSelection(page: .trends)), size: minimum)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        sample.keepAwakeEnabled = true
        sample.batteryReserve = 35
        sample.remainingSeconds = 2_124
        sample.elapsedSeconds = 1476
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
        try capture("active-narrow", DetailWindow(model: model), size: NSSize(width: 520, height: 540), dark: true)
        try checkDetailToolbar(model: model, to: directory, dark: true)
        sample.temporarySession = true
        emit()
        try capture("menu-active", MenuPopover(model: model) { _ in }, dark: true)
        try capture("trends", DetailWindow(model: model, selection: DetailSelection(page: .trends)), size: mainSize)
        try capture("trends-dark", DetailWindow(model: model, selection: DetailSelection(page: .trends)), size: minimum, dark: true)
        try capture("trends-narrow", DetailWindow(model: model, selection: DetailSelection(page: .trends)),
                    size: DetailWindow.minimumSize)
        try capture("fan-narrow", DetailWindow(model: model,
                    selection: DetailSelection(page: .trends, metric: .fan)), size: DetailWindow.minimumSize)
        let readings = model.history.trend(for: .temperature, range: .quarterHour)!
        let pinned = readings.points.max { $0.value < $1.value }!
        try capture("trend-selection", TrendChart(trend: readings, metric: .temperature, connected: true,
                    threshold: sample.thermalLimit, height: 190, cursor: .pinned(pinned.date))
                    .frame(width: 488).padding(16), dark: true)
        let wholeHour = DetailSelection(page: .trends, range: .hour)
        let repeats = ProcessInfo.processInfo.environment["CONTINUUM_PROFILE"] == "1" ? 5 : 1
        for _ in 0..<repeats {
            let start = ContinuousClock.now
            try capture("hour", DetailWindow(model: model, selection: wholeHour), size: mainSize)
            print("Hour chart render", ContinuousClock.now - start)
        }
        for metric in [HardwareMetric.fan, .battery] {
            let selection = DetailSelection(range: .hour)
            selection.showTrend(metric)
            try capture(metric == .fan ? "fan" : "battery", DetailWindow(model: model, selection: selection), size: mainSize)
        }
        let kinds: [ProtectionEvent.Kind] = [.protection(.overTemperature), .started(SessionPolicy(duration: .hour)),
                                             .ended(.unplugged), .started(SessionPolicy(requiresAC: true)),
                                             .ended(.timeLimit)]
        sample.events = kinds.enumerated().map { index, kind in
            var event = ProtectionEvent(date: base.addingTimeInterval(Double(-index * 1200)), kind: kind,
                                        sample: SensorSample(batteryPercent: 83, hottestTemperature: index == 0 ? 86.2 : 59.1),
                                        thermalLimit: 85, elapsedSeconds: index.isMultiple(of: 2) ? 1_200 : nil)
            if index == 0 { event.recoveredAt = base.addingTimeInterval(3) }
            return event
        }
        sample.keepAwakeEnabled = false
        sample.temporarySession = false
        sample.remainingSeconds = nil
        sample.elapsedSeconds = nil
        sample.canExtendSession = nil
        emit()
        try capture("events", DetailWindow(model: model, selection: DetailSelection(page: .events)),
                    size: NSSize(width: 760, height: 426))
        try capture("events-narrow", DetailWindow(model: model, selection: DetailSelection(page: .events)),
                    size: NSSize(width: 520, height: 540), dark: true)
        let recent = sample.events
        sample.events = (0..<ProtectionEvent.limit).map { index in
            let kind: ProtectionEvent.Kind = index.isMultiple(of: 2)
                ? .ended(.timeLimit) : .started(SessionPolicy(duration: .hour))
            return ProtectionEvent(date: base.addingTimeInterval(-Double(index) * 14_400), kind: kind,
                                   sample: SensorSample(batteryPercent: 75, hottestTemperature: 51),
                                   thermalLimit: 85, elapsedSeconds: 3600)
        }
        emit()
        try capture("events-long", DetailWindow(model: model, selection: DetailSelection(page: .events))
            .dynamicTypeSize(.accessibility5), size: NSSize(width: 520, height: 540), highContrast: true)
        checkDetailInteractions(model: model)
        sample.events = recent
        sample.safetyReason = "overTemperature"
        sample.sleepRecoveryPending = true
        sample.events?[0].recoveredAt = nil
        emit()
        try capture("pending", MenuPopover(model: model) { _ in })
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
        try capture("external", MenuPopover(model: model) { _ in })
        try capture("diagnostics", DiagnosticsView(model: model))
        if model.commandPending { channel.reply(sample) }
        let sheetSize = NSSize(width: 432, height: 320)
        sample.sleepObservation = SleepObservation(disabled: false, checkedAt: base)
        sample.fanRPM = 1240
        emit()
        try capture("diagnostics-compact", DiagnosticsView(model: model), size: sheetSize, dark: true)
        if model.commandPending { channel.reply(sample) }
        sample.stateSaveFailed = true
        sample.safetyReason = SafetyReason.stateVerificationFailed.rawValue
        emit()
        try capture("diagnostics-expanded", DiagnosticsView(model: model), size: sheetSize)
        if model.commandPending { channel.reply(sample) }
        // Reconnection can add six rows to a sheet still sized for the offline report.
        try capture("diagnostics-reconnected", DiagnosticsView(model: model),
                    size: NSSize(width: 432, height: 250), dark: true)
        if model.commandPending { channel.reply(sample) }
        channel.disconnected?()
        precondition(!model.snapshot.helperConnected && model.connectionFailed)
        try capture("diagnostics-offline", DiagnosticsView(model: model), dark: true)
        try capture("menu-offline", MenuPopover(model: model) { _ in })
        try capture("offline", DetailWindow(model: model), size: mainSize)
        try capture("settings-offline", ContinuumSettings(model: model))
    }
}
