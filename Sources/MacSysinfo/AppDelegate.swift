import AppKit
import SwiftUI
import MonitorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var timer: Timer?
    private let model = MonitorModel()

    private static let refreshInterval: TimeInterval = 1.0
    private static let menuBarFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize - 1, weight: .medium)

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItem()
        configurePopover()
        startTimer()
        updateMenuBarTitle()
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }

    // MARK: - Menu bar item

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = item.button {
            let icon = NSImage(systemSymbolName: "thermometer.medium",
                               accessibilityDescription: "MacSysinfo")
            icon?.isTemplate = true

            button.image = icon
            button.imagePosition = .imageLeading
            button.font = AppDelegate.menuBarFont
            button.title = SensorFormat.menuBarTemperature(model.snapshot.socTemperatureC)
            button.toolTip = "MacSysinfo — 点击查看温度、风扇与电源读数"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        statusItem = item
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true

        let rootView = MonitorView(model: model, onQuit: {
            NSApp.terminate(nil)
        })
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
    }

    private func updateMenuBarTitle() {
        guard let button = statusItem?.button else { return }
        let temperature = model.snapshot.socTemperatureC
        button.title = SensorFormat.menuBarTemperature(temperature)
        button.toolTip = temperature.map {
            "SoC 温度 \(SensorFormat.temperatureCelsius($0)) — 点击查看详情"
        } ?? "MacSysinfo — 点击查看详情"
    }

    // MARK: - Refresh loop (in-memory only)

    private func startTimer() {
        let timer = Timer(timeInterval: AppDelegate.refreshInterval,
                          repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        timer.tolerance = 0.1
        // .common keeps the reading alive while a menu or popover is tracking.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        model.refresh()
        updateMenuBarTitle()
    }

    // MARK: - Actions

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu(from: sender)
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            // Show the freshest reading immediately when the panel opens.
            tick()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    private func showContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let quit = NSMenuItem(title: "退出 MacSysinfo",
                              action: #selector(quit),
                              keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        popover.performClose(nil)
        menu.popUp(positioning: nil,
                   at: NSPoint(x: 0, y: button.bounds.height + 4),
                   in: button)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
