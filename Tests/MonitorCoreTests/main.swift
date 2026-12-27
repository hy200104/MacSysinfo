import Foundation
import MonitorCore

// Minimal assertion harness (no XCTest in CLT-only toolchain).
var failures = 0
var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, file: String = #fileID, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL \(file):\(line) — \(message)")
    }
}

func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, file: String = #fileID, line: Int = #line) {
    checks += 1
    if actual != expected {
        failures += 1
        print("FAIL \(file):\(line) — \(message): got \(actual), expected \(expected)")
    }
}

final class FakeSMC: SMCReading {
    var floats: [String: Float] = [:]
    var u8s: [String: UInt8] = [:]
    var s16s: [String: Int16] = [:]
    var u16s: [String: UInt16] = [:]

    func readFloat(_ key: String) -> Float? { floats[key] }
    func readU8(_ key: String) -> UInt8? { u8s[key] }
    func readS16(_ key: String) -> Int16? { s16s[key] }
    func readU16(_ key: String) -> UInt16? { u16s[key] }
}

// MARK: - Fan percentage

checkEqual(FanReading.percentage(actualRPM: 1528.598, maxRPM: 4296), 36, "real fan 1 rounds to 36%")
checkEqual(FanReading.percentage(actualRPM: 1643.468, maxRPM: 4744), 35, "real fan 2 rounds to 35%")
checkEqual(FanReading.percentage(actualRPM: 0, maxRPM: 4296), 0, "stopped fan is 0%")
checkEqual(FanReading.percentage(actualRPM: 4296, maxRPM: 4296), 100, "at max is 100%")
checkEqual(FanReading.percentage(actualRPM: 6000, maxRPM: 4296), 100, "over max clamps to 100%")
checkEqual(FanReading.percentage(actualRPM: 0.5, maxRPM: 1000), 0, "0.05% rounds down")
checkEqual(FanReading.percentage(actualRPM: 5, maxRPM: 1000), 1, "0.5% rounds half away from zero")
checkEqual(FanReading.percentage(actualRPM: -1, maxRPM: 4296), nil, "negative actual rejected")
checkEqual(FanReading.percentage(actualRPM: 1000, maxRPM: 0), nil, "zero max rejected")
checkEqual(FanReading.percentage(actualRPM: 1000, maxRPM: 1), nil, "max <= 1 rejected")
checkEqual(FanReading.percentage(actualRPM: nil, maxRPM: 4296), nil, "missing actual")
checkEqual(FanReading.percentage(actualRPM: 1000, maxRPM: nil), nil, "missing max")
checkEqual(FanReading.percentage(actualRPM: .nan, maxRPM: 4296), nil, "NaN rejected")
checkEqual(FanReading.percentage(actualRPM: .infinity, maxRPM: 4296), nil, "infinite rejected")

// MARK: - Battery sign convention

checkEqual(BatteryFlowState.idle, BatteryFlowState.idle, "enum sanity")

func batteryOutput(mA: Int16?) -> Double? {
    let fake = FakeSMC()
    fake.s16s["B0AC"] = mA
    return SensorSampler(source: fake).sample().batteryOutputCurrentA
}

checkEqual(batteryOutput(mA: 0), 0.0, "zero mA gives zero amps")
checkEqual(batteryOutput(mA: nil), nil, "missing B0AC gives nil")
checkEqual(batteryOutput(mA: 315), -0.315, "charging (+mA) is negative output")
checkEqual(batteryOutput(mA: -257), 0.257, "discharging (-mA) is positive output")
checkEqual(batteryOutput(mA: Int16.min), 32.768, "Int16.min negates cleanly")
checkEqual(batteryOutput(mA: Int16.max), -32.767, "Int16.max negated")

// MARK: - Sampler mapping

func sample(_ configure: (FakeSMC) -> Void) -> SensorSnapshot {
    let fake = FakeSMC()
    configure(fake)
    return SensorSampler(source: fake).sample()
}

do {
    let s = sample { f in
        f.floats = ["TCDX": 53.448, "TCMz": 59.216, "TCMb": 70.748,
                    "F0Ac": 1528.598, "F0Mx": 4296, "F1Ac": 1643.468, "F1Mx": 4744,
                    "ID0R": 0.685, "PDTR": 19.176]
        f.u8s = ["FNum": 2]
        f.s16s = ["B0AC": 0]
    }
    checkEqual(s.socTemperatureC, Double(Float(53.448)), "TCDX preferred")
    checkEqual(s.socTemperatureKey, "TCDX", "TCDX key reported")
    checkEqual(s.fans.count, 2, "two fans")
    checkEqual(s.fans[0].percentage, 36, "fan 1 percentage")
    checkEqual(s.fans[1].percentage, 35, "fan 2 percentage")
    checkEqual(s.fans[0].actualRPM, Double(Float(1528.598)), "fan 1 actual")
    checkEqual(s.chargerInputCurrentA, Double(Float(0.685)), "charger current")
    checkEqual(s.chargerInputPowerW, Double(Float(19.176)), "charger power")
    checkEqual(s.batteryOutputCurrentA, 0.0, "battery 0 mA")
    checkEqual(s.batteryFlowState, .idle, "idle flow state")
}

do {
    let s = sample { f in
        f.floats = ["TCMz": 59.216, "TCMb": 70.748]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.socTemperatureKey, "TCMz", "falls back to TCMz")
    checkEqual(s.socTemperatureC, Double(Float(59.216)), "TCMz value")
    check(s.fans.isEmpty, "FNum 0 means no fans")
}

do {
    let s = sample { f in
        f.floats = ["TCDX": 500, "TCMb": 70.748]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.socTemperatureKey, "TCMb", "out-of-range TCDX rejected, falls back to TCMb")
}

do {
    let s = sample { f in
        f.floats = ["TCDX": 1.0, "TCMz": 150.0, "TCMb": .nan]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.socTemperatureC, nil, "no valid temperature")
    checkEqual(s.socTemperatureKey, nil, "no temperature key")
    checkEqual(s.batteryFlowState, .unavailable, "missing battery is unavailable")
}

do {
    let s = sample { f in
        f.u8s = ["FNum": 200]
        f.floats = ["F0Ac": 1000, "F0Mx": 2000]
    }
    checkEqual(s.fans.count, 16, "fan count capped at 16")
    checkEqual(s.fans[0].percentage, 50, "first of capped fans")
    checkEqual(s.fans[1].percentage, nil, "missing fan values keep nil")
}

do {
    let s = sample { f in
        f.floats = ["F0Ac": 1000, "F0Mx": 2000, "F1Ac": 1500, "F1Mx": 3000]
    }
    checkEqual(s.fans.count, 2, "FNum fallback probes contiguous fans")
    checkEqual(s.fans[1].percentage, 50, "fallback fan percentage")
}

do {
    let s = sample { f in
        f.floats = ["F0Ac": 1530, "F0Mx": 4296, "F2Ac": 100, "F2Mx": 1000]
    }
    checkEqual(s.fans.count, 1, "FNum fallback stops at first empty fan")
}

do {
    let s = sample { f in
        f.floats = ["ID0R": -0.0, "PDTR": -0.0]
        f.u8s = ["FNum": 0]
    }
    checkEqual(SensorFormat.amps(s.chargerInputCurrentA), "0.00 A", "negative zero normalised")
    checkEqual(SensorFormat.watts(s.chargerInputPowerW), "0.0 W", "negative zero watts normalised")
}

do {
    let s = sample { f in
        f.s16s = ["B0AC": -350]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.batteryOutputCurrentA, 0.35, "discharging positive output")
    checkEqual(s.batteryFlowState, .discharging, "discharging state")
}

do {
    let s = sample { f in
        f.s16s = ["B0AC": 350]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.batteryOutputCurrentA, -0.35, "charging negative output")
    checkEqual(s.batteryFlowState, .charging, "charging state")
}

// MARK: - Formatting

checkEqual(SensorFormat.unavailable, "—", "em dash placeholder")
checkEqual(SensorFormat.temperatureCelsius(nil), "—", "nil temperature")
checkEqual(SensorFormat.temperatureCelsius(53.448), "53.4 °C", "temperature format")
checkEqual(SensorFormat.temperatureCelsius(53.46), "53.5 °C", "temperature rounds to 1 decimal")
checkEqual(SensorFormat.menuBarTemperature(53.448), "53°", "menu bar temperature")
checkEqual(SensorFormat.menuBarTemperature(53.6), "54°", "menu bar rounds")
checkEqual(SensorFormat.menuBarTemperature(nil), "—", "menu bar nil")
checkEqual(SensorFormat.amps(Double(Float(0.685))), "0.69 A", "amps format from SMC float")
checkEqual(SensorFormat.amps(-0.315, signed: true), "-0.32 A", "negative signed amps")
checkEqual(SensorFormat.amps(0.35, signed: true), "+0.35 A", "positive signed amps")
checkEqual(SensorFormat.amps(0.0, signed: true), "0.00 A", "zero unsigned plus")
checkEqual(SensorFormat.amps(nil, signed: true), "—", "nil amps")
checkEqual(SensorFormat.watts(19.176), "19.2 W", "watts format")
checkEqual(SensorFormat.watts(nil), "—", "nil watts")
checkEqual(SensorFormat.percentage(36), "36%", "percentage format")
checkEqual(SensorFormat.percentage(nil), "—", "nil percentage")
checkEqual(SensorFormat.rpm(1528.598), "1529 RPM", "rpm format")
checkEqual(SensorFormat.rpm(nil), "—", "nil rpm")
checkEqual(SensorFormat.fanSpeedDetail(actualRPM: 1528.598, maxRPM: 4296), "1529 RPM / 4296 RPM", "fan detail")
checkEqual(SensorFormat.fanSpeedDetail(actualRPM: nil, maxRPM: 4296), "转速不可用", "fan detail missing actual")
checkEqual(SensorFormat.fanSpeedDetail(actualRPM: 1528.598, maxRPM: nil), "转速不可用", "fan detail missing max")
checkEqual(SensorFormat.sensorName(forTemperatureKey: "TCDX"), "SoC Die Max · TCDX", "TCDX name")
checkEqual(SensorFormat.sensorName(forTemperatureKey: "TCMz"), "CPU Die Max · TCMz", "TCMz name")
checkEqual(SensorFormat.sensorName(forTemperatureKey: "TCMb"), "CPU Virtual Die · TCMb", "TCMb name")
checkEqual(SensorFormat.sensorName(forTemperatureKey: nil), "传感器不可用", "missing name")
checkEqual(SensorFormat.temperatureCelsius(.infinity), "—", "infinite temperature rejected")
checkEqual(SensorFormat.menuBarTemperature(.nan), "—", "NaN temperature rejected")

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
