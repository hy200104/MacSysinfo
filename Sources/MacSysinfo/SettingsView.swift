import SwiftUI
import MonitorCore

/// Holds the menu bar selection while the settings window is open and hands
/// every change to the app delegate, which persists it and refreshes the
/// status item immediately.
@MainActor
final class MenuBarSettingsStore: ObservableObject {
    @Published private(set) var settings: MenuBarSettings
    private let onCommit: (MenuBarSettings) -> Void

    init(initial: MenuBarSettings, onCommit: @escaping (MenuBarSettings) -> Void) {
        settings = initial
        self.onCommit = onCommit
    }

    func isEnabled(_ metric: MenuBarMetric) -> Bool {
        settings.isEnabled(metric)
    }

    func set(_ metric: MenuBarMetric, enabled: Bool) {
        commit(settings.setting(metric, enabled: enabled))
    }

    func restoreDefaults() {
        commit(.default)
    }

    private func commit(_ next: MenuBarSettings) {
        guard next != settings else { return }
        settings = next
        onCommit(next)
    }
}

/// The settings window: pick which readings appear next to the menu bar icon.
struct SettingsView: View {
    @ObservedObject var store: MenuBarSettingsStore
    @ObservedObject var model: MonitorModel
    let onClose: () -> Void

    private let cardShape = RoundedRectangle(cornerRadius: 10, style: .continuous)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("菜单栏显示")
                        .font(.system(size: 13, weight: .semibold))
                    Text("选择在菜单栏图标旁显示的读数，可同时显示多项。")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                metricList

                Text("菜单栏按上方顺序依次显示所选读数；一个都不选时只显示图标。项目较多时，系统可能隐藏部分图标。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)

            Divider()

            footer
        }
        .frame(width: 420)
    }

    private var metricList: some View {
        VStack(spacing: 0) {
            ForEach(Array(MenuBarMetric.allCases.enumerated()), id: \.element) { position, metric in
                if position > 0 {
                    Divider().opacity(0.6)
                }
                metricRow(metric)
            }
        }
        .background(cardShape.fill(Color.primary.opacity(0.045)))
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func metricRow(_ metric: MenuBarMetric) -> some View {
        let enabled = Binding<Bool>(
            get: { store.isEnabled(metric) },
            set: { store.set(metric, enabled: $0) })

        return HStack(spacing: 10) {
            Image(systemName: metric.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 18)
            Toggle(isOn: enabled) {
                Text(metric.title)
                    .font(.system(size: 13))
            }
            .toggleStyle(.checkbox)
            Spacer(minLength: 8)
            Text(model.snapshot.menuBarPreview(for: metric))
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel("当前值 \(model.snapshot.menuBarPreview(for: metric))")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onTapGesture {
            store.set(metric, enabled: !store.isEnabled(metric))
        }
        .accessibilityElement(children: .contain)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            Button("恢复默认") {
                store.restoreDefaults()
            }
            .controlSize(.small)
            .disabled(store.settings == .default)

            Spacer()

            Text("MacSysinfo \(Bundle.main.shortVersion)")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)

            Button("完成", action: onClose)
                .controlSize(.small)
                .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}

private extension MenuBarMetric {
    var symbolName: String {
        switch self {
        case .socTemperature: return "thermometer.medium"
        case .chargerInputCurrent: return "bolt.horizontal"
        case .chargerInputPower: return "powerplug"
        case .batteryOutputPower: return "battery.50"
        case .systemTotalPower: return "desktopcomputer"
        case .fanSpeed: return "fanblades"
        case .memoryPressure: return "memorychip"
        case .swapUsed: return "arrow.left.arrow.right"
        }
    }
}

private extension SensorSnapshot {
    /// Value shown at the end of each settings row; "—" when unavailable.
    func menuBarPreview(for metric: MenuBarMetric) -> String {
        let value = metric.menuBarValue(for: self)
        return value == SensorFormat.unavailable ? value : "当前 \(value)"
    }
}

extension Bundle {
    var shortVersion: String {
        (object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.2"
    }
}
