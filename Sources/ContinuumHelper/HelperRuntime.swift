import ContinuumCore
import Foundation
import os

private struct PersistedState: Codable {
    var wasActive = false
    var thermalLimit = 85.0
    var restoreAfterReboot = false
    var bootID = ""
    var originalSleepDisabled = false
    var latchedReason: SafetyReason?
}

final class HelperRuntime: NSObject, ContinuumHelperProtocol {
    private let logger = Logger(subsystem: "com.edward.continuum", category: "helper")
    private let queue = DispatchQueue(label: "com.edward.continuum.runtime")
    private let stateURL = URL(fileURLWithPath: "/Library/Application Support/Continuum/state.json")
    private var persisted: PersistedState
    private var safety: SafetyController
    private var snapshot = RuntimeSnapshot(helperConnected: true)
    private var timer: DispatchSourceTimer?
    private var fanReader: SMCFanReader?

    override init() {
        let stored = (try? Data(contentsOf: stateURL)).flatMap { try? JSONDecoder().decode(PersistedState.self, from: $0) } ?? PersistedState()
        persisted = stored
        safety = SafetyController(thermalLimit: stored.thermalLimit, latchedReason: stored.latchedReason)
        super.init()
        queue.sync {
            fanReader = try? SMCFanReader()
            reconcileAfterStart()
            sampleHardware()
            startTimer()
        }
    }

    func perform(_ request: Data, withReply reply: @escaping (Data) -> Void) {
        queue.async { [self] in
            let response: HelperResponse
            do {
                response = try handle(JSONDecoder().decode(HelperRequest.self, from: request))
            } catch {
                response = HelperResponse(snapshot: snapshot, error: error.localizedDescription)
            }
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }

    private func handle(_ request: HelperRequest) throws -> HelperResponse {
        switch request {
        case .snapshot:
            sampleHardware()
        case .setKeepAwake(let enabled):
            try setKeepAwake(enabled)
        case .acknowledgeSafety:
            safety.acknowledgeSafety()
            persisted.latchedReason = nil
            snapshot.safetyReason = nil
            try persist()
        case .setThermalLimit(let value):
            guard (SafetyController.minimumThermalLimit...SafetyController.maximumThermalLimit).contains(value) else {
                throw RuntimeError("Thermal limit must be between 75°C and 90°C.")
            }
            safety.setThermalLimit(value)
            persisted.thermalLimit = value
            snapshot.thermalLimit = value
            sampleHardware()
            try persist()
        case .setRestoreAfterReboot(let enabled):
            persisted.restoreAfterReboot = enabled
            snapshot.restoreAfterReboot = enabled
            try persist()
        case .setFanMode(let mode, let rpm):
            guard mode == .automatic else {
                throw RuntimeError("Manual fan control did not pass the capability probe on this Mac.")
            }
            guard rpm == nil else { throw RuntimeError("Automatic fan mode does not accept an RPM value.") }
            snapshot.fanMode = .automatic
        }
        refreshSnapshotState()
        return HelperResponse(snapshot: snapshot)
    }

    private func setKeepAwake(_ enabled: Bool) throws {
        if enabled {
            sampleHardware()
            guard snapshot.batteryPercent != nil, snapshot.hottestTemperature != nil else {
                throw RuntimeError("Battery or temperature sensors are unavailable.")
            }
            let now = Date().timeIntervalSince1970
            guard safety.requestEnable(at: now) == .enableKeepAwake else {
                throw RuntimeError("A safety event must be acknowledged before Keep Awake can be enabled.")
            }
            if safety.ingest(
                SensorSample(
                    batteryPercent: snapshot.batteryPercent,
                    hottestTemperature: snapshot.hottestTemperature
                ),
                at: now
            ) == .forceSleepEnabled {
                try? SleepControl.setDisabled(false)
                persisted.wasActive = false
                persisted.latchedReason = safety.latchedReason
                try? persist()
                throw RuntimeError("Current battery or temperature is outside the safe range.")
            }

            persisted.originalSleepDisabled = try SleepControl.isDisabled()
            do {
                try SleepControl.setDisabled(true)
            } catch {
                _ = safety.stateVerificationFailed()
                try? SleepControl.setDisabled(false)
                persisted.latchedReason = safety.latchedReason
                try? persist()
                throw error
            }
            persisted.wasActive = true
            persisted.bootID = BootSession.identifier()
            do {
                try persist()
            } catch {
                _ = safety.stateVerificationFailed()
                persisted.wasActive = false
                persisted.latchedReason = safety.latchedReason
                try? SleepControl.setDisabled(false)
                throw error
            }
        } else {
            _ = safety.requestDisable()
            try SleepControl.setDisabled(persisted.originalSleepDisabled)
            persisted.wasActive = false
            try persist()
        }
    }

    private func sampleHardware() {
        let temperatures = try? TemperatureSensors.read()
        let power = try? PowerSensors.read()
        snapshot.hottestTemperature = temperatures?.map(\.celsius).max()
        snapshot.batteryPercent = power?.percent
        snapshot.onACPower = power?.onACPower
        snapshot.fanRPM = try? fanReader?.currentRPM()

        let action = safety.ingest(
            SensorSample(
                batteryPercent: snapshot.batteryPercent,
                hottestTemperature: snapshot.hottestTemperature
            ),
            at: Date().timeIntervalSince1970
        )
        if action == .forceSleepEnabled {
            do {
                try SleepControl.setDisabled(false)
            } catch {
                logger.error("Failed to restore sleep during a safety event: \(error.localizedDescription, privacy: .public)")
            }
            persisted.wasActive = false
            persisted.latchedReason = safety.latchedReason
            try? persist()
        }
        refreshSnapshotState()
    }

    private func refreshSnapshotState() {
        snapshot.keepAwakeEnabled = safety.keepAwakeRequested
        snapshot.thermalLimit = safety.thermalLimit
        snapshot.safetyReason = safety.latchedReason?.rawValue
        snapshot.restoreAfterReboot = persisted.restoreAfterReboot
        snapshot.helperConnected = true
        snapshot.fanMode = .automatic
        snapshot.fanControlAvailable = false
        snapshot.fanControlReason = "Manual fan control did not pass the capability probe on this Mac."
    }

    private func reconcileAfterStart() {
        let currentBootID = BootSession.identifier()
        let shouldRestore = BootPolicy.shouldRestoreKeepAwake(
            wasActive: persisted.wasActive,
            savedBootID: persisted.bootID,
            currentBootID: currentBootID,
            restoreAfterReboot: persisted.restoreAfterReboot,
            currentSleepDisabled: (try? SleepControl.isDisabled()) == true
        )
        if shouldRestore,
           safety.requestEnable(at: Date().timeIntervalSince1970) == .enableKeepAwake {
            do {
                try SleepControl.setDisabled(true)
            } catch {
                _ = safety.stateVerificationFailed()
                persisted.wasActive = false
                persisted.latchedReason = safety.latchedReason
                try? SleepControl.setDisabled(false)
            }
        } else {
            persisted.wasActive = false
            try? SleepControl.setDisabled(false)
        }
        persisted.bootID = currentBootID
        try? persist()
        refreshSnapshotState()
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 3, repeating: 3)
        timer.setEventHandler { [weak self] in self?.sampleHardware() }
        timer.resume()
        self.timer = timer
    }

    private func persist() throws {
        let data = try JSONEncoder().encode(persisted)
        try FileManager.default.createDirectory(
            at: stateURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: stateURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stateURL.deletingLastPathComponent().path)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    }
}

private struct RuntimeError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
