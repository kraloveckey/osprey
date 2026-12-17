import AppKit
import SwiftUI

public struct BatteryInspectorView: View {
    @Bindable var store: MetricsStore
    @State private var copiedReport = false

    public init(store: MetricsStore) {
        self.store = store
    }

    private var power: PowerSnapshot? {
        store.power
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Header bar
            HStack(spacing: 8) {
                Image(systemName: "battery.100.bolt")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)

                Text("Battery Health & Power Telemetry")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.header)

                Spacer()

                Button {
                    store.refreshPower()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                        Text("Refresh")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("r", modifiers: .command)
                .help("Refresh Battery Metrics (⌘R)")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.2))

            Divider()

            ScrollView {
                VStack(spacing: 16) {
                    if power != nil {
                        heroCards
                        measurements
                    } else {
                        Text("Battery telemetry unavailable").foregroundStyle(Theme.dim)
                    }
                }
                .padding(16)
            }

            Divider()

            // Footer
            HStack(spacing: 12) {
                Menu {
                    Button {
                        copyBatteryReport()
                    } label: {
                        Label("Copy Battery Report", systemImage: "doc.on.doc")
                    }
                    Divider()
                    Button {
                        exportBatteryReport(asJSON: false)
                    } label: {
                        Label("Save Text Report (.txt)…", systemImage: "doc.text")
                    }
                    Button {
                        exportBatteryReport(asJSON: true)
                    } label: {
                        Label("Save JSON Data (.json)…", systemImage: "curlybraces")
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: copiedReport ? "checkmark" : "square.and.arrow.up")
                        Text(copiedReport ? "Report Copied!" : "Export Battery Report…")
                    }
                    .font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderedButton)

                Spacer()

                Button("Open macOS Battery Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                        for win in NSApp.windows where win.styleMask.contains(.titled) {
                            win.level = .normal
                        }
                        NSWorkspace.shared.open(url)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first {
                                app.activate()
                            }
                        }
                    }
                }
                .font(.system(size: 11))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color.black.opacity(0.2))
        }
        .frame(minWidth: 680, minHeight: 620)
        .background(Theme.background)
    }

    // MARK: - Hero Cards

    private var heroCards: some View {
        HStack(spacing: 12) {
            // Charge Level Badge
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: power?.isCharging == true ? "bolt.fill" : "battery.100")
                        .font(.system(size: 11))
                    Text("Charge")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Theme.accent)

                Text(power.map { Fmt.percent($0.levelFraction) } ?? "Unavailable")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)

                Text(chargeSubtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 98)
            .background(Theme.accent.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.accent.opacity(0.4), lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // Runtime Badge
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: power?.isACConnected == true ? (power?.isCharging == true ? "bolt.badge.clock" : "powerplug") : "clock.arrow.circlepath")
                        .font(.system(size: 11))
                    Text("Runtime")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Color.cyan)

                Text(runtimeHeadline)
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color.cyan)

                Text(runtimeSubtitle)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 98)
            .background(Color.cyan.opacity(0.10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.cyan.opacity(0.35), lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // Health Badge
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 10))
                    Text("Health")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(Theme.accent)

                Text(power?.healthFraction.map { Fmt.percent($0) } ?? "Unavailable")
                    .font(.system(size: 24, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)

                Text("Full / design capacity")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 98)
            .background(Theme.accent.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Theme.accent.opacity(0.4), lineWidth: 1.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10))

            // Temperature Badge
            VStack(spacing: 4) {
                HStack(spacing: 3) {
                    Image(systemName: "thermometer.medium")
                    Text("Battery Temp")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.accent)

                Text("\(power?.temperatureCelsius.map { String(format: "%.1f°C", $0) } ?? "–")")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.accent)

                Text(power?.temperatureCelsius == nil ? "Sensor not reported" : "Battery sensor")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Theme.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 98)
            .background(Color.white.opacity(0.025))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.08), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var chargeSubtitle: String {
        guard let p = power else { return "Internal Battery" }
        if p.isACConnected {
            return p.isCharging ? "Charging" : "AC Connected (Hold)"
        }
        return "Running on Battery"
    }

    private var runtimeHeadline: String {
        guard let p = power else { return "Unavailable" }
        if let minutes = p.timeRemainingMinutes {
            let prefix = p.isTimeEstimated ? "~" : ""
            return "\(prefix)\(BatteryMath.formatMinutes(minutes))"
        }
        if p.isACConnected {
            return "AC power"
        }
        return "Unavailable"
    }

    private var runtimeSubtitle: String {
        guard let p = power else { return "Estimated runtime" }
        if p.isACConnected {
            return p.isCharging ? "Time to 100% full" : "Powered by AC Adapter"
        }
        return p.isTimeEstimated ? "Estimated remaining" : "Active battery remaining"
    }

    private var measurements: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170))], spacing: 10) {
            ForEach(BatteryReport.measurements(power), id: \.title) { item in
                BatterySpecBox(title: item.title, value: item.value, sub: item.detail)
            }
        }
    }

    private func generateBatteryReport() -> String {
        let rows = BatteryReport.measurements(power).map { "\($0.title): \($0.value)" }
        return (["Osprey Battery Report", "Charge: " + (power.map { Fmt.percent($0.levelFraction) } ?? "Unavailable"),
                 "Health: " + (power?.healthFraction.map(Fmt.percent) ?? "Unavailable"),
                 "Runtime: " + runtimeHeadline] + rows).joined(separator: "\n")
    }

    private func copyBatteryReport() {
        let report = generateBatteryReport()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        copiedReport = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            copiedReport = false
        }
    }

    private func exportBatteryReport(asJSON: Bool) {
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.title = "Save Battery Diagnostic Report"
        panel.nameFieldStringValue = asJSON
            ? "battery_health_report.json"
            : "battery_health_report.txt"

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            let content: String
            if asJSON {
                guard let data = try? BatteryReport.json(power), let json = String(data: data, encoding: .utf8) else { return }
                content = json
            } else {
                content = generateBatteryReport()
            }
            try? content.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}

private struct BatterySpecBox: View {
    let title: String
    let value: String
    let sub: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Theme.dim)
            Text(value)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.header)
            Text(sub)
                .font(.system(size: 9))
                .foregroundStyle(Theme.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(Color.white.opacity(0.025))
        .cornerRadius(6)
    }
}
