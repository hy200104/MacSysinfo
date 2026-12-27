import Foundation

/// User-facing number formatting. Uses the POSIX locale so decimals are always
/// a dot, and returns an em dash whenever a sensor is unavailable.
public enum SensorFormat {
    public static let unavailable = "—"

    private static func posix(_ value: Double, decimals: Int) -> String {
        // Normalise negative zero so it never renders as "-0.00". Values that
        // round to zero (e.g. -0.04 at one decimal) are normalised too.
        let clean = value == 0 ? 0 : value
        let text = String(format: "%.\(decimals)f", locale: Locale(identifier: "en_US_POSIX"), clean)
        if text.hasPrefix("-"), text.dropFirst().allSatisfy({ $0 == "0" || $0 == "." }) {
            return String(text.dropFirst())
        }
        return text
    }

    public static func temperatureCelsius(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        return "\(posix(value, decimals: 1)) °C"
    }

    public static func menuBarTemperature(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        return "\(Int(value.rounded()))°"
    }

    /// Compact menu bar watts, e.g. "26.6W": one decimal, no space.
    public static func menuBarWatts(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        return "\(posix(value, decimals: 1))W"
    }

    /// Compact menu bar amps, e.g. "0.69A": two decimals, no space.
    public static func menuBarAmps(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        return "\(posix(value, decimals: 2))A"
    }

    /// Compact menu bar percentage, e.g. "36%".
    public static func menuBarPercentage(_ value: Int?) -> String {
        percentage(value)
    }

    public static func amps(_ value: Double?, signed: Bool = false) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        let text = posix(value, decimals: 2)
        if signed && value > 0 {
            return "+\(text) A"
        }
        return "\(text) A"
    }

    public static func watts(_ value: Double?, signed: Bool = false) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        let text = posix(value, decimals: 1)
        if signed && value > 0 {
            return "+\(text) W"
        }
        return "\(text) W"
    }

    public static func percentage(_ value: Int?) -> String {
        guard let value = value else { return unavailable }
        return "\(value)%"
    }

    public static func rpm(_ value: Double?) -> String {
        guard let value = value, value.isFinite else { return unavailable }
        return "\(Int(value.rounded())) RPM"
    }

    public static func fanSpeedDetail(actualRPM: Double?, maxRPM: Double?) -> String {
        guard let actual = actualRPM, actual.isFinite,
              let maximum = maxRPM, maximum.isFinite else {
            return "转速不可用"
        }
        return "\(rpm(actual)) / \(rpm(maximum))"
    }

    public static func sensorName(forTemperatureKey key: String?) -> String {
        switch key {
        case "TCDX": return "SoC Die Max · TCDX"
        case "TCMz": return "CPU Die Max · TCMz"
        case "TCMb": return "CPU Virtual Die · TCMb"
        default: return "传感器不可用"
        }
    }
}
