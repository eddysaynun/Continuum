import Foundation

struct LoginItemManager {
    private static let label = "com.edward.continuum.agent"
    private static let loginArgument = "--launch-at-login"

    static var isLoginLaunch: Bool {
        // Older LaunchAgents start the executable without an explicit argument.
        CommandLine.arguments.contains(loginArgument) || ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == label
    }

    static let current = LoginItemManager(
        directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
    )
    let directory: URL

    private var plistURL: URL { directory.appendingPathComponent("\(Self.label).plist") }
    var isEnabled: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    func setEnabled(_ enabled: Bool) throws {
        // launchd reads this directory at login. Bootstrapping a RunAtLoad agent
        // now would launch a second GUI. Booting it out could kill this GUI.
        guard enabled else {
            if isEnabled { try FileManager.default.removeItem(at: plistURL) }
            return
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": Self.label,
            "ProgramArguments": ["/Applications/Continuum.app/Contents/MacOS/Continuum", Self.loginArgument],
            "RunAtLoad": true,
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: plistURL, options: .atomic)
    }
}
