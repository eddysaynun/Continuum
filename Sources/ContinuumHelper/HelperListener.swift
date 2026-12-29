import ContinuumCore
import Foundation

final class HelperListener: NSObject, NSXPCListenerDelegate {
    private let service = HelperRuntime()
    private let clientPath = "/Applications/Continuum.app/Contents/MacOS/Continuum"
    private let requirementPath = "/Library/Application Support/Continuum/client.requirement"

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard clientIsRootOwned(connection.processIdentifier),
              let requirement = try? String(contentsOfFile: requirementPath, encoding: .utf8),
              !requirement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: ContinuumHelperProtocol.self)
        connection.exportedObject = service
        connection.activate()
        return true
    }

    private func clientIsRootOwned(_ pid: pid_t) -> Bool {
        var buffer = [CChar](repeating: 0, count: 4096)
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return false }
        let pathBytes = buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:))
        guard let path = String(bytes: pathBytes, encoding: .utf8), path == clientPath,
              let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              (attributes[FileAttributeKey.ownerAccountID] as? NSNumber)?.uint32Value == 0,
              let permissions = (attributes[FileAttributeKey.posixPermissions] as? NSNumber)?.uint16Value else {
            return false
        }
        return permissions & 0o022 == 0
    }
}
