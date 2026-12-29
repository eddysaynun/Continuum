import ContinuumCore
import Foundation

@MainActor
protocol HelperChannel: AnyObject {
    var disconnected: (() -> Void)? { get set }
    func send(_ request: HelperRequest, reply: @escaping (HelperResponse?) -> Void)
    func invalidate()
}

@MainActor
final class XPCChannel: HelperChannel {
    private let connection = NSXPCConnection(machServiceName: "com.edward.continuum.helper", options: .privileged)
    var disconnected: (() -> Void)?

    init() {
        connection.remoteObjectInterface = NSXPCInterface(with: ContinuumHelperProtocol.self)
        connection.interruptionHandler = { [weak self] in Task { @MainActor in self?.disconnected?() } }
        connection.invalidationHandler = { [weak self] in Task { @MainActor in self?.disconnected?() } }
        connection.activate()
    }

    func send(_ request: HelperRequest, reply: @escaping (HelperResponse?) -> Void) {
        guard let data = try? JSONEncoder().encode(request),
              let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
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
