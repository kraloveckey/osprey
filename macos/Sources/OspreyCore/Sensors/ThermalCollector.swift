import Foundation
import IOKit

/// Collects hardware thermal sensor readings and active/passive cooling status.
public final class ThermalCollector {
    public struct ThermalZone: Identifiable, Equatable {
        public let id: String
        public let name: String
        public let tempC: Double
        public let category: String
        public let icon: String

        public init(id: String, name: String, tempC: Double, category: String, icon: String) {
            self.id = id
            self.name = name
            self.tempC = tempC
            self.category = category
            self.icon = icon
        }
    }

    public struct FanInfo: Identifiable, Equatable {
        public let id: Int
        public let rpm: Int
    }

    public struct ThermalReport: Equatable {
        public let zones: [ThermalZone]
        public let thermalPressure: String
        public let fanCount: Int?
        public let fans: [FanInfo]
    }

    private let smc = SMCTemperature()
    public init() {}

    public func collectReport(batteryTempC: Double? = nil, ssdTempC: Int? = nil) -> ThermalReport {
        var zones: [ThermalZone] = []
        func sensor(_ id: String, _ name: String, _ value: Double?, _ category: String, _ icon: String) {
            if let value {
                zones.append(ThermalZone(id: id, name: name, tempC: value, category: category, icon: icon))
            }
        }
        sensor("cpu", "CPU", smc.cpuTemperature(), "Compute", "cpu")
        sensor("gpu", "GPU", smc.gpuTemperature(), "Graphics", "square.grid.3x3.fill")
        sensor("battery", "Battery pack", batteryTempC, "Power", "battery.100")
        sensor("disk", "Primary drive", ssdTempC.map(Double.init), "Storage", "internaldrive")
        let count = smc.fanValue("FNum").flatMap { (0...16).contains($0) ? $0 : nil }
        let fans = (0..<(count ?? 0)).compactMap { index in
            smc.fanValue(String(format: "F%XAc", index)).map { FanInfo(id: index, rpm: $0) }
        }
        return ThermalReport(zones: zones, thermalPressure: ProcessInfo.processInfo.thermalState.displayName,
                             fanCount: count, fans: fans)
    }
}
