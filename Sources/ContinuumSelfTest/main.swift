import ContinuumCore
import Foundation

@inline(__always)
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

let snapshot = RuntimeSnapshot()
check(!snapshot.keepAwakeEnabled, "Keep Awake must default off")
check(snapshot.thermalLimit == 85, "thermal limit must default to 85°C")
check(!snapshot.helperConnected, "helper must default disconnected")

var batteryBoundary = SafetyController()
check(batteryBoundary.requestEnable(at: 0) == .enableKeepAwake, "enable action")
check(
    batteryBoundary.ingest(.init(batteryPercent: 20, hottestTemperature: 50), at: 1) == .none,
    "20% battery must remain active"
)
check(
    batteryBoundary.ingest(.init(batteryPercent: 19.9, hottestTemperature: 50), at: 2) == .forceSleepEnabled,
    "battery below 20% must restore sleep"
)
check(batteryBoundary.latchedReason == .lowBattery, "low battery reason must latch")
check(batteryBoundary.requestEnable(at: 3) == .none, "latched safety must block re-enable")
batteryBoundary.acknowledgeSafety()
check(batteryBoundary.requestEnable(at: 4) == .enableKeepAwake, "acknowledgement permits re-enable")

var thermalBoundary = SafetyController()
_ = thermalBoundary.requestEnable(at: 0)
check(
    thermalBoundary.ingest(.init(batteryPercent: 80, hottestTemperature: 84.9), at: 1) == .none,
    "temperature below limit must remain active"
)
check(
    thermalBoundary.ingest(.init(batteryPercent: 80, hottestTemperature: 85), at: 2) == .forceSleepEnabled,
    "temperature at limit must restore sleep"
)
check(thermalBoundary.latchedReason == .overTemperature, "thermal reason must latch")

var staleSensors = SafetyController()
_ = staleSensors.requestEnable(at: 100)
check(staleSensors.ingest(.init(batteryPercent: nil, hottestTemperature: nil), at: 114.9) == .none, "14.9 seconds is allowed")
check(staleSensors.ingest(.init(batteryPercent: nil, hottestTemperature: nil), at: 115) == .forceSleepEnabled, "15 stale seconds must restore sleep")

var normalDisable = SafetyController()
_ = normalDisable.requestEnable(at: 0)
check(normalDisable.requestDisable() == .restoreOriginalSleepState, "normal disable must restore original state")
check(SafetyController.clampedThermalLimit(70) == 75, "thermal limit lower clamp")
check(SafetyController.clampedThermalLimit(95) == 90, "thermal limit upper clamp")

check(BootPolicy.shouldRestoreKeepAwake(wasActive: true, savedBootID: "a", currentBootID: "a", restoreAfterReboot: false, currentSleepDisabled: true), "same boot helper restart")
check(!BootPolicy.shouldRestoreKeepAwake(wasActive: true, savedBootID: "a", currentBootID: "a", restoreAfterReboot: false, currentSleepDisabled: false), "same boot must not undo a safety restoration")
check(!BootPolicy.shouldRestoreKeepAwake(wasActive: true, savedBootID: "a", currentBootID: "b", restoreAfterReboot: false, currentSleepDisabled: true), "new boot defaults off")
check(BootPolicy.shouldRestoreKeepAwake(wasActive: true, savedBootID: "a", currentBootID: "b", restoreAfterReboot: true, currentSleepDisabled: false), "explicit reboot restore")
var restoredLatch = SafetyController(latchedReason: .lowBattery)
check(restoredLatch.requestEnable(at: 0) == .none, "persisted safety latch must survive helper restart")
restoredLatch.acknowledgeSafety()
check(restoredLatch.requestEnable(at: 1) == .enableKeepAwake, "persisted latch acknowledgement")
check(!BootPolicy.shouldRestoreKeepAwake(wasActive: true, savedBootID: "unknown", currentBootID: "unknown", restoreAfterReboot: true, currentSleepDisabled: true), "unverified boot must not restore")
check(SafetyController.clampedThermalLimit(.nan) == 85, "invalid threshold uses default")
check(SensorSample(batteryPercent: -1, hottestTemperature: .infinity) == SensorSample(batteryPercent: nil, hottestTemperature: nil), "invalid readings rejected")
var repeated = SafetyController()
_ = repeated.requestEnable(at: 0)
check(repeated.requestEnable(at: 14) == .none, "duplicate activation must not restart the sensor grace period")
check(repeated.ingest(.init(batteryPercent: 60, hottestTemperature: .nan), at: 15) == .forceSleepEnabled, "stale temperature alone must trip")
check(repeated.requestDisable() == .none, "an inactive session cannot restore an obsolete setting")
print("Continuum self-check passed")
