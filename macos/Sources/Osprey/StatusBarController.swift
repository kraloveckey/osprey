import AppKit
import Observation
import OspreyCore
import ServiceManagement

private final class ActionItem: NSMenuItem {
    let run: () -> Void
    init(_ title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: nil, keyEquivalent: "")
        target = self
        self.action = #selector(invoke)
    }
    required init(coder: NSCoder) { fatalError("ActionItem requires an action") }
    @objc private func invoke() { run() }
}

@MainActor @Observable
final class StatusBarController: NSObject {
    private let store: MetricsStore
    private let defaults = UserDefaults.standard
    @ObservationIgnored private let options = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    @ObservationIgnored private var dashboard: NSStatusItem?
    private var wantsStatus = true
    private var wantsDashboard = false
    @ObservationIgnored private var items: [MenuBarMetricKind: NSStatusItem] = [:]
    @ObservationIgnored private var displayed: [MenuBarMetricKind: MenuBarMetric] = [:]
    @ObservationIgnored private var lastLevel: String?
    private var metricSpacing = MenuSpacingItem.defaultSpacing
    private var enabled: [MenuBarMetricKind] = []
    var availableUpdate: String?
    private var purging = false

    init(store: MetricsStore) {
        self.store = store
        super.init()
        configure(options, name: "Osprey options")
        settingsChanged()
        observe()
    }

    private func configure(_ item: NSStatusItem, name: String) {
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(click(_:))
        button.sendAction(on: item === options ? [.leftMouseUp, .rightMouseUp] : [.leftMouseDown, .rightMouseUp])
        button.toolTip = nil
        button.setAccessibilityLabel(name)
    }

    private func flag(_ key: String, _ fallback: Bool) -> Bool {
        defaults.object(forKey: key) as? Bool ?? fallback
    }

    func settingsChanged() {
        let savedSpacing = defaults.object(forKey: WidgetSettings.menuBarSpacingKey) as? Int
        metricSpacing = MenuSpacingItem.clamp(savedSpacing ?? MenuSpacingItem.defaultSpacing)
        let choices: [(MenuBarMetricKind, String, Bool)] = [
            (.cpu, WidgetSettings.menuBarShowCPUKey, WidgetSettings.defaultMenuBarShowCPU),
            (.memory, WidgetSettings.menuBarShowMemoryKey, WidgetSettings.defaultMenuBarShowMemory),
            (.temp, WidgetSettings.menuBarShowTempKey, WidgetSettings.defaultMenuBarShowTemp),
            (.network, WidgetSettings.menuBarShowNetworkKey, WidgetSettings.defaultMenuBarShowNetwork),
            (.disk, WidgetSettings.menuBarShowDiskKey, WidgetSettings.defaultMenuBarShowDisk)
        ]
        let next = choices.compactMap { flag($0.1, $0.2) ? $0.0 : nil }
        if next != enabled { enabled = next }
        wantsStatus = flag(WidgetSettings.menuBarShowStatusKey, true)
        wantsDashboard = flag(WidgetSettings.menuBarShowOverviewKey, false)
        if wantsDashboard, dashboard == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            configure(item, name: "System overview")
            item.button?.image = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: "System overview")
            dashboard = item
        } else if !wantsDashboard, let item = dashboard {
            removeItem(item)
            dashboard = nil
        }
    }

    private func removeItem(_ item: NSStatusItem) {
        if let window = item.button?.window { OverviewPopover.shared.close(ifAnchoredIn: window) }
        NSStatusBar.system.removeStatusItem(item)
    }

    private func observe() {
        withObservationTracking {
            let values = MenuBarValues(cpuFraction: enabled.contains(.cpu) ? store.cpu?.totalUsage : nil,
                                       memFraction: enabled.contains(.memory) ? store.memory?.usedFraction : nil,
                                       temperatureC: enabled.contains(.temp) ? store.cpuTemperature : nil,
                                       netDownBytesPerSec: enabled.contains(.network) ? store.netRates?.download : nil,
                                       netUpBytesPerSec: enabled.contains(.network) ? store.netRates?.upload : nil,
                                       diskReadBytesPerSec: enabled.contains(.disk) ? store.diskIO?.read : nil,
                                       diskWriteBytesPerSec: enabled.contains(.disk) ? store.diskIO?.write : nil)
            for kind in MenuBarMetricKind.allCases {
                guard enabled.contains(kind), let metric = MenuBarText.metric(kind, values) else {
                    if let item = items.removeValue(forKey: kind) { removeItem(item) }
                    displayed[kind] = nil
                    continue
                }

                let item: NSStatusItem
                if let existing = items[kind] {
                    item = existing
                } else {
                    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                    configure(item, name: kind.overview.rawValue + " overview")
                    items[kind] = item
                }
                let columnWidth: CGFloat = metric.stacked ? 46 : 30
                let length = columnWidth + CGFloat(metricSpacing)
                if item.length != length { item.length = length }
                guard displayed[kind] != metric else { continue }
                displayed[kind] = metric
                item.button?.setAccessibilityValue(metric.stacked ? metric.label + ", " + metric.value : metric.value)
                item.button?.image = Self.metricImage(metric, width: columnWidth)
            }
            // Always leave a route to the settings when the last live metric disappears.
            let visible = wantsStatus || (!wantsDashboard && items.isEmpty)
            if options.isVisible != visible { options.isVisible = visible }
            let level = visible ? store.advisory?.level ?? "pending" : "pending"
            if lastLevel != level {
                lastLevel = level
                options.button?.image = Self.stateIcon(level)
                options.button?.setAccessibilityValue(level.capitalized)
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private static func stateIcon(_ level: String) -> NSImage? {
        let optimal = level == "optimal"
        let pending = level == "pending"
        let symbol = pending ? "circle.dotted" : optimal ? "checkmark.circle" : "exclamationmark.triangle"
        let color: NSColor = pending ? .secondaryLabelColor : optimal ? .systemGreen : .systemRed
        guard let mask = NSImage(systemSymbolName: symbol, accessibilityDescription: level.capitalized)?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold)) else { return nil }
        // Render the monochrome outline in color. This preserves the punctuation inside the shape.
        let icon = NSImage(size: mask.size, flipped: false) { rect in
            mask.draw(in: rect)
            color.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
        icon.isTemplate = false
        return icon
    }

    private static func metricImage(_ metric: MenuBarMetric, width: CGFloat) -> NSImage {
        func line(_ text: String, size: CGFloat) -> NSAttributedString {
            NSAttributedString(string: text, attributes: [.font: NSFont.monospacedSystemFont(ofSize: size, weight: .semibold),
                                                          .foregroundColor: NSColor.black])
        }
        let top = line(metric.label, size: metric.stacked ? 9 : 8)
        let bottom = line(metric.value, size: metric.stacked ? 9 : 11)

        let height = min(22, NSStatusBar.system.thickness)
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            for (line, y) in [(top, height - top.size().height + 1), (bottom, -1)] {
                NSGraphicsContext.saveGraphicsState()
                let scale = min(1, width / max(line.size().width, 1))
                let transform = NSAffineTransform()
                transform.scaleX(by: scale, yBy: 1)
                transform.concat()
                line.draw(at: NSPoint(x: (width / scale - line.size().width) / 2, y: y))
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let context = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if !context, dashboard?.button === sender {
            OverviewPopover.shared.toggle(.overview, store: store, from: sender, rect: sender.bounds, edge: .minY)
        } else if !context, let kind = items.first(where: { $0.value.button === sender })?.key {
            OverviewPopover.shared.toggle(kind.overview, store: store, from: sender, rect: sender.bounds, edge: .minY)
        } else {
            OverviewPopover.shared.close()
            let menu = optionsMenu()
            guard let window = sender.window else { return }
            let rect = window.convertToScreen(sender.convert(sender.bounds, to: nil))
            menu.popUp(positioning: nil, at: NSPoint(x: rect.minX, y: rect.minY - 3), in: nil)
        }
    }

    private func open(_ id: String) {
        NotificationCenter.default.post(name: .init("OpenInspectorWindow"), object: id)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func optionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func action(_ title: String, symbol: String? = nil, _ run: @escaping () -> Void) {
            let item = ActionItem(title, action: run)
            if let symbol {
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)?
                    .withSymbolConfiguration(.init(pointSize: 14, weight: .semibold))
                // Newer AppKit versions may suppress menu images by default, including for apps built with older SDKs.
                if item.responds(to: NSSelectorFromString("setPreferredImageVisibility:")) {
                    item.setValue(1, forKey: "preferredImageVisibility")
                }
            }
            menu.addItem(item)
        }
        if let availableUpdate {
            action("New update available · v" + availableUpdate) { self.showUpdate() }
            menu.addItem(.separator())
        }
        if let advisory = store.advisory {
            let status = advisory.level.capitalized
            let title = advisory.shouldReboot ? "Reboot Recommended (\(advisory.swapUsedFormatted) Swap)" : "System State: \(status) (\(advisory.uptimeFormatted))"
            let item = ActionItem(title) {
                if advisory.shouldReboot { promptRebootAlert(advisory: advisory) }
                else { AdvisoryCollector.sendNativeNotification(title: "Osprey Telemetry", body: advisory.summary) }
            }
            item.image = Self.stateIcon(advisory.level)
            menu.addItem(item)
        }
        if let power = store.power {
            var parts = [Fmt.percent(power.levelFraction)]
            if power.isACConnected { parts.append(power.isCharging ? "Charging" : "AC connected") }
            else if let minutes = power.timeRemainingMinutes, minutes > 0 {
                parts.append((power.isTimeEstimated ? "~" : "") + BatteryMath.formatMinutes(minutes) + " left")
            } else { parts.append("Discharging") }
            if let health = power.healthFraction { parts.append(Fmt.percent(health) + " health") }
            if let temp = power.temperatureCelsius { parts.append(String(format: "%.0f °C", temp)) }
            action("Battery: " + parts.joined(separator: " · "), symbol: "battery.100percent") { self.open("battery-inspector") }
        }
        let drives = store.smart.map { $0.drives.isEmpty ? [$0.primaryDrive].compactMap { $0 } : $0.drives } ?? []
        for drive in drives.sorted(by: { $0.model < $1.model }) {
            action("\(drive.model): \(drive.healthStatus) \(drive.healthText) · \(drive.temperatureText)", symbol: "internaldrive") {
                self.open("smart-inspector")
                DispatchQueue.main.async { NotificationCenter.default.post(name: .init("SelectSMARTDrive"), object: drive.diskId) }
            }
        }
        menu.addItem(.separator())
        toggle(menu, "Lock position", WidgetSettings.positionLockedKey, false)
        let isVisible = { WidgetSettings.isVisible(in: self.defaults) }
        let isPinned = { isVisible() && self.flag(WidgetSettings.alwaysOnTopKey, false) }
        menu.addItem(MenuPreferenceItem("Pin on top of other windows", selected: isPinned) {
            let newValue = !isPinned()
            self.defaults.set(newValue, forKey: WidgetSettings.alwaysOnTopKey)
            if newValue { self.defaults.set(true, forKey: WidgetSettings.widgetVisibleKey) }
        })
        menu.addItem(MenuPreferenceItem("Show on desktop", selected: isVisible) {
            let newValue = !isVisible()
            self.defaults.set(newValue, forKey: WidgetSettings.widgetVisibleKey)
            if !newValue { self.defaults.set(false, forKey: WidgetSettings.alwaysOnTopKey) }
        })
        menu.addItem(.separator())
        for (title, id) in [("Battery & Power Inspector", "battery-inspector"), ("Network & Wi-Fi Inspector", "network-inspector"),
                            ("Process Activity & Task Manager", "process-inspector"), ("Resource Overview", "resource-overview"),
                            ("Storage SMART Inspector", "smart-inspector"), ("Stress Tests", "stress-tests"),
                            ("Thermal Sensors & Cooling", "thermal-inspector"), ("Usage History", "usage-history")] {
            action(title + "…") { self.open(id) }
        }
        menu.addItem(.separator())
        action("Activity Monitor") { AppLauncher.openActivityMonitor() }
        action("Disk Space & Cache Cleaner…") { self.open("disk-cleaner") }
        let purge = ActionItem(purging ? "Purging Inactive Memory…" : "Purge Inactive RAM…") {
            self.purging = true
            Task { @MainActor in
                let result = await MemoryCleaner.reclaimRAM()
                self.purging = false
                AdvisoryCollector.sendNativeNotification(title: "RAM Reclaimed Successfully",
                    body: String(format: "Freed %.0f MB in %.1fs", Double(result.reclaimedBytes) / 1048576, result.durationSeconds))
            }
        }
        purge.isEnabled = !purging
        menu.addItem(purge)
        menu.addItem(.separator())
        preferences(submenu(menu, "Settings"))
        menu.addItem(.separator())
        action("Check for Updates…") { self.showUpdate() }
        action("Osprey \(CoreInfo.version) – GitHub") { NSWorkspace.shared.open(UpdateChecker.repoPageURL) }
        action("Report an Issue…") { NSWorkspace.shared.open(UpdateChecker.issuesPageURL) }
        menu.addItem(.separator())
        action("Quit Osprey") { NSApp.terminate(nil) }
        menu.items.last?.keyEquivalent = "q"
        return menu
    }

    private func showUpdate() {
        open("software-update")
        DispatchQueue.main.async { NotificationCenter.default.post(name: .init("TriggerCheckForUpdates"), object: nil) }
    }

    private func submenu(_ parent: NSMenu, _ title: String) -> NSMenu {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        item.submenu = menu
        parent.addItem(item)
        return menu
    }

    private func toggle(_ menu: NSMenu, _ title: String, _ key: String, _ fallback: Bool) {
        menu.addItem(MenuPreferenceItem(title, selected: { self.flag(key, fallback) }) {
            self.defaults.set(!self.flag(key, fallback), forKey: key)
        })
    }

    private func choices<T: Equatable>(_ menu: NSMenu, _ title: String, _ key: String, _ fallback: T,
                                       _ choices: [(String, T)], changed: ((T, T) -> Void)? = nil) {
        let sub = submenu(menu, title)
        let current = { self.defaults.object(forKey: key) as? T ?? fallback }
        for (label, value) in choices {
            sub.addItem(MenuPreferenceItem(label, exclusive: true, selected: { current() == value }) {
                let old = current()
                guard old != value else { return }
                self.defaults.set(value, forKey: key)
                changed?(old, value)
            })
        }
    }

    private func preferences(_ menu: NSMenu) {
        typealias W = WidgetSettings
        menu.addItem(ActionItem("Alert Settings…") { self.open("alert-settings") })
        toggle(menu, "Battery saver mode", W.batterySaverModeKey, W.defaultBatterySaverMode)
        toggle(menu, "Check for updates automatically", W.autoCheckUpdatesKey, W.defaultAutoCheckUpdates)
        choices(menu, "Font size", W.fontSizeKey, W.defaultFontSize, [("Small", 11), ("Medium", 12), ("Large", 14), ("Extra Large", 16)])
        choices(menu, "Font style", W.fontStyleKey, W.defaultFontStyle.rawValue, [("Monospaced", "monospaced"), ("System", "system")])
        let loginEnabled = { SMAppService.mainApp.status == .enabled }
        menu.addItem(MenuPreferenceItem("Launch at login", selected: loginEnabled) {
            do {
                if loginEnabled() { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
            } catch { NSAlert(error: error).runModal() }
        })
        toggle(menu, "Hide widget network identifiers", W.privacyMaskKey, false)
        let metrics = submenu(menu, "Menu bar metrics")
        toggle(metrics, "CPU", W.menuBarShowCPUKey, W.defaultMenuBarShowCPU)
        toggle(metrics, "CPU temperature", W.menuBarShowTempKey, W.defaultMenuBarShowTemp)
        toggle(metrics, "Disk", W.menuBarShowDiskKey, W.defaultMenuBarShowDisk)
        toggle(metrics, "Memory", W.menuBarShowMemoryKey, W.defaultMenuBarShowMemory)
        toggle(metrics, "Network", W.menuBarShowNetworkKey, W.defaultMenuBarShowNetwork)
        toggle(metrics, "Status icon", W.menuBarShowStatusKey, true)
        toggle(metrics, "System overview", W.menuBarShowOverviewKey, false)
        submenu(metrics, "Spacing").addItem(MenuSpacingItem(value: metricSpacing) { [weak self] points in
            self?.defaults.set(points, forKey: W.menuBarSpacingKey)
        })
        choices(menu, "Opacity", W.backgroundOpacityKey, W.defaultOpacity, [("100%", 1), ("92%", 0.92), ("85%", 0.85), ("70%", 0.7)])
        choices(menu, "Refresh rate", W.refreshIntervalKey, W.defaultRefreshInterval, [("1 s", 1), ("2 s", 2), ("5 s", 5)])
        func width(_ fallback: Double) -> Double { defaults.object(forKey: W.widgetWidthKey) as? Double ?? fallback }
        choices(menu, "Widget layout", W.widgetColumnsKey, W.defaultColumns, [("2 Columns", 2), ("3 Columns", 3)]) { _, columns in
            let current = width(W.defaultWidth)
            if columns == 3 && current < 920 { self.defaults.set(W.defaultWideWidth, forKey: W.widgetWidthKey) }
            if columns == 2 && current > 820 { self.defaults.set(W.defaultWidth, forKey: W.widgetWidthKey) }
        }
        let sections = submenu(menu, "Widget sections")
        for (title, key) in [("CPU", W.showCPUKey), ("Disk", W.showDiskKey), ("Header", W.showHeaderKey),
                             ("Memory", W.showMemoryKey), ("Network", W.showNetworkKey), ("Power", W.showPowerKey),
                             ("Processes", W.showProcessesKey)] { toggle(sections, title, key, true) }
        let zoom = [0.75, 0.85, 0.90, 1, 1.10, 1.20, 1.25].map { ("\(Int(($0 * 100).rounded()))%", $0) }
        choices(menu, "Widget zoom", W.widgetScaleKey, W.defaultScale, zoom) { old, value in
            let columns = self.defaults.object(forKey: W.widgetColumnsKey) as? Int ?? W.defaultColumns
            self.defaults.set(W.clampWidth(width(W.defaultWidth) * value / max(old, 0.1), columns: columns, scale: value), forKey: W.widgetWidthKey)
        }
    }
}
