import Foundation

/// Reads the requested sensors once from the given source.
///
/// AppleSMC key map (Apple Silicon):
///   SoC temperature     TCDX ("SoC Die Max"), falls back to TCMz / TCMb
///   Fans                FNum count, F<n>Ac actual RPM, F<n>Mx maximum RPM
///   Charger input       ID0R current (A), PDTR input power (W)
///   Battery current     B0AC signed mA; positive = charging into battery
public final class SensorSampler {
    private let source: SMCReading

    private static let socTemperatureKeys = ["TCDX", "TCMz", "TCMb"]
    private static let maxFanCount = 16

    public init(source: SMCReading) {
        self.source = source
    }

    public func sample() -> SensorSnapshot {
        let (temperature, temperatureKey) = readSoCTemperature()
        let fans = readFans()
        let inputCurrent = finite(source.readFloat("ID0R")).map { Double($0) }
        let inputPower = finite(source.readFloat("PDTR")).map { Double($0) }

        var batteryOutput: Double?
        if let rawMilliamps = source.readS16("B0AC") {
            // B0AC is positive while charging into the battery. The UI reports
            // battery *output*, so the sign is inverted.
            let amps = -Double(rawMilliamps) / 1000.0
            batteryOutput = amps == 0 ? 0 : amps
        }

        return SensorSnapshot(
            socTemperatureC: temperature,
            socTemperatureKey: temperatureKey,
            fans: fans,
            chargerInputCurrentA: normalizedZero(inputCurrent),
            chargerInputPowerW: normalizedZero(inputPower),
            batteryOutputCurrentA: batteryOutput
        )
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
