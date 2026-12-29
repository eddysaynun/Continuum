import Foundation
import os

struct CommandResult {
    let status: Int32
    let output: String
    let error: String
}
enum SystemCommand {
    /// Drain both pipes while the child runs. Waiting for exit first deadlocks
    /// once a pipe fills. Never parse partial or unexpectedly large output.
    private static func drain(_ pipe: Pipe, readers: DispatchGroup) -> OSAllocatedUnfairLock<Data?> {
        let result = OSAllocatedUnfairLock<Data?>(initialState: nil)
        let handle = pipe.fileHandleForReading
        DispatchQueue.global(qos: .utility).async(group: readers) {
            defer { try? handle.close() }
            var data = Data()
            do {
                while let chunk = try handle.read(upToCount: 16_384), !chunk.isEmpty {
                    guard data.count + chunk.count <= 256 * 1024 else { return }
                    data.append(chunk)
                }
                result.withLock { [data] in $0 = data }
            } catch {
                // A failed read leaves nil, distinct from a successful empty stream.
            }
        }
        return result
    }

    static func run(_ executable: String, _ arguments: [String],
                    timeout: DispatchTimeInterval = .seconds(3)) -> CommandResult {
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
        } catch {
            return CommandResult(status: -1, output: "", error: error.localizedDescription)
        }
        let deadline = DispatchTime.now() + timeout
        let readers = DispatchGroup()
        let stdout = drain(output, readers: readers)
        let stderr = drain(error, readers: readers)
        if finished.wait(timeout: deadline) == .timedOut {
            if process.isRunning { process.terminate() }
            _ = finished.wait(timeout: .now() + .milliseconds(250))
            return CommandResult(status: -1, output: "", error: "系统电源命令超时。")
        }
        guard readers.wait(timeout: deadline) == .success,
              let out = stdout.withLock({ $0 }), let err = stderr.withLock({ $0 }) else {
            return CommandResult(status: -1, output: "", error: "未能完整读取系统电源命令的结果。")
        }
        return CommandResult(status: process.terminationStatus, output: String(decoding: out, as: UTF8.self),
                             error: String(decoding: err, as: UTF8.self))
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
