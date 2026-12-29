import ContinuumCore
import Foundation

extension IntegrationChecks {
    /// Check both the keys and the ordered arguments passed to String(format:).
    static func checkCatalogs() throws {
        func catalog(_ language: String) throws -> [String: String] {
            let file = Bundle.main.url(forResource: "Localizable", withExtension: "strings",
                                       subdirectory: nil, localization: language)!
            let data = try Data(contentsOf: file)
            return try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: String]
        }
        let base = try catalog("zh-Hans")
        let english = try catalog("en")
        precondition(!base.isEmpty && base.keys == english.keys)
        let markers = try NSRegularExpression(pattern: #"%(%|@|ld|\.0f)"#)
        func placeholders(_ text: String) -> [String] {
            let source = text as NSString
            return markers.matches(in: text, range: NSRange(location: 0, length: source.length))
                .map { source.substring(with: $0.range) }
        }
        for (key, value) in english {
            precondition(base[key] == key && !value.isEmpty && value != key, "Untranslated: \(key)")
            precondition(placeholders(key) == placeholders(value), "Format mismatch: \(key)")
        }
        // The source language doubles as the key, including messages from the helper.
        let literals = try NSRegularExpression(pattern: #""((?:\\.|[^"\\])*)""#)
        let sources = URL(fileURLWithPath: "Sources", isDirectory: true)
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8) as NSString
            for match in literals.matches(in: source as String, range: NSRange(location: 0, length: source.length)) {
                let key = source.substring(with: match.range(at: 1))
                if key.unicodeScalars.contains(where: { (0x4E00...0x9FFF).contains($0.value) }) {
                    precondition(base[key] != nil, "Missing translation in \(file.lastPathComponent): \(key)")
                }
            }
        }
        print("Matched \(base.count) localizations, including service errors and format arguments")
    }

    @MainActor static func checkLocalizedUI(english: Bool) {
        precondition(Bundle.main.preferredLocalizations.first == (english ? "en" : "zh-Hans"))
        precondition(localized("版本记录（%@）", "0.3.4") == (english ? "Release notes (0.3.4)" : "版本记录（0.3.4）"))
        let issue = SafetyReason.lowBattery.title(reserve: 35)
        precondition(issue == (english ? "Battery below 35%" : "电量低于 35%"))
        var sample = RuntimeSnapshot(keepAwakeEnabled: true, batteryPercent: 60, hottestTemperature: 35,
                                     helperConnected: true)
        sample.remainingSeconds = 3660
        precondition(sample.timeLabel == (english ? "1 hr 1 min left" : "剩余 1 小时 1 分钟"))
        precondition(MenuBarStatus(snapshot: sample, display: .remaining).title == (english ? "61m" : "61分"))
        precondition(DiagnosticReport(snapshot: sample, issue: nil).text.contains(english ? "Connected" : "已连接"))
        sample.remainingSeconds = 300
        sample.canExtendSession = true
        let reminder = EventAlert(endingSoon: sample)
        precondition(reminder.body.contains(english ? "add 30 minutes" : "延长 30 分钟"))
        let channel = TestChannel()
        let model = AppModel(monitor: false) { channel }
        model.refresh()
        channel.reply(sample)
        model.setThermalLimit(62)
        channel.reply(sample, error: "温度阈值必须在 75–90°C 之间。")
        precondition(model.errorMessage?.contains(english ? "temperature limit" : "温度阈值") == true)
    }
}
