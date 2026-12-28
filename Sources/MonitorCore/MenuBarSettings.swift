import Foundation

/// Readings that can be shown next to the menu bar icon.
public enum MenuBarMetric: String, CaseIterable, Hashable, Sendable {
    case socTemperature
    case chargerInputCurrent
    case chargerInputPower
    case batteryOutputPower
    case systemTotalPower
    case fanSpeed
    case memoryPressure
    case swapUsed

    /// Name shown in settings and tooltips.
    public var title: String {
        switch self {
        case .socTemperature: return "SoC 温度"
        case .chargerInputCurrent: return "充电器输入电流"
        case .chargerInputPower: return "充电器输入功率"
        case .batteryOutputPower: return "电池输出功率"
        case .systemTotalPower: return "整机功耗"
        case .fanSpeed: return "风扇转速"
        case .memoryPressure: return "内存压力"
        case .swapUsed: return "Swap 使用量"
        }
    }

    /// Compact menu bar text, e.g. "53°", "26.6W", "0.69A", "36%".
    public func menuBarValue(for snapshot: SensorSnapshot) -> String {
        switch self {
        case .socTemperature:
            return SensorFormat.menuBarTemperature(snapshot.socTemperatureC)
        case .chargerInputCurrent:
            return SensorFormat.menuBarAmps(snapshot.chargerInputCurrentA)
        case .chargerInputPower:
            return SensorFormat.menuBarWatts(snapshot.chargerInputPowerW)
        case .batteryOutputPower:
            return SensorFormat.menuBarWatts(snapshot.batteryOutputPowerW)
        case .systemTotalPower:
            return SensorFormat.menuBarWatts(snapshot.systemTotalPowerW)
        case .fanSpeed:
            return SensorFormat.menuBarPercentage(snapshot.peakFanPercentage)
        case .memoryPressure:
            return SensorFormat.menuBarPercentage(snapshot.memoryPressurePercent)
        case .swapUsed:
            return SensorFormat.menuBarBytes(snapshot.swapUsedBytes)
        }
    }

    /// Full-length reading used in the status item tooltip, e.g. "26.6 W".
    public func detailedValue(for snapshot: SensorSnapshot) -> String {
        switch self {
        case .socTemperature:
            return SensorFormat.temperatureCelsius(snapshot.socTemperatureC)
        case .chargerInputCurrent:
            return SensorFormat.amps(snapshot.chargerInputCurrentA)
        case .chargerInputPower:
            return SensorFormat.watts(snapshot.chargerInputPowerW)
        case .batteryOutputPower:
            return SensorFormat.watts(snapshot.batteryOutputPowerW)
        case .systemTotalPower:
            return SensorFormat.watts(snapshot.systemTotalPowerW)
        case .fanSpeed:
            return SensorFormat.percentage(snapshot.peakFanPercentage)
        case .memoryPressure:
            return SensorFormat.percentage(snapshot.memoryPressurePercent)
        case .swapUsed:
            return SensorFormat.swapUsage(usedBytes: snapshot.swapUsedBytes,
                                          totalBytes: snapshot.swapTotalBytes)
        }
    }
}

/// Pure, value-type menu bar selection. The app layer persists `encoded`
/// (a list of `MenuBarMetric` raw values in canonical order) and restores it
/// with `decode(_:)`.
public struct MenuBarSettings: Equatable, Sendable {
    /// Preference key under which the selection is stored in UserDefaults.
    public static let defaultsKey = "menuBarItems"

    /// Shown when no preference has been saved yet.
    public static let defaultSelection: [MenuBarMetric] = [.socTemperature]

    public static let `default` = MenuBarSettings()

    public let selection: Set<MenuBarMetric>

    public init(selection: Set<MenuBarMetric> = Set(MenuBarSettings.defaultSelection)) {
        self.selection = selection
    }

    /// Selection in canonical display order.
    public var orderedMetrics: [MenuBarMetric] {
        MenuBarMetric.allCases.filter(selection.contains)
    }

    /// Storage representation: raw values in canonical order.
    public var encoded: [String] {
        orderedMetrics.map(\.rawValue)
    }

    /// Restores a stored selection.
    /// - `nil` (nothing saved yet) → the default, temperature only.
    /// - An empty list → the user explicitly cleared every item (icon only).
    /// - Unknown identifiers are ignored; if none are recognised the default
    ///   is used so a corrupt value never hides every reading.
    public static func decode(_ stored: [String]?) -> MenuBarSettings {
        guard let stored else { return .default }
        if stored.isEmpty { return MenuBarSettings(selection: []) }
        let known = Set(stored.compactMap(MenuBarMetric.init(rawValue:)))
        return known.isEmpty ? .default : MenuBarSettings(selection: known)
    }

    public func isEnabled(_ metric: MenuBarMetric) -> Bool {
        selection.contains(metric)
    }

    /// Returns a copy with `metric` turned on or off.
    public func setting(_ metric: MenuBarMetric, enabled: Bool) -> MenuBarSettings {
        var next = selection
        if enabled {
            next.insert(metric)
        } else {
            next.remove(metric)
        }
        return MenuBarSettings(selection: next)
    }

    /// The status item title: compact values in canonical order separated by a
    /// single space, e.g. "53° 26.6W 36%". Empty when nothing is selected.
    public func title(for snapshot: SensorSnapshot) -> String {
        orderedMetrics.map { $0.menuBarValue(for: snapshot) }.joined(separator: " ")
    }

    /// Status item tooltip listing each selected reading with its full value.
    public func tooltip(for snapshot: SensorSnapshot) -> String {
        let parts = orderedMetrics.map { "\($0.title) \($0.detailedValue(for: snapshot))" }
        guard !parts.isEmpty else { return "MacSysinfo · 点击查看详情" }
        return parts.joined(separator: " · ") + " · 点击查看详情"
    }
}
