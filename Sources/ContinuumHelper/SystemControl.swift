import Foundation

struct CommandResult {
    let status: Int32
    let output: String
    let error: String
}
enum SystemCommand {
    static func run(_ executable: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        let output = Pipe()
        let error = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = error
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return CommandResult(status: -1, output: "", error: error.localizedDescription)
        }
        return CommandResult(
            status: process.terminationStatus,
            output: String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
            error: String(decoding: error.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        )
    }
}

enum SleepControlError: LocalizedError {
    case command(String)
    case unreadableState
    case verification(expected: Bool)

    var errorDescription: String? {
        switch self {
        case .command(let message): return message
        case .unreadableState: return "Unable to read SleepDisabled from pmset."
        case .verification(let expected): return "SleepDisabled did not become \(expected ? 1 : 0)."
        }
    }
}

enum SleepControl {
    static func isDisabled() throws -> Bool {
        let result = SystemCommand.run("/usr/bin/pmset", ["-g"])
        guard result.status == 0 else { throw SleepControlError.command(result.error) }
        for line in result.output.split(separator: "\n") {
            let fields = line.split(whereSeparator: \Character.isWhitespace)
            if fields.first == "SleepDisabled", fields.count >= 2 {
                return fields[1] == "1"
            }
        }
        throw SleepControlError.unreadableState
    }

    static func setDisabled(_ disabled: Bool) throws {
        let result = SystemCommand.run(
            "/usr/bin/pmset",
            ["-a", "disablesleep", disabled ? "1" : "0"]
        )
        guard result.status == 0 else {
            throw SleepControlError.command(result.error.isEmpty ? result.output : result.error)
        }
        guard try isDisabled() == disabled else {
            throw SleepControlError.verification(expected: disabled)
        }
    }
}

enum BootSession {
    static func identifier() -> String {
        let result = SystemCommand.run("/usr/sbin/sysctl", ["-n", "kern.boottime"])
        return result.status == 0 ? result.output.trimmingCharacters(in: .whitespacesAndNewlines) : "unknown"
    }
}
