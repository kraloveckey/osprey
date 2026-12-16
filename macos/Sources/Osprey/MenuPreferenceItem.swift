import AppKit

/// A button embedded in a menu receives clicks without ending menu tracking.
@MainActor
final class MenuPreferenceItem: NSMenuItem {
    private let button: PreferenceButton
    private let selected: () -> Bool
    private let update: () -> Void

    init(_ title: String, exclusive: Bool = false, selected: @escaping () -> Bool, update: @escaping () -> Void) {
        self.selected = selected
        self.update = update
        button = PreferenceButton(title: title, target: nil, action: nil)
        super.init(title: title, action: nil, keyEquivalent: "")
        button.configure(exclusive: exclusive)
        button.target = self
        button.action = #selector(choose)
        view = button
        target = self
        action = #selector(choose)
        refresh()
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    private func refresh() {
        // Native menu item state would add a second, variable-width leading column.
        button.isChecked = selected()
    }

    @objc private func choose() {
        update()
        for case let item as MenuPreferenceItem in menu?.items ?? [] { item.refresh() }
    }
}

@MainActor
private final class PreferenceButton: NSButton {
    private let leadingInset: CGFloat = 26
    private let trailingInset: CGFloat = 14
    private let markWidth: CGFloat = 16
    private let labelFont = NSFont.menuFont(ofSize: 0)

    var isChecked = false {
        didSet {
            setAccessibilityValue(isChecked ? 1 : 0)
            needsDisplay = true
        }
    }

    func configure(exclusive: Bool) {
        isBordered = false
        setButtonType(.momentaryPushIn)
        setAccessibilityRole(exclusive ? .radioButton : .checkBox)
        setAccessibilityLabel(title)
        let size = (title as NSString).size(withAttributes: [.font: labelFont])
        setFrameSize(NSSize(width: leadingInset + ceil(size.width) + 10 + markWidth + trailingInset,
                            height: max(26, ceil(size.height) + 6)))
        autoresizingMask = [.width]
    }

    override func draw(_ dirtyRect: NSRect) {
        let highlighted = isHighlighted || enclosingMenuItem?.isHighlighted == true
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 5, yRadius: 5).fill()
        }
        let textColor = highlighted ? NSColor.selectedMenuItemTextColor : .labelColor
        let attributes: [NSAttributedString.Key: Any] = [.font: labelFont, .foregroundColor: textColor]
        let label = title as NSString
        let y = floor(bounds.midY - label.size(withAttributes: attributes).height / 2)
        label.draw(at: NSPoint(x: leadingInset, y: y), withAttributes: attributes)
        if isChecked {
            let mark = "✓" as NSString
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: highlighted ? NSColor.selectedMenuItemTextColor : .controlAccentColor
            ]
            let size = mark.size(withAttributes: style)
            mark.draw(at: NSPoint(x: bounds.maxX - trailingInset - (markWidth + size.width) / 2,
                                  y: floor(bounds.midY - size.height / 2)), withAttributes: style)
        }
    }
}
