import Combine
import ContinuumCore
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var snapshot = RuntimeSnapshot()
    @Published var errorMessage: String?
    @Published var launchAtLogin = LoginItemManager.isEnabled

    private var connection: NSXPCConnection?
    private var timer: Timer?

    init() {
        connect()
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() { send(.snapshot) }
    func setKeepAwake(_ enabled: Bool) { send(.setKeepAwake(enabled)) }
    func acknowledgeSafety() { send(.acknowledgeSafety) }
    func setThermalLimit(_ value: Double) { send(.setThermalLimit(value)) }
    func setRestoreAfterReboot(_ enabled: Bool) { send(.setRestoreAfterReboot(enabled)) }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.setEnabled(enabled)
            launchAtLogin = enabled
            errorMessage = nil
        } catch {
            launchAtLogin = LoginItemManager.isEnabled
            errorMessage = error.localizedDescription
        }
    }

    func clearError() { errorMessage = nil }

    private func connect() {
        connection?.invalidate()
        let connection = NSXPCConnection(machServiceName: "com.edward.continuum.helper", options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: ContinuumHelperProtocol.self)
        connection.interruptionHandler = { [weak self] in Task { @MainActor in self?.markDisconnected() } }
        connection.invalidationHandler = { [weak self] in Task { @MainActor in self?.markDisconnected() } }
        connection.activate()
        self.connection = connection
    }

    private func send(_ request: HelperRequest) {
        if connection == nil { connect() }
        guard let data = try? JSONEncoder().encode(request),
              let proxy = connection?.remoteObjectProxyWithErrorHandler({ [weak self] error in
                  Task { @MainActor in
                      self?.errorMessage = "Helper unavailable: \(error.localizedDescription)"
                      self?.markDisconnected()
                  }
              }) as? ContinuumHelperProtocol else {
            errorMessage = "Helper is not installed. Run make install."
            markDisconnected()
            return
        }

        proxy.perform(data) { [weak self] responseData in
            guard let response = try? JSONDecoder().decode(HelperResponse.self, from: responseData) else {
                Task { @MainActor in self?.errorMessage = "The helper returned an invalid response." }
                return
            }
            Task { @MainActor in
                self?.snapshot = response.snapshot
                self?.errorMessage = response.error
            }
        }
    }

    private func markDisconnected() {
        connection = nil
        snapshot.helperConnected = false
    }
}
