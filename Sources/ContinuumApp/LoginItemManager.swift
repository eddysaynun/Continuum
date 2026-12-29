import Foundation

enum LoginItemManager {
    private static let label = "com.edward.continuum.agent"
    private static let loginArgument = "--launch-at-login"

    static var isLoginLaunch: Bool {
        // Older LaunchAgents start the executable without an explicit argument.
        CommandLine.arguments.contains(loginArgument) || ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label
    }

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static func setEnabled(_ enabled: Bool) throws {
        let domain = "gui/\(getuid())"
        _ = runLaunchctl(["bootout", domain, plistURL.path])
        if enabled {
            try FileManager.default.createDirectory(at: plistURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": ["/Applications/Continuum.app/Contents/MacOS/Continuum", loginArgument],
                "RunAtLoad": true,
                "ProcessType": "Interactive"
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: plistURL, options: .atomic)
            let result = runLaunchctl(["bootstrap", domain, plistURL.path])
            guard result == 0 else { throw LoginItemError.launchctl(result) }
        } else if FileManager.default.fileExists(atPath: plistURL.path) {
            try FileManager.default.removeItem(at: plistURL)
        }
    }

    private static func runLaunchctl(_ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            return -1
        }
    }
}
private enum LoginItemError: LocalizedError {
    case launchctl(Int32)
    var errorDescription: String? {
        switch self {
        case .launchctl(let status): return "Unable to update Launch at Login (launchctl \(status))."
        }
    }
}
