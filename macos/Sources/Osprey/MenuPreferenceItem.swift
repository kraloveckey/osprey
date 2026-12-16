import AppKit

/// A control embedded in a menu receives clicks without ending AppKit's menu tracking.
@MainActor
final class MenuPreferenceItem: NSMenuItem {
    private static let markSize = NSSize(width: 14, height: 14)
    private static let blank = NSImage(size: markSize)
    private static let check: NSImage = {
        let mark = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .medium))
        let image = NSImage(size: markSize, flipped: false) { bounds in
            if let mark {
                mark.draw(at: NSPoint(x: (bounds.width - mark.size.width) / 2,
                                      y: (bounds.height - mark.size.height) / 2),
                          from: .zero, operation: .sourceOver, fraction: 1)
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
    private let button: NSButton
    private let selected: () -> Bool
    private let update: () -> Void

    init(_ title: String, exclusive: Bool = false, selected: @escaping () -> Bool, update: @escaping () -> Void) {
        self.selected = selected
        self.update = update
        button = NSButton(title: title, target: nil, action: nil)
        super.init(title: title, action: nil, keyEquivalent: "")
        button.isBordered = false
        button.setButtonType(.momentaryPushIn)
        button.imagePosition = .imageLeft
        button.image = Self.blank
        button.setAccessibilityRole(exclusive ? .radioButton : .checkBox)
        button.setAccessibilityLabel(title)
        button.font = .menuFont(ofSize: 0)
        button.alignment = .left
        button.sizeToFit()
        let inset: CGFloat = 12
        let height = max(26, button.frame.height + 4)
        let row = NSView(frame: NSRect(x: 0, y: 0, width: button.frame.width + 2 * inset, height: height))
        button.frame = row.bounds.insetBy(dx: inset, dy: 1)
        button.autoresizingMask = [.width]
        button.target = self
        button.action = #selector(choose)
        row.addSubview(button)
        view = row
        target = self
        action = #selector(choose)
        refresh()
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func refresh() {
        state = selected() ? .on : .off
        button.image = state == .on ? Self.check : Self.blank
        button.setAccessibilityValue(state == .on ? 1 : 0)
    }

    @objc private func choose() {
        update()
        for case let item as MenuPreferenceItem in menu?.items ?? [] { item.refresh() }
    }
}
