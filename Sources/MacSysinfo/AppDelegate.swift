import AppKit
import SwiftUI
import MonitorCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var timer: Timer?
    private let model = MonitorModel()

    private let defaults: UserDefaults
    private var settings: MenuBarSettings
    private lazy var settingsStore = MenuBarSettingsStore(initial: settings) { [weak self] next in
        self?.applySettings(next)
    }
    private var settingsWindow: NSWindow?

    private static let refreshInterval: TimeInterval = 1.0
    private static let menuBarFont = NSFont.monospacedDigitSystemFont(
        ofSize: NSFont.systemFontSize - 1, weight: .medium)

    override init() {
        defaults = .standard
        // Only the menu bar selection is persisted; readings stay in memory.
        settings = MenuBarSettings.decode(defaults.stringArray(forKey: MenuBarSettings.defaultsKey))
        super.init()
    }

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
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        statusItem = item
        updateMenuBarTitle()
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true

        let rootView = MonitorView(
            model: model,
            onSettings: { [weak self] in self?.openSettings() },
            onQuit: { NSApp.terminate(nil) })
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
    }

    private func updateMenuBarTitle() {
        guard let button = statusItem?.button else { return }
        let snapshot = model.snapshot
        let title = settings.title(for: snapshot)
        button.title = title
        button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
        button.toolTip = settings.tooltip(for: snapshot)
    }

    // MARK: - Settings

    private func applySettings(_ next: MenuBarSettings) {
        settings = next
        defaults.set(next.encoded, forKey: MenuBarSettings.defaultsKey)
        updateMenuBarTitle()
    }

    private func openSettings() {
        popover.performClose(nil)
        let window = settingsWindow ?? makeSettingsWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func makeSettingsWindow() -> NSWindow {
        let root = SettingsView(
            store: settingsStore,
            model: model,
            onClose: { [weak self] in self?.settingsWindow?.performClose(nil) })
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = [.preferredContentSize]

        let window = NSWindow(contentViewController: hosting)
        window.title = "MacSysinfo 设置"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        settingsWindow = window
        return window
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

        let settingsItem = NSMenuItem(title: "设置…",
                                      action: #selector(openSettingsFromMenu),
                                      keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(.separator())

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

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
