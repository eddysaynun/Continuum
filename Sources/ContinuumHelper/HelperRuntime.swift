import ContinuumCore
import Foundation

/// NSXPC may call this object from multiple queues. All mutation of the timer
/// and protection engine is confined to the same private serial queue.
final class HelperRuntime: NSObject, ContinuumHelperProtocol, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.edward.continuum.runtime")
    private let engine: ProtectionEngine
    private var timer: DispatchSourceTimer?

    override convenience init() {
        self.init(io: SystemProtectionIO())
    }

    init(io: ProtectionIO) {
        engine = ProtectionEngine(io: io)
        super.init()
        queue.sync { updateMonitoring() }
    }

    private func updateMonitoring() {
        dispatchPrecondition(condition: .onQueue(queue))
        guard engine.needsMonitoring else {
            timer?.cancel()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        self.timer = timer
        timer.schedule(deadline: .now() + 3, repeating: 3, leeway: .milliseconds(150))
        timer.setEventHandler { [weak self] in
            guard let self, self.engine.needsMonitoring else { return }
            self.engine.tick()
            self.updateMonitoring()
        }
        timer.resume()
    }

    func perform(_ request: Data, withReply reply: @escaping @Sendable (Data) -> Void) {
        queue.async { [self] in
            let response: HelperResponse
            let decoder = JSONDecoder()
            if let command = try? decoder.decode(HelperRequest.self, from: request) {
                response = engine.perform(command)
            } else if let command = try? decoder.decode(ConditionalRequest.self, from: request) {
                response = engine.perform(command.request, expecting: command.revision)
            } else {
                response = HelperResponse(snapshot: engine.snapshot, error: "不支持此操作，请同步更新应用和保护服务。")
            }
            updateMonitoring()
            reply((try? JSONEncoder().encode(response)) ?? Data())
        }
    }
}

private final class SystemProtectionIO: ProtectionIO {
    let bootID = BootSession.identifier()
    private let stateURL = URL(fileURLWithPath: "/Library/Application Support/Continuum/state.json")
    private var fan = FanSampler()
    private let secondsPerTick: Double = {
        var scale = mach_timebase_info_data_t()
        mach_timebase_info(&scale)
        return Double(scale.numer) / Double(scale.denom) / 1_000_000_000
    }()

    var wallTime: Date { Date() }
    var elapsed: TimeInterval { Double(mach_continuous_time()) * secondsPerTick }

    func sample() -> HardwareSample {
        let hottest = try? TemperatureSensors.hottest()
        let power = try? PowerSensors.read()
        return HardwareSample(
            sensors: SensorSample(batteryPercent: power?.percent, hottestTemperature: hottest),
            onACPower: power?.onACPower,
            fanRPM: fan.read(at: elapsed)
        )
    }

    func isSleepDisabled() throws -> Bool { try SleepControl.isDisabled() }
    func setSleepDisabled(_ disabled: Bool) throws { try SleepControl.setDisabled(disabled) }

    func load() throws -> PersistedState? {
        guard FileManager.default.fileExists(atPath: stateURL.path) else { return nil }
        let data = try Data(contentsOf: stateURL)
        return try JSONDecoder().decode(PersistedState.self, from: data)
    }

    func save(_ state: PersistedState) throws {
        let data = try JSONEncoder().encode(state)
        let directory = stateURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try data.write(to: stateURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    }
}
