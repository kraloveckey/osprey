import SwiftUI

struct ThermalReading {
    let time: Date
    let cpu: Double?
    let gpu: Double?
    let battery: Double?
}

struct ThermalOverview: View {
    let readings: [ThermalReading]
    let state: ProcessInfo.ThermalState
    let hasBattery: Bool

    var body: some View {
        OverviewCard("System thermal state") {
            Label(state.displayName, systemImage: "thermometer.medium")
                .font(.headline).foregroundStyle(stateColor)
            Text(explanation).font(.callout).foregroundStyle(.secondary)
        }
        sensor("CPU", key: \.cpu, color: .blue)
        sensor("GPU", key: \.gpu, color: .purple)
        if hasBattery { sensor("Battery", key: \.battery, color: .green) }
        let missing = [readings.last?.cpu == nil ? "CPU" : nil,
                       readings.last?.gpu == nil ? "GPU" : nil,
                       hasBattery && readings.last?.battery == nil ? "battery" : nil].compactMap { $0 }
        if !missing.isEmpty {
            Text("No current reading from the " + missing.joined(separator: ", ") + (missing.count == 1 ? " sensor." : " sensors."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var stateColor: Color {
        switch state {
        case .nominal: .green
        case .fair: .yellow
        case .serious: .orange
        case .critical: .red
        @unknown default: .secondary
        }
    }

    private var explanation: String {
        switch state {
        case .nominal: "macOS reports normal thermal conditions."
        case .fair: "macOS reports mild thermal pressure."
        case .serious: "macOS may limit performance to reduce heat."
        case .critical: "macOS reports critical thermal pressure."
        @unknown default: "macOS has not reported a recognized thermal state."
        }
    }

    @ViewBuilder private func sensor(_ name: String, key: KeyPath<ThermalReading, Double?>, color: Color) -> some View {
        let values = readings.compactMap { $0[keyPath: key] }
        if let low = values.min(), let high = values.max(), let start = readings.first?.time, let end = readings.last?.time {
            OverviewCard(name + " temperature") {
                HStack(alignment: .firstTextBaseline) {
                    Text(readings.last?[keyPath: key].map { String(format: "%.1f °C", $0) } ?? "–")
                        .font(.title2.bold().monospacedDigit()).foregroundStyle(color)
                    Spacer()
                    Text(String(format: "Min %.1f°   Max %.1f°", low, high))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
                Canvas { context, size in
                    let span = max(high - low + 2, 4)
                    let midpoint = (low + high) / 2
                    let duration = end.timeIntervalSince(start)
                    var path = Path()
                    var previous: Date?
                    for entry in readings {
                        guard let temp = entry[keyPath: key] else { previous = nil; continue }
                        let x = duration > 0 ? entry.time.timeIntervalSince(start) / duration : 0.5
                        let y = 0.5 - (temp - midpoint) / span
                        let point = CGPoint(x: 2 + x * (size.width - 4), y: y * size.height)
                        if let previous, entry.time.timeIntervalSince(previous) < 90 { path.addLine(to: point) }
                        else { path.move(to: point) }
                        context.fill(Path(ellipseIn: CGRect(x: point.x - 1.7, y: point.y - 1.7, width: 3.4, height: 3.4)), with: .color(color))
                        previous = entry.time
                    }
                    context.stroke(path, with: .color(color), lineWidth: 1.7)
                }
                .frame(height: 36)
                .background(.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 4))
                .accessibilityHidden(true)
                HStack {
                    Text(start, style: .time)
                    Spacer()
                    Text("\(values.count) " + (values.count == 1 ? "sample" : "samples"))
                    Spacer()
                    Text(end, style: .time)
                }.font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
    }
}
