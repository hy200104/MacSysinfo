import AppKit
import SwiftUI
import MonitorCore

/// The popover content: a compact, native-looking live dashboard.
struct MonitorView: View {
    @ObservedObject var model: MonitorModel
    let onSettings: () -> Void
    let onQuit: () -> Void

    private let panelWidth: CGFloat = 348

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    private let cardFill = Color.primary.opacity(0.055)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            temperatureCard
            powerCard
            memoryCard
            fanCard
            footer
        }
        .padding(16)
        .frame(width: panelWidth)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            Text("MacSysinfo")
                .font(.system(size: 15, weight: .semibold))
            Spacer()
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
            Text("实时")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("实时刷新")
            Button(action: onSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("菜单栏显示设置")
            .accessibilityLabel("菜单栏显示设置")
        }
    }

    // MARK: - SoC temperature

    private var temperatureCard: some View {
        let snapshot = model.snapshot
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: "thermometer.medium")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("SoC 温度")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }

            Text(SensorFormat.temperatureCelsius(snapshot.socTemperatureC))
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(snapshot.socTemperatureC == nil ? Color.secondary : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(SensorFormat.sensorName(forTemperatureKey: snapshot.socTemperatureKey))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(cardFill))
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Charger and battery

    private var powerCard: some View {
        let snapshot = model.snapshot
        return VStack(spacing: 0) {
            MetricRow(title: "充电器输入电流",
                      value: SensorFormat.amps(snapshot.chargerInputCurrentA))
            Divider().opacity(0.5)
            MetricRow(title: "充电器输入功率",
                      value: SensorFormat.watts(snapshot.chargerInputPowerW))
            Divider().opacity(0.5)
            MetricRow(title: "电池输出功率",
                      value: SensorFormat.watts(snapshot.batteryOutputPowerW, signed: true))
            Divider().opacity(0.5)
            MetricRow(title: "整机功耗",
                      value: SensorFormat.watts(snapshot.systemTotalPowerW))
            Divider().opacity(0.5)
            batteryLegend(snapshot)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .background(cardShape.fill(cardFill))
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    private func batteryLegend(_ snapshot: SensorSnapshot) -> some View {
        let state = snapshot.batteryFlowState
        let text: String
        let symbol: String
        let tint: Color

        switch state {
        case .idle:
            (text, symbol, tint) = ("电池当前未输出功率", "minus.circle", Color.secondary)
        case .discharging:
            (text, symbol, tint) = ("电池正在供电", "arrow.up.right.circle.fill", Color.orange)
        case .charging:
            (text, symbol, tint) = ("电池正在充电（功率流入）", "bolt.circle.fill", Color.green)
        case .unavailable:
            (text, symbol, tint) = ("未读取到电池功率", "questionmark.circle", Color.secondary)
        }

        return HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Spacer(minLength: 6)
            Text("正值供电 · 负值充电")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Memory and swap

    private var memoryCard: some View {
        let snapshot = model.snapshot
        return VStack(spacing: 0) {
            MetricRow(title: "内存压力",
                      value: SensorFormat.percentage(snapshot.memoryPressurePercent))
            Divider().opacity(0.5)
            MetricRow(title: "Swap 使用量",
                      value: SensorFormat.swapUsage(usedBytes: snapshot.swapUsedBytes,
                                                     totalBytes: snapshot.swapTotalBytes))
            Divider().opacity(0.5)
            HStack(spacing: 5) {
                Image(systemName: "memorychip")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text("内存压力 = 物理内存中不可立即回收的占比")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 4)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .background(cardShape.fill(cardFill))
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    // MARK: - Fans

    private var fanCard: some View {
        let fans = model.snapshot.fans
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("风扇转速", systemImage: "fanblades")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !fans.isEmpty {
                    Text("\(fans.count) 个风扇 · 实际 / 最高转速")
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.bottom, 8)

            if fans.isEmpty {
                Text("未检测到风扇")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(fans.enumerated()), id: \.element.index) { position, fan in
                    if position > 0 {
                        Divider().opacity(0.5).padding(.vertical, 9)
                    }
                    FanRow(fan: fan)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardShape.fill(cardFill))
        .overlay(cardShape.strokeBorder(Color.primary.opacity(0.06), lineWidth: 0.5))
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text("读数仅保存在内存中；仅菜单栏显示选择会被保存")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("退出", action: onQuit)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("退出 MacSysinfo")
        }
        .padding(.top, 2)
    }
}

// MARK: - Rows

private struct MetricRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            Spacer(minLength: 10)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(value == SensorFormat.unavailable ? Color.secondary : Color.primary)
                .lineLimit(1)
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }
}

private struct FanRow: View {
    let fan: FanReading

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("风扇 \(fan.index + 1)")
                        .font(.system(size: 13, weight: .medium))
                    Text(SensorFormat.fanSpeedDetail(actualRPM: fan.actualRPM, maxRPM: fan.maxRPM))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(SensorFormat.percentage(fan.percentage))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(fan.percentage == nil ? Color.secondary : Color.primary)
            }

            if let percentage = fan.percentage {
                ProgressView(value: Double(percentage), total: 100)
                    .progressViewStyle(.linear)
                    .tint(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("风扇 \(fan.index + 1)，\(SensorFormat.percentage(fan.percentage))，实际转速 \(SensorFormat.rpm(fan.actualRPM))，最高转速 \(SensorFormat.rpm(fan.maxRPM))")
    }
}
