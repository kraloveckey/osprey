import Foundation

/// Adapter metadata reported by the battery service.
public struct AdapterInfo: Equatable, Sendable {
    public let isConnected: Bool
    public let watts: Int?
    public let adapterName: String
    public let vendor: String

    public init(isConnected: Bool, watts: Int?, adapterName: String, vendor: String) {
        self.isConnected = isConnected
        self.watts = watts
        self.adapterName = adapterName
        self.vendor = vendor
    }
}

/// Battery snapshot. Optional fields come from the AppleSmartBattery registry
/// and may be absent (e.g. a Mac mini has no battery at all -> snapshot is nil).
public struct PowerSnapshot: Equatable, Sendable {
    public let levelFraction: Double        // 0...1
    public let healthFraction: Double?      // 0...1
    public let isCharging: Bool
    public let isACConnected: Bool
    public let timeRemainingMinutes: Int?   // time to discharge or to full charge
    public let isTimeEstimated: Bool
    public let cycleCount: Int?
    public let temperatureCelsius: Double?
    public let adapter: AdapterInfo?
    public let voltageMillivolts: Int?
    public let amperageMilliamp: Int?
    public let remainingCapacityMAh: Int?
    public let fullCapacityMAh: Int?
    public let designCapacityMAh: Int?
    public let reportedAdapterWatts: Int?
    public let systemWatts: Double?
    public let isLowPowerMode: Bool

    public init(
        levelFraction: Double,
        healthFraction: Double?,
        isCharging: Bool,
        isACConnected: Bool = false,
        timeRemainingMinutes: Int?,
        isTimeEstimated: Bool = false,
        cycleCount: Int?,
        temperatureCelsius: Double?,
        adapter: AdapterInfo? = nil,
        voltageMillivolts: Int? = nil,
        amperageMilliamp: Int? = nil,
        remainingCapacityMAh: Int? = nil,
        fullCapacityMAh: Int? = nil,
        designCapacityMAh: Int? = nil,
        reportedAdapterWatts: Int? = nil,
        systemWatts: Double? = nil,
        isLowPowerMode: Bool = false
    ) {
        self.levelFraction = levelFraction
        self.healthFraction = healthFraction
        self.isCharging = isCharging
        self.isACConnected = isACConnected
        self.timeRemainingMinutes = timeRemainingMinutes
        self.isTimeEstimated = isTimeEstimated
        self.cycleCount = cycleCount
        self.temperatureCelsius = temperatureCelsius
        self.adapter = adapter
        self.voltageMillivolts = voltageMillivolts
        self.amperageMilliamp = amperageMilliamp
        self.remainingCapacityMAh = remainingCapacityMAh
        self.fullCapacityMAh = fullCapacityMAh
        self.designCapacityMAh = designCapacityMAh
        self.reportedAdapterWatts = reportedAdapterWatts
        self.systemWatts = systemWatts
        self.isLowPowerMode = isLowPowerMode
    }
}

enum BatteryReport {
    static func measurements(_ p: PowerSnapshot?) -> [(title: String, value: String, detail: String)] {
        func reading(_ value: Int?, _ unit: String = "") -> String {
            value.map { "\($0)\(unit)" } ?? "Unavailable"
        }
        return [
            ("Power source", p.map { $0.isACConnected ? "AC power" : "Battery" } ?? "Unavailable", "IOPowerSources"),
            ("Low Power Mode", p.map { $0.isLowPowerMode ? "On" : "Off" } ?? "Unavailable", "macOS power setting"),
            ("Battery power", p?.systemWatts.map { String(format: "%+.1f W", $0) } ?? "Unavailable", "Pack voltage × current"),
            ("Pack voltage", reading(p?.voltageMillivolts, " mV"), "Battery pack"),
            ("Current", reading(p?.amperageMilliamp, " mA"), "Battery pack"),
            ("Cycle count", reading(p?.cycleCount), "Accumulated cycles"),
            ("Remaining capacity", reading(p?.remainingCapacityMAh, " mAh"), "Current charge"),
            ("Full capacity", reading(p?.fullCapacityMAh, " mAh"), "Maximum charge"),
            ("Design capacity", reading(p?.designCapacityMAh, " mAh"), "Design rating"),
            ("Battery temperature", p?.temperatureCelsius.map { String(format: "%.1f °C", $0) } ?? "Unavailable", "Battery sensor"),
            ("Power adapter", p?.adapter?.adapterName ?? "Unavailable", p?.adapter?.vendor ?? "Vendor unavailable"),
            ("Adapter rating", reading(p?.reportedAdapterWatts, " W"), "Reported by the adapter")
        ]
    }

    static func json(_ p: PowerSnapshot?) throws -> Data {
        let fields: [String: Any?] = [
            "levelPercent": p.map { $0.levelFraction * 100 }, "healthPercent": p?.healthFraction.map { $0 * 100 },
            "isCharging": p?.isCharging, "isACConnected": p?.isACConnected, "systemWatts": p?.systemWatts,
            "voltageMillivolts": p?.voltageMillivolts, "amperageMilliamp": p?.amperageMilliamp,
            "cycleCount": p?.cycleCount, "temperatureCelsius": p?.temperatureCelsius,
            "timeRemainingMinutes": p?.timeRemainingMinutes, "isTimeEstimated": p?.isTimeEstimated,
            "remainingCapacityMAh": p?.remainingCapacityMAh, "fullCapacityMAh": p?.fullCapacityMAh,
            "designCapacityMAh": p?.designCapacityMAh, "adapterWatts": p?.reportedAdapterWatts
        ]
        return try JSONSerialization.data(withJSONObject: fields.mapValues { $0 ?? NSNull() }, options: [.prettyPrinted, .sortedKeys])
    }
}
