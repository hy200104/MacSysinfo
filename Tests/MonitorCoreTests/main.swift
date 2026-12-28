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

final class FakeMemory: MemoryReading {
    var counters: MemoryCounters?
    var swap: SwapUsage?

    func readCounters() -> MemoryCounters? { counters }
    func readSwapUsage() -> SwapUsage? { swap }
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

// MARK: - Battery output power (W)

checkEqual(BatteryFlowState.idle, BatteryFlowState.idle, "enum sanity")

let batteryVoltageMillivolts: UInt16 = 11654

/// Builds a snapshot from B0AC (mA, positive = charging), B0AV (mV) and PPBR (W).
func batteryPower(mA: Int16?, millivolts: UInt16? = batteryVoltageMillivolts,
                  ppbr: Float? = nil, pstr: Float? = nil, pdtr: Float? = nil) -> SensorSnapshot {
    let fake = FakeSMC()
    fake.s16s["B0AC"] = mA
    fake.u16s["B0AV"] = millivolts
    fake.floats["PPBR"] = ppbr
    fake.floats["PSTR"] = pstr
    fake.floats["PDTR"] = pdtr
    return SensorSampler(source: fake).sample()
}

checkEqual(batteryPower(mA: 0).batteryOutputPowerW, 0.0, "zero mA gives exactly zero watts")
checkEqual(batteryPower(mA: 0).batteryFlowState, .idle, "zero mA is idle even if PPBR is noisy")
checkEqual(batteryPower(mA: nil).batteryOutputPowerW, nil, "missing B0AC and PPBR gives nil")
checkEqual(batteryPower(mA: nil).batteryFlowState, .unavailable, "missing power is unavailable")
checkEqual(batteryPower(mA: 315).batteryOutputPowerW, -3.67101, "charging (+mA) is negative output power")
checkEqual(batteryPower(mA: 315).batteryFlowState, .charging, "charging state")
checkEqual(batteryPower(mA: -1200).batteryOutputPowerW, 13.9848, "discharging (-mA) is positive output power")
checkEqual(batteryPower(mA: -1200).batteryFlowState, .discharging, "discharging state")
check((batteryPower(mA: Int16.min).batteryOutputPowerW ?? 0) > 380, "Int16.min negates cleanly without overflow")
check(batteryPower(mA: -1).batteryOutputPowerW ?? 0 > 0, "small discharge still positive")
checkEqual(batteryPower(mA: -1200, millivolts: 0).batteryOutputPowerW, 0.0, "zero voltage gives zero watts")
checkEqual(batteryPower(mA: -1200, millivolts: nil, ppbr: 4.25).batteryOutputPowerW, Double(Float(4.25)),
           "missing B0AV falls back to PPBR")
checkEqual(batteryPower(mA: -1200, millivolts: nil).batteryOutputPowerW, nil, "missing B0AV and PPBR gives nil")
checkEqual(batteryPower(mA: nil, ppbr: 0.691).batteryOutputPowerW, Double(Float(0.691)),
           "missing B0AC falls back to PPBR watts")
checkEqual(batteryPower(mA: nil, ppbr: 0.691).batteryFlowState, .discharging, "PPBR fallback discharging")
checkEqual(batteryPower(mA: nil, ppbr: -8.0).batteryFlowState, .charging, "negative PPBR is charging")
checkEqual(batteryPower(mA: nil, ppbr: -0.0).batteryOutputPowerW, 0.0, "negative zero PPBR normalised")
checkEqual(batteryPower(mA: nil, ppbr: .nan).batteryOutputPowerW, nil, "NaN PPBR rejected")
checkEqual(batteryPower(mA: nil, ppbr: .infinity).batteryOutputPowerW, nil, "infinite PPBR rejected")
checkEqual(batteryPower(mA: -257).batteryOutputPowerW, 257.0 * 11.654 / 1000.0, "257 mA at 11.654 V")

// MARK: - System total power (W)

checkEqual(batteryPower(mA: nil, ppbr: 7.0, pstr: 26.603, pdtr: 20.0).systemTotalPowerW, Double(Float(26.603)),
           "PSTR preferred over PDTR + PPBR")
checkEqual(batteryPower(mA: nil, ppbr: 7.0, pdtr: 20.0).systemTotalPowerW, Double(Float(20.0)) + Double(Float(7.0)),
           "missing PSTR falls back to PDTR + PPBR")
checkEqual(batteryPower(mA: nil, pdtr: 20.0).systemTotalPowerW, nil, "missing PSTR and PPBR gives nil")
checkEqual(batteryPower(mA: nil, ppbr: 7.0).systemTotalPowerW, nil, "missing PSTR and PDTR gives nil")
checkEqual(batteryPower(mA: nil, pstr: -0.0).systemTotalPowerW, 0.0, "negative zero PSTR normalised")
checkEqual(batteryPower(mA: nil, ppbr: 1.5, pstr: .nan, pdtr: 20.0).systemTotalPowerW, Double(Float(20.0)) + Double(Float(1.5)),
           "NaN PSTR falls back to PDTR + PPBR")
checkEqual(batteryPower(mA: nil, pstr: .infinity).systemTotalPowerW, nil, "infinite PSTR without fallback gives nil")
checkEqual(batteryPower(mA: nil, pstr: 34.5).batteryFlowState, .unavailable, "total power alone does not imply battery flow")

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
                    "ID0R": 0.685, "PDTR": 19.176, "PSTR": 26.603]
        f.u8s = ["FNum": 2]
        f.s16s = ["B0AC": 0]
        f.u16s = ["B0AV": 11654]
    }
    checkEqual(s.socTemperatureC, Double(Float(53.448)), "TCDX preferred")
    checkEqual(s.socTemperatureKey, "TCDX", "TCDX key reported")
    checkEqual(s.fans.count, 2, "two fans")
    checkEqual(s.fans[0].percentage, 36, "fan 1 percentage")
    checkEqual(s.fans[1].percentage, 35, "fan 2 percentage")
    checkEqual(s.fans[0].actualRPM, Double(Float(1528.598)), "fan 1 actual")
    checkEqual(s.chargerInputCurrentA, Double(Float(0.685)), "charger current")
    checkEqual(s.chargerInputPowerW, Double(Float(19.176)), "charger power")
    checkEqual(s.systemTotalPowerW, Double(Float(26.603)), "system total power from PSTR")
    checkEqual(s.batteryOutputPowerW, 0.0, "battery 0 mA")
    checkEqual(s.batteryFlowState, .idle, "idle flow state")
    checkEqual(s.peakFanPercentage, 36, "peak fan percentage is the fastest fan")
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
        f.u16s = ["B0AV": 11654]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.batteryOutputPowerW, 0.35 * 11.654, "discharging positive output power")
    checkEqual(s.batteryFlowState, .discharging, "discharging state")
    checkEqual(s.peakFanPercentage, nil, "no fans means no peak percentage")
}

do {
    let s = sample { f in
        f.s16s = ["B0AC": 350]
        f.u16s = ["B0AV": 11654]
        f.u8s = ["FNum": 0]
    }
    checkEqual(s.batteryOutputPowerW, -0.35 * 11.654, "charging negative output power")
    checkEqual(s.batteryFlowState, .charging, "charging state")
    checkEqual(s.batteryFlowState, .charging, "charging state is derived from power")
}

do {
    let s = sample { f in
        f.floats = ["F0Ac": 1000, "F0Mx": 2000, "F1Ac": 3000, "F1Mx": 4000, "PPBR": 0.691, "PSTR": 26.603]
        f.u8s = ["FNum": 2]
    }
    checkEqual(s.peakFanPercentage, 75, "peak fan percentage picks the highest fan")
    checkEqual(s.batteryOutputPowerW, Double(Float(0.691)), "live PPBR sample value")
    checkEqual(s.systemTotalPowerW, Double(Float(26.603)), "live PSTR sample value")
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
checkEqual(SensorFormat.watts(-0.04), "0.0 W", "negative near-zero watts never prints a minus sign")
checkEqual(SensorFormat.watts(-8.0, signed: true), "-8.0 W", "negative signed watts")
checkEqual(SensorFormat.watts(0.35, signed: true), "+0.4 W", "positive signed watts")
checkEqual(SensorFormat.watts(0.0, signed: true), "0.0 W", "zero unsigned plus")
checkEqual(SensorFormat.watts(.infinity), "—", "infinite watts rejected")
checkEqual(SensorFormat.menuBarWatts(26.603), "26.6W", "menu bar watts")
checkEqual(SensorFormat.menuBarWatts(0.691), "0.7W", "menu bar watts rounds to 1 decimal")
checkEqual(SensorFormat.menuBarWatts(-0.04), "0.0W", "menu bar watts normalises rounded negative zero")
checkEqual(SensorFormat.menuBarWatts(nil), "—", "menu bar watts nil")
checkEqual(SensorFormat.menuBarWatts(.nan), "—", "menu bar watts NaN")
checkEqual(SensorFormat.menuBarAmps(Double(Float(0.685))), "0.69A", "menu bar amps")
checkEqual(SensorFormat.menuBarAmps(-0.0), "0.00A", "menu bar amps negative zero")
checkEqual(SensorFormat.menuBarAmps(nil), "—", "menu bar amps nil")
checkEqual(SensorFormat.menuBarPercentage(36), "36%", "menu bar percentage")
checkEqual(SensorFormat.menuBarPercentage(nil), "—", "menu bar percentage nil")
checkEqual(SensorFormat.menuBarTemperature(-0.4), "0°", "menu bar temperature normalises rounded negative zero")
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

// MARK: - Memory pressure

func memoryCounters(totalPages: UInt64 = 1000, pageSize: UInt64 = 4096,
                    active: UInt64 = 0, inactive: UInt64 = 0, free: UInt64 = 0,
                    speculative: UInt64 = 0, wired: UInt64 = 0,
                    compressed: UInt64 = 0) -> MemoryCounters {
    MemoryCounters(totalBytes: totalPages * pageSize, pageSize: pageSize,
                   activePages: active, inactivePages: inactive, freePages: free,
                   speculativePages: speculative, wiredPages: wired,
                   compressedPages: compressed)
}

checkEqual(MemoryMetrics.pressurePercent(
    from: memoryCounters(active: 300, inactive: 200, free: 100, speculative: 50)), 35,
    "pressure is the non-available share of physical memory")
checkEqual(MemoryMetrics.pressurePercent(
    from: memoryCounters(active: 300, inactive: 200, free: 100, speculative: 50,
                         wired: 200, compressed: 150)), 35,
    "wired and compressed pages are already outside the available queues")
checkEqual(MemoryMetrics.pressurePercent(
    from: memoryCounters(active: 400, inactive: 300, free: 200, speculative: 100)), 0,
    "all pages available is 0%")
checkEqual(MemoryMetrics.pressurePercent(from: memoryCounters()), 100,
           "no available pages is 100%")
checkEqual(MemoryMetrics.pressurePercent(
    from: memoryCounters(active: 900, inactive: 900, free: 900, speculative: 900)), 0,
    "available pages above total clamp to 0%")
checkEqual(MemoryMetrics.pressurePercent(from: memoryCounters(totalPages: 3, active: 2)), 33,
           "one third used rounds down to 33%")
checkEqual(MemoryMetrics.pressurePercent(from: memoryCounters(totalPages: 3, free: 1)), 67,
           "two thirds used rounds up to 67%")
checkEqual(MemoryMetrics.pressurePercent(
    from: memoryCounters(totalPages: 1048576, active: 333785, inactive: 330858,
                         free: 5767, speculative: 2077)), 36,
    "live page counts give 36% on the 16 GB reference machine")
checkEqual(MemoryMetrics.pressurePercent(
    from: MemoryCounters(totalBytes: 0, pageSize: 4096, activePages: 0, inactivePages: 0,
                         freePages: 0, speculativePages: 0, wiredPages: 0,
                         compressedPages: 0)), nil, "zero total gives nil")
checkEqual(MemoryMetrics.pressurePercent(
    from: MemoryCounters(totalBytes: 4096, pageSize: 0, activePages: 0, inactivePages: 0,
                         freePages: 0, speculativePages: 0, wiredPages: 0,
                         compressedPages: 0)), nil, "zero page size gives nil")
checkEqual(MemoryMetrics.pressurePercent(from: memoryCounters(totalPages: 0)), nil,
           "buffer smaller than one page gives nil")

// MARK: - Bytes and swap formatting

checkEqual(SensorFormat.bytes(0), "0 B", "zero bytes")
checkEqual(SensorFormat.bytes(512), "512 B", "bytes below 1 KB")
checkEqual(SensorFormat.bytes(1024), "1.0 KB", "1 KB")
checkEqual(SensorFormat.bytes(824_967_168), "786.8 MB", "swap used in MB")
checkEqual(SensorFormat.bytes(2_147_483_648), "2.0 GB", "swap total in GB")
checkEqual(SensorFormat.bytes(1 << 40), "1.0 TB", "1 TB")
checkEqual(SensorFormat.menuBarBytes(824_967_168), "787MB", "menu bar swap used")
checkEqual(SensorFormat.menuBarBytes(2_147_483_648), "2.0GB", "menu bar swap one decimal for GB")
checkEqual(SensorFormat.menuBarBytes(0), "0B", "menu bar zero bytes")
checkEqual(SensorFormat.menuBarBytes(1_500_000), "1MB", "menu bar megabytes rounded")
checkEqual(SensorFormat.menuBarBytes(1536), "2KB", "menu bar kilobytes rounded")
checkEqual(SensorFormat.menuBarBytes(nil), "—", "menu bar bytes nil")
checkEqual(SensorFormat.swapUsage(usedBytes: 824_967_168, totalBytes: 2_147_483_648),
           "786.8 MB / 2.0 GB", "swap usage used / total")
checkEqual(SensorFormat.swapUsage(usedBytes: 0, totalBytes: 0), "0 B / 0 B",
           "zero swap usage is still formatted")
checkEqual(SensorFormat.swapUsage(usedBytes: nil, totalBytes: 2_147_483_648), "—",
           "swap usage needs both used and total")
checkEqual(SensorFormat.swapUsage(usedBytes: 1024, totalBytes: nil), "—",
           "swap usage with only used is unavailable")

// MARK: - Menu bar settings

let richSnapshot = SensorSnapshot(
    socTemperatureC: 53.448, socTemperatureKey: "TCDX",
    fans: [FanReading(index: 0, actualRPM: 1528.598, maxRPM: 4296),
           FanReading(index: 1, actualRPM: 1643.468, maxRPM: 4744)],
    chargerInputCurrentA: Double(Float(0.685)), chargerInputPowerW: 19.176,
    batteryOutputPowerW: 0.0, systemTotalPowerW: 26.603,
    memoryPressurePercent: 37, swapUsedBytes: 824_967_168, swapTotalBytes: 2_147_483_648)

let emptySnapshot = SensorSnapshot(
    socTemperatureC: nil, socTemperatureKey: nil, fans: [],
    chargerInputCurrentA: nil, chargerInputPowerW: nil,
    batteryOutputPowerW: nil, systemTotalPowerW: nil,
    memoryPressurePercent: nil, swapUsedBytes: nil, swapTotalBytes: nil)

checkEqual(MenuBarMetric.allCases.count, 8, "eight selectable menu bar readings")
checkEqual(MenuBarMetric.allCases.map(\.rawValue),
           ["socTemperature", "chargerInputCurrent", "chargerInputPower",
            "batteryOutputPower", "systemTotalPower", "fanSpeed",
            "memoryPressure", "swapUsed"],
           "stable raw values and canonical order")
checkEqual(MenuBarMetric.allCases.map(\.title),
           ["SoC 温度", "充电器输入电流", "充电器输入功率", "电池输出功率", "整机功耗", "风扇转速",
            "内存压力", "Swap 使用量"],
           "menu bar metric titles")

checkEqual(MenuBarSettings.default.orderedMetrics, [.socTemperature], "default shows temperature only")
checkEqual(MenuBarSettings.default.encoded, ["socTemperature"], "default encoded form")
checkEqual(MenuBarSettings.default.title(for: richSnapshot), "53°", "default menu bar title")
checkEqual(MenuBarSettings.default.tooltip(for: richSnapshot),
           "SoC 温度 53.4 °C · 点击查看详情", "default tooltip")

let allMetrics = MenuBarSettings(selection: Set(MenuBarMetric.allCases))
checkEqual(allMetrics.orderedMetrics, MenuBarMetric.allCases, "all selected keeps canonical order")
checkEqual(allMetrics.title(for: richSnapshot), "53° 0.69A 19.2W 0.0W 26.6W 36% 37% 787MB",
           "full title composition")
checkEqual(allMetrics.title(for: emptySnapshot), "— — — — — — — —",
           "unavailable metrics show em dashes")
checkEqual(allMetrics.tooltip(for: richSnapshot),
           "SoC 温度 53.4 °C · 充电器输入电流 0.69 A · 充电器输入功率 19.2 W · 电池输出功率 0.0 W · 整机功耗 26.6 W · 风扇转速 36% · 内存压力 37% · Swap 使用量 786.8 MB / 2.0 GB · 点击查看详情",
           "full tooltip composition")

let pair = MenuBarSettings(selection: [.fanSpeed, .systemTotalPower])
checkEqual(pair.title(for: richSnapshot), "26.6W 36%", "selection order does not affect title order")
checkEqual(pair.encoded, ["systemTotalPower", "fanSpeed"], "encoded follows canonical order")

do {
    checkEqual(MenuBarSettings.decode(nil), .default, "nil storage gives default")
    checkEqual(MenuBarSettings.decode(["socTemperature", "fanSpeed"]).title(for: richSnapshot), "53° 36%",
               "decode restores selected metrics")
    checkEqual(MenuBarSettings.decode(["fanSpeed", "fanSpeed", "socTemperature"]), MenuBarSettings(selection: [.socTemperature, .fanSpeed]),
               "duplicates collapse")
    checkEqual(MenuBarSettings.decode(["nonsense", "fanSpeed"]).orderedMetrics, [.fanSpeed],
               "unknown identifiers are ignored")
    checkEqual(MenuBarSettings.decode(["nonsense"]), .default, "only unknown identifiers gives default")
    checkEqual(MenuBarSettings.decode([]).orderedMetrics, [], "explicit empty selection is preserved")
    checkEqual(MenuBarSettings.decode([]).title(for: richSnapshot), "", "empty selection has no title text")
    checkEqual(MenuBarSettings.decode([]).tooltip(for: richSnapshot), "MacSysinfo · 点击查看详情",
               "empty selection tooltip")
    checkEqual(MenuBarSettings.decode(allMetrics.encoded).encoded, allMetrics.encoded, "encode/decode round-trip")
}

let withoutTemperature = MenuBarSettings.default.setting(.socTemperature, enabled: false)
checkEqual(withoutTemperature.orderedMetrics, [], "temperature can be turned off")
checkEqual(withoutTemperature.tooltip(for: richSnapshot), "MacSysinfo · 点击查看详情",
           "tooltip without readings")
checkEqual(withoutTemperature.setting(.fanSpeed, enabled: true).title(for: richSnapshot), "36%",
           "fan percentage alone")
checkEqual(allMetrics.setting(.socTemperature, enabled: false).setting(.socTemperature, enabled: true), allMetrics,
           "setting is reversible")
checkEqual(MenuBarSettings.default.title(for: emptySnapshot), "—", "unavailable temperature in menu bar")

let memoryPair = MenuBarSettings(selection: [.swapUsed, .memoryPressure])
checkEqual(memoryPair.title(for: richSnapshot), "37% 787MB",
           "memory pressure and swap appear after the existing readings")
checkEqual(memoryPair.encoded, ["memoryPressure", "swapUsed"],
           "memory metrics are stored in canonical order")
checkEqual(MenuBarSettings.decode(["memoryPressure", "swapUsed"]), memoryPair,
           "memory selections decode")

// MARK: - Sampler memory wiring

do {
    let fake = FakeSMC()
    fake.u8s = ["FNum": 0]
    let memory = FakeMemory()
    memory.counters = memoryCounters(totalPages: 1000, active: 300, inactive: 200,
                                     free: 100, speculative: 50)
    memory.swap = SwapUsage(usedBytes: 824_967_168, totalBytes: 2_147_483_648)
    let s = SensorSampler(source: fake, memory: memory).sample()
    checkEqual(s.memoryPressurePercent, 35, "sampler maps memory pressure")
    checkEqual(s.swapUsedBytes, 824_967_168, "sampler maps swap used bytes")
    checkEqual(s.swapTotalBytes, 2_147_483_648, "sampler maps swap total bytes")
}

do {
    let fake = FakeSMC()
    fake.u8s = ["FNum": 0]
    let s = SensorSampler(source: fake, memory: FakeMemory()).sample()
    checkEqual(s.memoryPressurePercent, nil, "missing memory counters give nil pressure")
    checkEqual(s.swapUsedBytes, nil, "missing swap gives nil used bytes")
    checkEqual(s.swapTotalBytes, nil, "missing swap gives nil total bytes")
    checkEqual(MenuBarSettings(selection: [.memoryPressure, .swapUsed]).title(for: s), "— —",
               "unavailable memory readings show em dashes")
}

do {
    let reader = SystemMemoryReader()
    if let counters = reader.readCounters(),
       let percent = MemoryMetrics.pressurePercent(from: counters) {
        check((0...100).contains(percent), "live memory pressure is a 0...100 percentage")
        check(counters.pageSize > 0 && counters.totalBytes > 0,
              "live memory counters report page size and total")
    }
    if let swap = reader.readSwapUsage() {
        check(swap.usedBytes <= swap.totalBytes, "live swap used never exceeds total")
    }
}

print("\(checks) checks, \(failures) failures")
exit(failures == 0 ? 0 : 1)
