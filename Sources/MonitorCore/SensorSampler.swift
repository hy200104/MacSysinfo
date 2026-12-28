import Foundation

/// Reads the requested sensors once from the given source.
///
/// AppleSMC key map (Apple Silicon):
///   SoC temperature     TCDX ("SoC Die Max"), falls back to TCMz / TCMb
///   Fans                FNum count, F<n>Ac actual RPM, F<n>Mx maximum RPM
///   Charger input       ID0R current (A), PDTR input power (W)
///   Battery power       B0AC signed mA (positive = charging into battery)
///                       times B0AV battery voltage (mV), sign inverted so
///                       positive = supplying the system. Falls back to PPBR.
///   System power        PSTR (W); falls back to PDTR + PPBR
///
/// Everything else (memory pressure, swap usage) comes from `MemoryReading`:
/// `host_statistics64` + `hw.memsize` and `sysctl vm.swapusage`.
public final class SensorSampler {
    private let source: SMCReading
    private let memory: MemoryReading

    private static let socTemperatureKeys = ["TCDX", "TCMz", "TCMb"]
    private static let maxFanCount = 16

    public init(source: SMCReading, memory: MemoryReading = SystemMemoryReader()) {
        self.source = source
        self.memory = memory
    }

    public func sample() -> SensorSnapshot {
        let (temperature, temperatureKey) = readSoCTemperature()
        let fans = readFans()
        let inputCurrent = finite(source.readFloat("ID0R")).map { Double($0) }
        let inputPower = finite(source.readFloat("PDTR")).map { Double($0) }
        let batteryOutputPower = readBatteryOutputPower()
        let systemTotalPower = readSystemTotalPower(chargerInputPower: inputPower)
        let counters = memory.readCounters()
        let swap = memory.readSwapUsage()

        return SensorSnapshot(
            socTemperatureC: temperature,
            socTemperatureKey: temperatureKey,
            fans: fans,
            chargerInputCurrentA: normalizedZero(inputCurrent),
            chargerInputPowerW: normalizedZero(inputPower),
            batteryOutputPowerW: batteryOutputPower,
            systemTotalPowerW: systemTotalPower,
            memoryPressurePercent: counters.flatMap { MemoryMetrics.pressurePercent(from: $0) },
            swapUsedBytes: swap?.usedBytes,
            swapTotalBytes: swap?.totalBytes
        )
    }

    /// Battery output power in watts, positive while the battery supplies the
    /// system. `B0AC` is positive while charging into the battery and `B0AV` is
    /// the battery voltage in millivolts, so output power is
    /// `-(B0AC / 1000) × (B0AV / 1000)`. On Macs without `B0AC`, the SMC's
    /// direct `PPBR` power reading is used instead. A zero `B0AC` means the
    /// battery is idle and is reported as exactly 0 W.
    private func readBatteryOutputPower() -> Double? {
        if let rawMilliamps = source.readS16("B0AC") {
            if rawMilliamps == 0 { return 0 }
            if let rawMillivolts = source.readU16("B0AV") {
                let amps = -Double(rawMilliamps) / 1000.0
                let volts = Double(rawMillivolts) / 1000.0
                return normalizedZero(amps * volts)
            }
        }
        return normalizedZero(finite(source.readFloat("PPBR")).map { Double($0) })
    }

    /// Whole-machine power draw in watts: `PSTR` is the power the Mac consumes
    /// from the charger and the battery (excluding power going into the
    /// battery). If a Mac does not expose `PSTR`, estimate with `PDTR + PPBR`.
    private func readSystemTotalPower(chargerInputPower: Double?) -> Double? {
        if let pstr = finite(source.readFloat("PSTR")) {
            return normalizedZero(Double(pstr))
        }
        guard let charger = chargerInputPower,
              let battery = finite(source.readFloat("PPBR")) else {
            return nil
        }
        return normalizedZero(charger + Double(battery))
    }

    private func readSoCTemperature() -> (Double?, String?) {
        for key in SensorSampler.socTemperatureKeys {
            if let value = finite(source.readFloat(key)),
               value > 1.0, value < 150.0 {
                return (Double(value), key)
            }
        }
        return (nil, nil)
    }

    private func readFans() -> [FanReading] {
        var fans: [FanReading] = []

        if let count = source.readU8("FNum") {
            let total = min(Int(count), SensorSampler.maxFanCount)
            for index in 0..<total {
                let actual = finite(source.readFloat("F\(index)Ac")).map { Double($0) }
                let maximum = finite(source.readFloat("F\(index)Mx")).map { Double($0) }
                fans.append(FanReading(index: index, actualRPM: actual, maxRPM: maximum))
            }
            return fans
        }

        // Some Macs may not expose FNum. Probe the first few contiguous fans.
        for index in 0..<SensorSampler.maxFanCount {
            let actual = finite(source.readFloat("F\(index)Ac")).map { Double($0) }
            let maximum = finite(source.readFloat("F\(index)Mx")).map { Double($0) }
            if actual == nil && maximum == nil {
                break
            }
            fans.append(FanReading(index: index, actualRPM: actual, maxRPM: maximum))
        }
        return fans
    }

    private func finite(_ value: Float?) -> Float? {
        guard let value = value, value.isFinite else { return nil }
        return value
    }

    private func normalizedZero(_ value: Double?) -> Double? {
        guard let value = value else { return nil }
        return value == 0 ? 0 : value
    }
}
