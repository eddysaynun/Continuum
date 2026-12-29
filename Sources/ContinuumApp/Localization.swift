import Foundation

/// SwiftUI resolves literal labels automatically. Use the same bundle for
/// AppKit, notifications, service messages and formatted strings.
func localized(_ key: String, _ arguments: CVarArg...) -> String {
    let value = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return arguments.isEmpty ? value : String(format: value, arguments: arguments)
}
