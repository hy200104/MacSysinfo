import Foundation

/// One fan's live reading. `percentage` is actual RPM as a percentage of the
/// fan's maximum RPM (0...100), rounded to the nearest whole percent.
public struct FanReading: Equatable, Sendable {
    public let index: Int
    public let actualRPM: Double?
    public let maxRPM: Double?
    public let percentage: Int?

    public init(index: Int, actualRPM: Double?, maxRPM: Double?) {
        self.index = index
        self.actualRPM = actualRPM
        self.maxRPM = maxRPM
        self.percentage = FanReading.percentage(actualRPM: actualRPM, maxRPM: maxRPM)
    }

    /// Converts an RPM pair to a 0...100 percentage.
    /// Exposed as a static function so the conversion is easy to test.
    public static func percentage(actualRPM: Double?, maxRPM: Double?) -> Int? {
        guard let actual = actualRPM,
              let maximum = maxRPM,
              actual.isFinite,
              maximum.isFinite,
              actual >= 0,
              maximum > 1 else {
            return nil
        }
        let ratio = min(max(actual / maximum, 0), 1)
        return Int((ratio * 100).rounded())
    }
}

/// Whether the battery is supplying the system or receiving charge.
public enum BatteryFlowState: Equatable, Sendable {
    case idle
    case discharging
    case charging
    case unavailable
}

/// A single point-in-time reading. Nothing here is persisted or accumulated.
public struct SensorSnapshot: Equatable, Sendable {
    public let socTemperatureC: Double?
    /// Which AppleSMC key supplied the temperature, e.g. "TCDX".
    public let socTemperatureKey: String?
    public let fans: [FanReading]
    public let chargerInputCurrentA: Double?
    public let chargerInputPowerW: Double?
    /// Positive = battery supplying the system (discharging).
    /// Negative = current flowing into the battery (charging).
    public let batteryOutputCurrentA: Double?

    public init(socTemperatureC: Double?,
                socTemperatureKey: String?,
                fans: [FanReading],
                chargerInputCurrentA: Double?,
                chargerInputPowerW: Double?,
                batteryOutputCurrentA: Double?) {
        self.socTemperatureC = socTemperatureC
        self.socTemperatureKey = socTemperatureKey
        self.fans = fans
        self.chargerInputCurrentA = chargerInputCurrentA
        self.chargerInputPowerW = chargerInputPowerW
        self.batteryOutputCurrentA = batteryOutputCurrentA
    }

    public var batteryFlowState: BatteryFlowState {
        guard let current = batteryOutputCurrentA else { return .unavailable }
        if current > 0 { return .discharging }
        if current < 0 { return .charging }
        return .idle
    }
}
