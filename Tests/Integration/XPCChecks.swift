import ContinuumCore
import Foundation

/// Anonymous, in-process endpoint. No launchd job, installed app or privileged service is contacted.
private final class InMemoryService: NSObject, NSXPCListenerDelegate {
    let runtime: HelperRuntime
    init(io: ProtectionIO) { runtime = HelperRuntime(io: io) }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: ContinuumHelperProtocol.self)
        connection.exportedObject = runtime
        connection.activate()
        return true
    }
}

extension IntegrationChecks {
    @MainActor static func checkXPC() {
        let idleDevice = TestHardware()
        let idleRuntime = HelperRuntime(io: idleDevice)
        let device = TestHardware()
        let restored = DispatchSemaphore(value: 0)
        device.onVerifiedWrite = { disabled in
            if !disabled { restored.signal() }
        }
        let endpoint = InMemoryService(io: device)
        let listener = NSXPCListener.anonymous()
        listener.delegate = endpoint
        listener.resume()
        defer { listener.invalidate(); withExtendedLifetime(endpoint) {} }
        func wait(until condition: () -> Bool) {
            let start = ContinuousClock.now
            while !condition() {
                precondition(ContinuousClock.now - start < .seconds(8), "XPC response timed out")
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
        }

        let initial = XPCChannel(connection: NSXPCConnection(listenerEndpoint: listener.endpoint))
        let model = AppModel(monitor: false) { initial }
        model.refresh()
        wait { model.canConfigure }
        precondition(model.snapshot.helperConnected && model.snapshot.events == [])
        model.setDuration(.fifteenMinutes)
        wait { model.canConfigure }
        model.setRequiresAC(true)
        wait { model.canConfigure }
        model.setKeepAwake(true)
        wait { model.canConfigure }
        precondition(model.snapshot.remainingSeconds == 900 && model.snapshot.keepAwakeEnabled)
        let policy = SessionPolicy(duration: .fifteenMinutes, requiresAC: true)
        precondition(model.snapshot.events?.first?.kind == .started(policy))
        model.extendSession()
        wait { model.canConfigure }
        precondition(model.snapshot.remainingSeconds == 2700)
        model.setThermalLimit(65)
        wait { model.canConfigure }
        precondition(model.errorMessage != nil && model.snapshot.thermalLimit == 85)

        // Expire the session with no client connected. Only the runtime timer may end it.
        initial.invalidate()
        device.elapsed = 2700
        precondition(restored.wait(timeout: .now() + 8) == .success, "helper did not end the session autonomously")
        withExtendedLifetime(idleRuntime) {
            precondition(idleDevice.samples == 1, "idle service kept sampling with no clients")
        }
        let second = XPCChannel(connection: NSXPCConnection(listenerEndpoint: listener.endpoint))
        defer { second.invalidate() }
        let reopened = AppModel(monitor: false) { second }
        reopened.refresh()
        wait { reopened.canConfigure }
        precondition(reopened.snapshot.lastSessionEnd == .timeLimit)
        precondition(!reopened.snapshot.keepAwakeEnabled && reopened.snapshot.sessionPolicy == policy)
        reopened.clearEvents()
        wait { reopened.canConfigure }
        precondition(reopened.snapshot.events == [])
        print("Anonymous XPC round-trip and client-free session timeout passed")
    }
}
