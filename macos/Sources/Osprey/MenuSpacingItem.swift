import AppKit

@MainActor
final class MenuSpacingItem: NSMenuItem {
    static let defaultSpacing = 10
    private static let maximum = 24
    private let slider: NSSlider
    private let readout = NSTextField(labelWithString: "")
    private let update: (Int) -> Void
    private var points: Int

    static func clamp(_ value: Int) -> Int {
        min(maximum, max(0, value))
    }

    init(value: Int, update: @escaping (Int) -> Void) {
        points = Self.clamp(value)
        self.update = update
        slider = NSSlider(value: Double(points), minValue: 0, maxValue: Double(Self.maximum), target: nil, action: nil)
        super.init(title: "Spacing", action: nil, keyEquivalent: "")
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 204, height: 34))
        slider.frame = NSRect(x: 12, y: 7, width: 134, height: 20)
        slider.isContinuous = true
        slider.target = self
        slider.action = #selector(adjust)
        slider.setAccessibilityLabel("Extra spacing in points")
        readout.frame = NSRect(x: 150, y: 8, width: 42, height: 18)
        readout.alignment = .right
        readout.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        readout.stringValue = "\(points) pt"
        row.addSubview(slider)
        row.addSubview(readout)
        view = row
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    @objc private func adjust() {
        let value = Int(slider.doubleValue.rounded())
        guard value != points else { return }
        points = value
        readout.stringValue = "\(points) pt"
        update(points)
    }
}
