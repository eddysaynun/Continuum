import ContinuumCore
import Foundation

if CommandLine.arguments.contains("--probe-sensors") {
    do {
        let readings = try TemperatureSensors.read()
        let data = try JSONEncoder().encode(readings)
        print(String(decoding: data, as: UTF8.self))
        exit(readings.isEmpty ? 2 : 0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

if CommandLine.arguments.contains("--probe-power") {
    do {
        let data = try JSONEncoder().encode(PowerSensors.read())
        print(String(decoding: data, as: UTF8.self))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

if CommandLine.arguments.contains("--probe-sleep") {
    do {
        print(try SleepControl.isDisabled() ? "1" : "0")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

if CommandLine.arguments.contains("--probe-fans") {
    do {
        print(try SMCFanReader().currentRPM())
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
        exit(1)
    }
}

let listenerDelegate = HelperListener()
let listener = NSXPCListener(machServiceName: "com.edward.continuum.helper")
listener.delegate = listenerDelegate
listener.resume()
RunLoop.main.run()
