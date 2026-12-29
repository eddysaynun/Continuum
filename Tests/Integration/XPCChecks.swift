import ContinuumCore
import Foundation

private final class UnavailableService: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        false
    }
}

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

        // Exercise Foundation's asynchronous error handler, not a synchronous fake reply.
        let unavailable = UnavailableService()
        let rejected = NSXPCListener.anonymous()
        rejected.delegate = unavailable
        rejected.resume()
        defer { rejected.invalidate(); withExtendedLifetime(unavailable) {} }
        let initial = XPCChannel(connection: NSXPCConnection(listenerEndpoint: listener.endpoint))
        var firstConnection = true
        let model = AppModel(monitor: false) {
            guard firstConnection else { return initial }
            firstConnection = false
            return XPCChannel(connection: NSXPCConnection(listenerEndpoint: rejected.endpoint))
        }
        model.refresh()
        wait { model.connectionFailed }
        precondition(!model.snapshot.helperConnected && !model.canConfigure && !model.commandPending)
        model.reconnect()
        wait { model.canConfigure }
        precondition(!model.connectionFailed && model.snapshot.helperConnected && model.snapshot.events == [])
        print("Rejected XPC connection and recovery passed")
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

        let third = XPCChannel(connection: NSXPCConnection(listenerEndpoint: listener.endpoint))
        defer { third.invalidate() }
        let peer = AppModel(monitor: false) { third }
        peer.refresh()
        wait { peer.canConfigure }
        precondition(peer.snapshot.controlRevision != nil &&
                     peer.snapshot.controlRevision == reopened.snapshot.controlRevision)
        reopened.setDuration(.hour)
        wait { reopened.canConfigure }
        peer.setRequiresAC(false)
        wait { peer.canConfigure }
        precondition(peer.errorMessage != nil && peer.snapshot.sessionPolicy == SessionPolicy(duration: .hour, requiresAC: true))
        precondition(peer.snapshot.controlRevision == reopened.snapshot.controlRevision)

        // Same settings and same visible timer, but a different task. A stale
        // stop must not affect it even if the second client never saw the gap.
        peer.startTimed(.halfHour)
        wait { peer.canConfigure }
        let firstRun = peer.snapshot.controlRevision
        reopened.refresh()
        wait { reopened.snapshot.controlRevision == firstRun }
        precondition(reopened.canConfigure && reopened.snapshot.keepAwakeEnabled)
        reopened.setKeepAwake(false)
        wait { reopened.canConfigure }
        reopened.startTimed(.halfHour)
        wait { reopened.canConfigure }
        precondition(reopened.snapshot.controlRevision != firstRun && reopened.snapshot.remainingSeconds == 1800)
        peer.setKeepAwake(false)
        wait { peer.canConfigure }
        precondition(peer.errorMessage != nil && peer.snapshot.keepAwakeEnabled)
        precondition(peer.snapshot.controlRevision == reopened.snapshot.controlRevision)
        peer.extendSession()
        wait { peer.canConfigure }
        precondition(peer.snapshot.remainingSeconds == 3600 && peer.errorMessage == nil)
        reopened.extendSession()
        wait { reopened.canConfigure }
        precondition(reopened.errorMessage != nil && reopened.snapshot.remainingSeconds == 3600)
        reopened.setKeepAwake(false)
        wait { reopened.canConfigure }
        precondition(!reopened.snapshot.keepAwakeEnabled && reopened.snapshot.sessionPolicy?.duration == .hour)
        precondition(reopened.snapshot.sessionPolicy?.requiresAC == true)
        print("Two-client XPC checks passed for stale policy, stop and extension requests")
    }
}
