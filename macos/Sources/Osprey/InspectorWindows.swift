import AppKit
import OspreyCore
import SwiftUI

/// Inspectors are constructed only after a menu, widget or notification requests one.
@MainActor
final class InspectorWindows: NSObject, NSWindowDelegate {
    private let store: MetricsStore
    private let history: UsageHistoryStore
    private var windows: [String: NSWindow] = [:]

    private let windowsChanged: () -> Void
    var hasOpenWindows: Bool { !windows.isEmpty }

    func contains(_ window: NSWindow) -> Bool {
        guard let id = window.identifier?.rawValue else { return false }
        return windows[id] === window
    }

    init(store: MetricsStore, history: UsageHistoryStore, windowsChanged: @escaping () -> Void) {
        self.windowsChanged = windowsChanged
        self.store = store
        self.history = history
    }

    func open(_ id: String) {
        if let window = windows[id] {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window: NSWindow
        switch id {
        case "resource-overview": window = make("Resource Overview", 460, 620, ResourceOverview(store: store))
        case "stress-tests": window = make("Stress Tests", 505, 515, ScrollView { StressTestsView(store: store) })
        case "smart-inspector": window = make("Storage Health & S.M.A.R.T. Inspector", 780, 600, SMARTInspectorView(store: store))
        case "network-inspector": window = make("Network & Wi-Fi Inspector", 580, 480, NetworkInspectorView())
        case "thermal-inspector": window = make("Thermal Sensors & Cooling", 640, 490, ThermalInspectorView(store: store))
        case "disk-cleaner": window = make("Disk Space & Cache Cleaner", 640, 600, DiskSpaceAnalyzerView(store: store))
        case "battery-inspector": window = make("Battery Health & Power Telemetry", 720, 640, BatteryInspectorView(store: store))
        case "alert-settings": window = make("Alert Channels & Thresholds", 620, 640, AlertSettingsView())
        case "usage-history": window = make("Usage History", 640, 420, UsageHistoryView(history: history))
        case "software-update": window = make("Software Update", 600, 540, UpdateView())
        case "process-inspector": window = make("Process Activity & Task Manager", 740, 540, ProcessInspectorView(store: store))
        default: return
        }
        windows[id] = window
        window.identifier = .init(id)
        window.delegate = self
        windowsChanged()
        window.center()
        window.setFrameAutosaveName("Osprey.Inspector." + id)
        window.makeKeyAndOrderFront(nil)
    }

    private func make<V: View>(_ title: String, _ width: CGFloat, _ height: CGFloat, _ view: V) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.title = title
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.setContentSize(NSSize(width: width, height: height))
        return window
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, let id = window.identifier?.rawValue else { return }
        windows.removeValue(forKey: id)
        window.contentViewController = nil
        windowsChanged()
    }

    static func installMainMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title)
            main.addItem(parent)
            parent.submenu = menu
            return menu
        }
        let app = submenu("Osprey")
        app.addItem(withTitle: "Hide Osprey", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit Osprey", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let file = submenu("File")
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        let edit = submenu("Edit")
        for (name, key, action) in [("Undo", "z", "undo:"), ("Cut", "x", "cut:"), ("Copy", "c", "copy:"),
                                    ("Paste", "v", "paste:"), ("Select All", "a", "selectAll:")] {
            edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: key)
        }
        let window = submenu("Window")
        window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        NSApp.windowsMenu = window
        NSApp.mainMenu = main
    }
}
