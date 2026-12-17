import AppKit
import SwiftUI

/// Widget and status-bar anchors share one inspector and one set of event monitors.
@MainActor public final class OverviewPopover: NSObject, NSPopoverDelegate {
    public static let shared = OverviewPopover()
    private var panel: NSPopover?
    private weak var anchor: NSView?
    private var selected: OverviewResource?
    private var monitors: [Any] = []
    private var menuObservers: [NSObjectProtocol] = []
    private var menuDepth = 0

    public func toggle(_ resource: OverviewResource, store: MetricsStore, from view: NSView,
                       rect: NSRect, edge: NSRectEdge) {
        if panel != nil, anchor === view, selected == resource {
            close()
            return
        }
        guard let window = view.window, let screen = window.screen ?? NSScreen.main else { return }
        // Retire the old panel immediately when switching between metrics.
        panel?.animates = false
        close()
        let panel = NSPopover()
        self.panel = panel
        anchor = view
        selected = resource
        panel.behavior = .applicationDefined
        panel.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.delegate = self
        let placement = Self.placement(anchor: window.convertToScreen(view.convert(rect, to: nil)),
                                       screen: screen.visibleFrame, preferred: edge)
        let size = placement.size
        let controller = NSHostingController(rootView:
            ResourceOverview(store: store, initial: resource, onClose: { [weak self, weak panel] in
                if let self, let panel, self.panel === panel { self.close() }
            })
                .frame(width: size.width)
                .onPreferenceChange(ThermalPanelHeight.self) { [weak self, weak panel] height in
                    DispatchQueue.main.async {
                        guard let panel, self?.panel === panel, panel.isShown else { return }
                        let target = height > 0 ? min(size.height, ceil(height) + 2) : size.height
                        if abs(panel.contentSize.height - target) > 0.5 {
                            panel.contentSize = CGSize(width: size.width, height: target)
                        }
                    }
                })
        controller.sizingOptions = []
        panel.contentViewController = controller
        panel.contentSize = size
        panel.show(relativeTo: rect, of: view, preferredEdge: placement.edge)
        panel.contentViewController?.view.window?.level = .popUpMenu
        guard panel.isShown else { close(); return }
        let center = NotificationCenter.default
        for (name, change) in [(NSMenu.didBeginTrackingNotification, 1), (NSMenu.didEndTrackingNotification, -1)] {
            let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if let self { self.menuDepth = max(0, self.menuDepth + change) }
                }
            }
            menuObservers.append(observer)
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            guard let self, self.menuDepth == 0 else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { self.close(); return nil }
            } else {
                let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
                self.dismissIfOutside(event.window, at: point)
            }
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
                                                           handler: { [weak self] _ in
            self?.dismissIfOutside(nil, at: NSEvent.mouseLocation)
        }) {
            monitors.append(global)
        }
    }

    /// Choose a side with space for the full panel before shortening the scroll area.
    static func placement(anchor: CGRect, screen: CGRect, preferred: NSRectEdge) -> (edge: NSRectEdge, size: CGSize) {
        let safe = screen.insetBy(dx: 10, dy: 10)
        let target = CGSize(width: min(445, safe.width), height: min(545, safe.height))
        let alternatives: [NSRectEdge] = [.maxX, .minX, .minY, .maxY]
        let edges = [preferred] + alternatives.filter { $0 != preferred }
        var best = (edge: preferred, size: CGSize.zero)
        for edge in edges {
            var size = target
            switch edge {
            case .maxY: size.height = min(size.height, max(0, safe.maxY - anchor.maxY - 16))
            case .minY: size.height = min(size.height, max(0, anchor.minY - safe.minY - 16))
            case .maxX: size.width = min(size.width, max(0, safe.maxX - anchor.maxX - 16))
            case .minX: size.width = min(size.width, max(0, anchor.minX - safe.minX - 16))
            @unknown default: continue
            }
            if size == target { return (edge, size) }
            if size.width >= min(target.width, 320), size.width * size.height > best.size.width * best.size.height {
                best = (edge, size)
            }
        }
        return best.size == .zero ? (preferred, target) : best
    }

    private func dismissIfOutside(_ eventWindow: NSWindow?, at screenPoint: NSPoint) {
        if Self.isOutside(eventWindow, at: screenPoint, content: panel?.contentViewController?.view.window, anchor: anchor) {
            close()
        }
    }

    static func isOutside(_ eventWindow: NSWindow?, at screenPoint: NSPoint, content: NSWindow?, anchor: NSView?) -> Bool {
        if let content, eventWindow === content { return false }
        guard let anchor, let window = anchor.window else { return true }
        // The system menu bar can deliver the press through another window or the global monitor.
        // Leave the current button's press to its own action so it toggles exactly once.
        guard eventWindow === window || anchor is NSStatusBarButton else { return true }
        return !window.convertToScreen(anchor.convert(anchor.bounds, to: nil)).contains(screenPoint)
    }

    public func close(ifAnchoredIn window: NSWindow) {
        if anchor?.window === window { close() }
    }

    public func close() {
        guard let panel else { return }
        clearPresentation()
        // AppKit keeps the closing content visible during the native transition.
        if panel.isShown { panel.close() }
    }

    private func clearPresentation() {
        removeMonitors()
        panel = nil
        anchor = nil
        selected = nil
    }

    private func removeMonitors() {
        menuObservers.forEach(NotificationCenter.default.removeObserver)
        menuObservers.removeAll()
        menuDepth = 0
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }

    public func popoverDidClose(_ notification: Notification) {
        guard let closed = notification.object as? NSPopover, panel === closed else { return }
        clearPresentation()
    }
}

struct OverviewAnchor: NSViewRepresentable {
    let resource: OverviewResource
    let store: MetricsStore

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: resource == .overview ? "square.grid.2x2" : "chart.bar.xaxis", accessibilityDescription: nil)!,
                              target: context.coordinator, action: #selector(Coordinator.open(_:)))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.toolTip = resource == .overview ? "Show system overview" : "Show \(resource.rawValue) overview"
        button.setAccessibilityLabel(button.toolTip)
        return button
    }

    func updateNSView(_ view: NSButton, context: Context) { context.coordinator.owner = self }

    @MainActor final class Coordinator: NSObject {
        var owner: OverviewAnchor
        init(_ owner: OverviewAnchor) { self.owner = owner }
        @objc func open(_ sender: NSButton) {
            OverviewPopover.shared.toggle(owner.resource, store: owner.store, from: sender, rect: sender.bounds, edge: .maxX)
        }
    }
}
