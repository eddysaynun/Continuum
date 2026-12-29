import ContinuumCore
import Foundation

typealias HelperReply = @MainActor @Sendable (HelperResponse?) -> Void

@MainActor
protocol HelperChannel: AnyObject {
    var disconnected: (() -> Void)? { get set }
    func send(_ request: HelperRequest, revision: UUID?, reply: @escaping HelperReply)
    func invalidate()
}

@MainActor
final class XPCChannel: HelperChannel {
    private let connection: NSXPCConnection
    var disconnected: (() -> Void)?

    convenience init() {
        self.init(connection: NSXPCConnection(machServiceName: "com.edward.continuum.helper", options: .privileged))
    }

    init(connection: NSXPCConnection) {
        self.connection = connection
        connection.remoteObjectInterface = NSXPCInterface(with: ContinuumHelperProtocol.self)
        connection.interruptionHandler = { @Sendable [weak self] in Task { @MainActor in self?.disconnected?() } }
        connection.invalidationHandler = { @Sendable [weak self] in Task { @MainActor in self?.disconnected?() } }
        connection.activate()
    }

    func send(_ request: HelperRequest, revision: UUID?, reply: @escaping HelperReply) {
        let data: Data
        do {
            let encoder = JSONEncoder()
            if let revision {
                data = try encoder.encode(ConditionalRequest(request, revision: revision))
            } else {
                data = try encoder.encode(request)
            }
        } catch {
            reply(nil)
            return
        }
        // XPC calls this block on its own queue. Inheriting the main actor here
        // would trap before the callback can hand the failure back to the UI.
        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ @Sendable _ in
            Task { @MainActor in reply(nil) }
        }) as? ContinuumHelperProtocol else {
            reply(nil)
            return
        }
        proxy.perform(data) { responseData in
            let response = try? JSONDecoder().decode(HelperResponse.self, from: responseData)
            Task { @MainActor in reply(response) }
        }
    }

    func invalidate() {
        disconnected = nil
        connection.invalidate()
    }
}
