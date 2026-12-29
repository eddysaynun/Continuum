import Foundation
import IOKit

// AppleSMC layout and decoding adapted from Stats; see THIRD_PARTY_NOTICES.md.

private struct SMCKeyData {
    typealias Bytes = (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
                       UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8)

    struct Version {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    struct Limits {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpu: UInt32 = 0
        var gpu: UInt32 = 0
        var memory: UInt32 = 0
    }

    struct KeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var attributes: UInt8 = 0
    }

    var key: UInt32 = 0
    var version = Version()
    var limits = Limits()
    var keyInfo = KeyInfo()
    var padding: UInt16 = 0
    var result: UInt8 = 0
    var status: UInt8 = 0
    var command: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: Bytes = (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                        0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
}

enum SMCFanReaderError: LocalizedError {
    case unavailable
    case unreadable(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: return "AppleSMC fan readings are unavailable."
        case .unreadable(let key): return "Unable to read AppleSMC key \(key)."
        }
    }
}

final class SMCFanReader {
    private var connection: io_connect_t = 0

    init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { throw SMCFanReaderError.unavailable }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else {
            throw SMCFanReaderError.unavailable
        }
    }

    deinit { IOServiceClose(connection) }

    func currentRPM() throws -> Int {
        let count = try number(for: "FNum")
        guard (1...10).contains(count), count == count.rounded() else { throw SMCFanReaderError.unavailable }
        return try (0..<Int(count)).map { index in
            let rpm = try number(for: "F\(index)Ac")
            guard (0...100_000).contains(rpm) else { throw SMCFanReaderError.unavailable }
            return Int(rpm.rounded())
        }.max() ?? 0
    }

    private func number(for key: String) throws -> Double {
        let value = try read(key)
        let sizes = ["ui8 ": 1, "ui16": 2, "ui32": 4, "fpe2": 2, "flt ": 4]
        guard let size = sizes[value.type], value.bytes.count >= size else {
            throw SMCFanReaderError.unreadable(key)
        }
        switch value.type {
        case "ui8 ": return Double(value.bytes[0])
        case "ui16": return Double(UInt16(value.bytes[0]) << 8 | UInt16(value.bytes[1]))
        case "ui32":
            return Double(UInt32(value.bytes[0]) << 24 | UInt32(value.bytes[1]) << 16 |
                          UInt32(value.bytes[2]) << 8 | UInt32(value.bytes[3]))
        case "fpe2": return Double((Int(value.bytes[0]) << 6) + (Int(value.bytes[1]) >> 2))
        case "flt ":
            return Double(value.bytes.withUnsafeBytes { $0.loadUnaligned(as: Float.self) })
        default: throw SMCFanReaderError.unreadable("\(key) type \(value.type.debugDescription)")
        }
    }

    private func read(_ key: String) throws -> (type: String, bytes: [UInt8]) {
        guard key.utf8.count == 4 else { throw SMCFanReaderError.unreadable(key) }
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = key.utf8.reduce(0) { $0 << 8 | UInt32($1) }
        input.command = 9
        let infoResult = call(&input, &output)
        guard infoResult == kIOReturnSuccess, output.result == 0 else {
            throw SMCFanReaderError.unreadable("\(key) info (\(infoResult))")
        }

        let dataSize = output.keyInfo.dataSize
        let dataType = output.keyInfo.dataType
        input.keyInfo.dataSize = dataSize
        input.command = 5
        let readResult = call(&input, &output)
        guard readResult == kIOReturnSuccess, output.result == 0 else {
            throw SMCFanReaderError.unreadable("\(key) value (\(readResult))")
        }
        let type = String(bytes: [
            UInt8(truncatingIfNeeded: dataType >> 24), UInt8(truncatingIfNeeded: dataType >> 16),
            UInt8(truncatingIfNeeded: dataType >> 8), UInt8(truncatingIfNeeded: dataType)
        ], encoding: .ascii) ?? ""
        let bytes = withUnsafeBytes(of: output.bytes) {
            Array($0.prefix(min(Int(dataSize), 32)))
        }
        return (type, bytes)
    }

    private func call(_ input: inout SMCKeyData, _ output: inout SMCKeyData) -> kern_return_t {
        var outputSize = MemoryLayout<SMCKeyData>.stride
        return IOConnectCallStructMethod(
            connection, 2, &input, MemoryLayout<SMCKeyData>.stride, &output, &outputSize
        )
    }
}

/// Keep a healthy SMC connection, but recover from an unavailable or invalidated
/// connection without repeatedly opening it on fanless machines.
struct FanSampler {
    typealias Reader = () throws -> Int
    private let open: () throws -> Reader
    private var reader: Reader?
    private var nextAttempt: TimeInterval = 0

    init(open: @escaping () throws -> Reader = { try SMCFanReader().currentRPM }) {
        self.open = open
    }

    mutating func read(at now: TimeInterval) -> Int? {
        guard now >= nextAttempt else { return nil }
        do {
            if reader == nil { reader = try open() }
            return try reader?()
        } catch {
            reader = nil
            nextAttempt = now + 30
            return nil
        }
    }
}
