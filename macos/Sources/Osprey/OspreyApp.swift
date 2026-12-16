import AppKit
import Combine
import OspreyCore
import ServiceManagement
import SwiftUI
import UserNotifications

@main
enum OspreyApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

func promptRebootAlert(advisory: AdvisorySnapshot) {
    let alert = NSAlert()
    alert.messageText = "Reboot Recommended to Protect SSD Lifespan"
    alert.informativeText = "Your Mac has accumulated \(advisory.swapUsedFormatted) of swap memory after \(advisory.uptimeFormatted) of uptime.\n\nHeavy swap paging causes continuous NAND write cycles on your internal SSD and degrades system responsiveness.\n\nWould you like to restart your Mac now, or open Activity Monitor to inspect memory hogs?"
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Restart Mac Now")
    alert.addButton(withTitle: "Open Activity Monitor")
    alert.addButton(withTitle: "Dismiss")

    NSApp.activate(ignoringOtherApps: true)
    let response = alert.runModal()
    if response == .alertFirstButtonReturn {
        let script = "tell application \"System Events\" to restart"
        NSAppleScript(source: script)?.executeAndReturnError(nil)
    } else if response == .alertSecondButtonReturn {
        AppLauncher.openActivityMonitor()
    }
}

private var isDraggingAllowed: Bool {
    !UserDefaults.standard.bool(forKey: WidgetSettings.positionLockedKey)
}

/// Identifies user-facing secondary inspector windows with a title bar (excluding status bar menus, popovers, and desktop HUD).
private func isInspectorWindow(_ win: NSWindow) -> Bool {
    guard !(win is DesktopWindow) else { return false }
    guard win.styleMask.contains(.titled) else { return false }
    guard !win.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    guard win.canBecomeKey else { return false }
    return win.isVisible || win.isMiniaturized
}

final class WidgetHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Borderless desktop-level window: never steals focus,
/// draggable from anywhere (unless position is locked).
final class DesktopWindow: NSWindow {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func mouseDown(with event: NSEvent) {
        if event.type == .leftMouseDown, isDraggingAllowed {
            performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    private lazy var inspectors = InspectorWindows(store: store, history: usageHistory)
    private var window: DesktopWindow?
    let store = MetricsStore()
    let usageHistory = UsageHistoryStore(persistence: .init())
    private var statusBar: StatusBarController?
    private var updateTimer: Timer?
    private var geometryObserver: AnyCancellable?
    private var isLiveResizing = false

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let idx = CommandLine.arguments.firstIndex(of: "--notify") {
            let title = CommandLine.arguments.indices.contains(idx + 1) ? CommandLine.arguments[idx + 1] : "Osprey Advisory"
            let body = CommandLine.arguments.indices.contains(idx + 2) ? CommandLine.arguments[idx + 2] : "System notification"
            AdvisoryCollector.sendNativeNotification(title: title, body: body)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                NSApp.terminate(nil)
            }
            return
        }

        InspectorWindows.installMainMenu()
        NSApp.setActivationPolicy(.accessory) // Menu bar only, no Dock clutter
        NSWindow.allowsAutomaticWindowTabbing = false

        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.register()
        }


        UserDefaults.standard.register(defaults: [WidgetSettings.autoCheckUpdatesKey: WidgetSettings.defaultAutoCheckUpdates])
        store.start()
        usageHistory.start(reading: store)

        UNUserNotificationCenter.current().delegate = self
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        statusBar = StatusBarController(store: store)
        scheduleAutomaticUpdateCheck()

        let window = DesktopWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        // Window layer: desktopIconWindow + 1 (Desktop wallpaper level) by default
        let isAlwaysOnTop = UserDefaults.standard.bool(forKey: WidgetSettings.alwaysOnTopKey)
        window.level = isAlwaysOnTop
            ? .floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)

        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false // Clean crisp rounded card, zero outer fuzzy box/lines

        window.center()
        window.setFrameAutosaveName("OspreyWidgetWindow")

        self.window = window
        reconcileVisibility()

        syncWindowSize()

        // Follow the widget's measured content height: rows appearing or
        // disappearing, zoom, font or preset changes all re-measure it.
        geometryObserver = WidgetGeometry.shared.$naturalHeight
            .removeDuplicates()
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.syncWindowSize() }
            }

        // Bottom/corner resizing uses a composited preview rather than
        // rebuilding the complete SwiftUI hierarchy for every mouse event.
        // Resize the native window synchronously to keep that preview under
        // the pointer, then do one real layout when the drag ends.
        NotificationCenter.default.addObserver(
            forName: .ospreyWidgetLiveResize,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let value = notification.object as? NSValue else { return }
            MainActor.assumeIsolated {
                self?.isLiveResizing = true
                self?.applyLiveWindowSize(value.sizeValue)
            }
        }

        NotificationCenter.default.addObserver(
            forName: .ospreyWidgetLiveResizeEnded,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isLiveResizing = false
                self?.syncWindowSize()
            }
        }

        // Keep inspector windows manageable: elevate while Osprey is active, revert to normal when switching to other apps
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let win = notification.object as? NSWindow else { return }
            if isInspectorWindow(win) {
                let isFloating = UserDefaults.standard.bool(forKey: WidgetSettings.alwaysOnTopKey)
                win.level = isFloating ? .floating : .normal
                MainActor.assumeIsolated {
                    self?.updateDockVisibility()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeMainNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateDockVisibility()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.updateDockVisibility()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didMiniaturizeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateDockVisibility()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didDeminiaturizeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateDockVisibility()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSNotification.Name("OpenInspectorWindow"),
            object: nil,
            queue: .main
        ) { [weak self] notification in
            if let id = notification.object as? String {
                MainActor.assumeIsolated {
                    self?.inspectors.open(id)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                MainActor.assumeIsolated {
                    self?.updateDockVisibility()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            for win in NSApp.windows where isInspectorWindow(win) {
                win.level = .normal
            }
        }

        // Support inter-process opening of inspector windows
        for name in ["com.kraloveckey.osprey.open", "com.kraloveckey.osprey.openWindow"] {
            DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(name),
                object: nil,
                queue: .main
            ) { notification in
                if let id = notification.object as? String {
                    NotificationCenter.default.post(name: .init("OpenInspectorWindow"), object: id)
                }
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.kraloveckey.osprey.smartTab"),
            object: nil,
            queue: .main
        ) { notification in
            if let tab = notification.object as? String {
                NotificationCenter.default.post(name: NSNotification.Name("SwitchSMARTTab"), object: tab)
            }
        }

        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("com.kraloveckey.osprey.selectDrive"),
            object: nil,
            queue: .main
        ) { notification in
            if let diskId = notification.object as? String {
                NotificationCenter.default.post(name: NSNotification.Name("SelectSMARTDrive"), object: diskId)
            }
        }

        // Automatic detection when external SSD is plugged in or unplugged
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.store.scheduleStorageRefresh()
            }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didUnmountNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.store.scheduleStorageRefresh()
            }
        }

        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.syncWindowSize()
                self?.statusBar?.settingsChanged()
                self?.store.adaptTimerIntervals()
                self?.reconcileVisibility()
                self?.reconcileWindowLevel()
            }
        }
    }

    func updateDockVisibility() {
        let hasOpenInspectors = NSApp.windows.contains { isInspectorWindow($0) }
        let targetPolicy: NSApplication.ActivationPolicy = hasOpenInspectors ? .regular : .accessory
        if NSApp.activationPolicy() != targetPolicy {
            let wasActive = NSApp.isActive
            NSApp.setActivationPolicy(targetPolicy)
            if targetPolicy == .regular {
                NSApp.activate(ignoringOtherApps: true)
            } else if wasActive {
                // Changing an active app from `.regular` to `.accessory`
                // makes AppKit activate the previous regular app. If that app
                // is Finder, its last window suddenly covers the desktop
                // widget after an inspector closes. Re-activate Osprey while
                // keeping it accessory-only: the Dock icon disappears without
                // pulling another application's windows to the foreground.
                NSApp.activate(ignoringOtherApps: true)
                DispatchQueue.main.async {
                    guard !NSApp.windows.contains(where: isInspectorWindow) else { return }
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        var restoredAny = false
        for win in NSApp.windows where isInspectorWindow(win) && win.isMiniaturized {
            win.deminiaturize(nil)
            restoredAny = true
        }
        if !restoredAny {
            if let inspector = NSApp.windows.first(where: { isInspectorWindow($0) && $0.isVisible }) {
                inspector.makeKeyAndOrderFront(nil)
            }
        }
        return true
    }

    /// Sizes the desktop window from the stored width/height settings and the
    /// widget's measured content height (`WidgetGeometry.naturalHeight`).
    /// The top-left corner stays put; the window grows/shrinks downward.
    private func syncWindowSize() {
        guard window != nil, !isLiveResizing else { return }

        let defaults = UserDefaults.standard
        let scale = defaults.object(forKey: WidgetSettings.widgetScaleKey) as? Double
            ?? WidgetSettings.defaultScale
        let cols = defaults.integer(forKey: WidgetSettings.widgetColumnsKey)
        let effectiveCols = cols > 0 ? cols : WidgetSettings.defaultColumns

        let storedWidth = defaults.object(forKey: WidgetSettings.widgetWidthKey) as? Double
            ?? (effectiveCols == 3 ? WidgetSettings.defaultWideWidth * scale : WidgetSettings.defaultWidth * scale)
        let targetWidth = WidgetSettings.clampWidth(storedWidth, columns: effectiveCols, scale: scale)

        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }

            // Read inside the async hop: @Published emits on willSet, so the
            // new natural height is only visible once the setter has finished.
            // naturalHeight is per unit of zoom.
            // The widget is always exactly as tall as its content; size
            // changes go through the zoom. Until the first layout pass has
            // measured the content, keep the current height.
            let natural = ceil(Double(WidgetGeometry.shared.naturalHeight) * scale)
            let targetHeight = natural > 0
                ? max(natural, WidgetSettings.minHeight)
                : Double(window.frame.height)

            let widthChanged = abs(window.frame.width - targetWidth) > 0.5
            let heightChanged = abs(window.frame.height - targetHeight) > 0.5
            guard widthChanged || heightChanged else { return }

            let current = window.frame
            var newFrame = NSRect(
                x: current.minX,
                y: current.maxY - targetHeight,
                width: targetWidth,
                height: targetHeight
            )
            // Growing downward must not push the bottom (and the resize
            // handle) off the screen: slide the window up instead.
            if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
                if newFrame.minY < visible.minY {
                    newFrame.origin.y = visible.minY
                }
                if newFrame.maxY > visible.maxY {
                    newFrame.origin.y = max(visible.minY, visible.maxY - newFrame.height)
                }
            }
            window.setFrame(newFrame, display: true, animate: false)
        }
    }

    /// Applies the inexpensive preview size while preserving the widget's
    /// top-left anchor. The final persisted dimensions still go through
    /// `syncWindowSize()` after the gesture ends.
    private func applyLiveWindowSize(_ size: NSSize) {
        guard let window, size.width.isFinite, size.height.isFinite else { return }

        let current = window.frame
        let targetWidth = max(1, size.width)
        let targetHeight = max(1, size.height)
        var newFrame = NSRect(
            x: current.minX,
            y: current.maxY - targetHeight,
            width: targetWidth,
            height: targetHeight
        )

        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            if newFrame.minY < visible.minY {
                newFrame.origin.y = visible.minY
            }
            if newFrame.maxY > visible.maxY {
                newFrame.origin.y = max(visible.minY, visible.maxY - newFrame.height)
            }
        }

        window.setFrame(newFrame, display: true, animate: false)
    }

    private func attachWidget(to window: DesktopWindow) {
        let hostingView = WidgetHostingView(rootView: WidgetRootView(store: store))
        // The window size is owned by syncWindowSize() (stored width/height +
        // measured content height). No hosting-view window constraints, so
        // AppKit and SwiftUI never fight over the frame.
        hostingView.sizingOptions = []
        window.contentView = hostingView
    }

    private func reconcileVisibility() {
        guard let window else { return }
        let shouldBeVisible = WidgetSettings.isVisible(in: .standard)
        if shouldBeVisible, !window.isVisible {
            attachWidget(to: window)
            window.orderFrontRegardless()
        } else if !shouldBeVisible, window.isVisible {
            OverviewPopover.shared.close(ifAnchoredIn: window)
            window.orderOut(nil)
            window.contentView = nil
            if UserDefaults.standard.bool(forKey: WidgetSettings.alwaysOnTopKey) {
                UserDefaults.standard.set(false, forKey: WidgetSettings.alwaysOnTopKey)
            }
        }
    }

    private func reconcileWindowLevel() {
        guard let window else { return }
        let isAlwaysOnTop = UserDefaults.standard.bool(forKey: WidgetSettings.alwaysOnTopKey)
        let targetLevel = isAlwaysOnTop
            ? NSWindow.Level.floating
            : NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        if window.level != targetLevel {
            window.level = targetLevel
        }
    }

    // MARK: - Software Updates Background Check

    private func scheduleAutomaticUpdateCheck() {
        guard UserDefaults.standard.bool(forKey: WidgetSettings.autoCheckUpdatesKey) else { return }
        // Initial check 15 seconds after launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.checkUpdateInBackground()
        }
        // Daily periodic check every 24 hours
        updateTimer = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkUpdateInBackground()
            }
        }
    }

    private func checkUpdateInBackground() {
        guard UserDefaults.standard.bool(forKey: WidgetSettings.autoCheckUpdatesKey) else { return }
        Task {
            let res = await UpdateChecker.checkLatestRelease()
            if let update = res.update, update.isNewer {
                await MainActor.run {
                    self.statusBar?.availableUpdate = update.version
                    sendUpdateNotification(version: update.version)
                }
            }
        }
    }

    private func sendUpdateNotification(version: String) {
        let content = UNMutableNotificationContent()
        content.title = "Osprey Update Available"
        content.body = "A new version (v\(version)) is available. Click to review release notes and install."
        content.sound = .default
        let request = UNNotificationRequest(identifier: "osprey-update-\(version)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: NSNotification.Name("OpenInspectorWindow"), object: "software-update")
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusBar = nil
        updateTimer?.invalidate()
        updateTimer = nil
        store.stop()
        usageHistory.stop()
    }
}
