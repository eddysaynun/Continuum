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
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
            if finished.wait(timeout: .now() + 3) == .timedOut {
                if process.isRunning { process.terminate() }
                return CommandResult(status: -1, output: "", error: "系统电源命令超时。")
            }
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
        case .unreadableState: return "无法读取系统休眠状态。"
        case .verification(let expected): return expected ? "未能开启合盖模式。" : "未能恢复系统休眠。"
        }
    }
}

enum SleepControl {
    static func isDisabled() throws -> Bool {
        let result = SystemCommand.run("/usr/bin/pmset", ["-g"])
        guard result.status == 0 else { throw SleepControlError.command(result.error) }
        return try parseDisabled(result.output)
    }

    static func parseDisabled(_ output: String) throws -> Bool {
        // A missing, duplicated or ambiguous setting cannot authorize an update.
        var result: Bool?
        for line in output.split(whereSeparator: \Character.isNewline) {
            let fields = line.split(whereSeparator: \Character.isWhitespace)
            guard fields.first == "SleepDisabled" else { continue }
            guard result == nil, fields.count == 2, fields[1] == "0" || fields[1] == "1" else {
                throw SleepControlError.unreadableState
            }
            result = fields[1] == "1"
        }
        guard let result else { throw SleepControlError.unreadableState }
        return result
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
        // A formatted kern.boottime changes when the clock or time zone changes.
        var bytes = [CChar](repeating: 0, count: 64)
        var length = bytes.count
        guard sysctlbyname("kern.bootsessionuuid", &bytes, &length, nil, 0) == 0,
              length > 0, length <= bytes.count, bytes[length - 1] == 0,
              let value = String(bytes: bytes.prefix(length - 1).map(UInt8.init(bitPattern:)), encoding: .utf8),
              let uuid = UUID(uuidString: value) else { return "unknown" }
        return uuid.uuidString
    }
}
