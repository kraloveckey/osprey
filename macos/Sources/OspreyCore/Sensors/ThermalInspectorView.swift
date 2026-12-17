import AppKit
import SwiftUI

/// Hardware Thermal Sensors & Cooling Architecture inspector (TG Pro / Macs Fan Control style).
public struct ThermalInspectorView: View {
    @Bindable var store: MetricsStore
    @State private var report: ThermalCollector.ThermalReport?
    private let collector = ThermalCollector()

    public init(store: MetricsStore) {
        self.store = store
    }

    private func tempColor(_ temp: Double) -> Color {
        if temp >= 85 { return Color.red }
        if temp >= 70 { return Color.orange }
        if temp >= 50 { return Color.yellow }
        return Color.green
    }

    public var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.orange.opacity(0.18))
                        .frame(width: 44, height: 44)
                    Image(systemName: "flame.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Color.orange)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("Thermal Sensors & Cooling")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Color.white)

                    }
                    Text("Temperature sensors, fan speeds and macOS thermal state")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.gray)
                }

                Spacer()

                Button(action: refresh) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                        Text("Refresh")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)

            if let rep = report {
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("System thermal state", value: rep.thermalPressure)
                    LabeledContent("Fan count", value: rep.fanCount.map(String.init) ?? "Unavailable")
                    ForEach(rep.fans) { fan in
                        LabeledContent("Fan \(fan.id + 1)", value: "\(fan.rpm) RPM")
                    }
                    if let count = rep.fanCount, count > rep.fans.count {
                        Text("Some fan speed readings are unavailable.").foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 20)

                // Thermal Zones Grid
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("TEMPERATURE SENSORS")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.gray)
                        Spacer()
                        if rep.zones.isEmpty { Text("Unavailable").foregroundStyle(.secondary) }
                    }

                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        ForEach(rep.zones) { zone in
                            sensorTile(zone)
                        }
                    }
                }
                .padding(14)
                .background(Color.white.opacity(0.03))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.06), lineWidth: 1))
                .padding(.horizontal, 20)
            } else {
                ProgressView()
                    .frame(height: 200)
            }

            Spacer()
        }
        .frame(width: 640, height: 530)
        .background(Theme.background)
        .onAppear {
            refresh()
        }
    }

    private func sensorTile(_ zone: ThermalCollector.ThermalZone) -> some View {
        let col = tempColor(zone.tempC)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: zone.icon)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.gray)
                Text(zone.category)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.gray)
                Spacer()
                Text(String(format: "%.1f°C", zone.tempC))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(col)
            }

            Text(zone.name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.9))
                .lineLimit(1)

            // Mini bar
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 3)
                    Capsule()
                        .fill(col)
                        .frame(width: max(2, min(geo.size.width, geo.size.width * CGFloat(zone.tempC) / 100.0)), height: 3)
                }
            }
            .frame(height: 3)
        }
        .padding(10)
        .background(Color.white.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.white.opacity(0.05), lineWidth: 1))
    }

    private func refresh() {
        let bTemp = store.power?.temperatureCelsius
        let sTemp = store.smart?.primaryDrive?.temperatureC
        self.report = collector.collectReport(batteryTempC: bTemp, ssdTempC: sTemp)
    }
}
