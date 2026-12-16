import AppKit

/// A control embedded in a menu receives clicks without ending AppKit's menu tracking.
@MainActor
final class MenuPreferenceItem: NSMenuItem {
    private let button: NSButton
    private let selected: () -> Bool
    private let update: () -> Void

    init(_ title: String, exclusive: Bool = false, selected: @escaping () -> Bool, update: @escaping () -> Void) {
        self.selected = selected
        self.update = update
        button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        super.init(title: title, action: nil, keyEquivalent: "")
        if exclusive { button.setButtonType(.radio) }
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
        button.state = state
    }

    @objc private func choose() {
        update()
        for case let item as MenuPreferenceItem in menu?.items ?? [] { item.refresh() }
    }
}
