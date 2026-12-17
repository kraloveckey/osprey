import Foundation
import IOKit
import IOKit.ps

/// Battery data collector: IOPowerSources (level, status) + AppleSmartBattery registry
/// (cycles, capacities, temperature).
public struct PowerCollector {
    public init() {}

    /// nil - if no battery power source is present (desktop Mac).
    public func sample(batteryTemperatureFallback: () -> Double? = { nil }) -> PowerSnapshot? {
        guard
            let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
            let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }

        // Look specifically for the internal battery: the first list entry may be an external UPS.
        let internalBattery = list.first { ref in
            let d = IOPSGetPowerSourceDescription(blob, ref)?.takeUnretainedValue() as? [String: Any]
            return d?[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
        }
        guard
            let source = internalBattery,
            let desc = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any]
        else { return nil }

        guard let currentCapacity = desc[kIOPSCurrentCapacityKey] as? Int, currentCapacity >= 0,
              let maxCapacity = desc[kIOPSMaxCapacityKey] as? Int, maxCapacity > 0,
              let isCharging = desc[kIOPSIsChargingKey] as? Bool else { return nil }
        let battery = smartBatteryProperties()
        let isConnected = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue || (battery?["ExternalConnected"] as? Bool == true)

        let batteryData = battery?["BatteryData"] as? [String: Any]
        let rawCurrent = (batteryData?["AppleRawCurrentCapacity"] as? Int)
            ?? (batteryData?["RemainingCapacity"] as? Int)
            ?? (battery?["AppleRawCurrentCapacity"] as? Int)
            ?? (battery?["RemainingCapacity"] as? Int)

        let cycleCount = (battery?["CycleCount"] as? Int) ?? (batteryData?["CycleCount"] as? Int)
        let designCapacity = (batteryData?["DesignCapacity"] as? Int) ?? (battery?["DesignCapacity"] as? Int)
        let rawMax = (batteryData?["AppleRawMaxCapacity"] as? Int)
            ?? (batteryData?["FullChargeCapacity"] as? Int)
            ?? (battery?["AppleRawMaxCapacity"] as? Int)
            ?? (battery?["NominalChargeCapacity"] as? Int)

        var timeRemaining: Int? = nil
        var isTimeEstimated = false

        if isConnected {
            if isCharging {
                let m = desc[kIOPSTimeToFullChargeKey] as? Int ?? -1
                if m > 0 && m < 1440 {
                    timeRemaining = m
                } else if let rawCurrent, let rawMax, rawMax > rawCurrent {
                    let remainingChargeMAh = rawMax - rawCurrent
                    let amperage = (battery?["InstantAmperage"] as? Int) ?? (battery?["Amperage"] as? Int) ?? 0
                    if amperage > 50 {
                        timeRemaining = Int((Double(remainingChargeMAh) / Double(amperage)) * 60.0)
                        isTimeEstimated = true
                    }
                }
            }
        } else {
            let m = desc[kIOPSTimeToEmptyKey] as? Int ?? -1
            let avgTimeToEmpty = (battery?["AvgTimeToEmpty"] as? Int) ?? (batteryData?["AvgTimeToEmpty"] as? Int) ?? 65535

            if m > 0 && m < 1440 {
                timeRemaining = m
            } else if avgTimeToEmpty > 0 && avgTimeToEmpty < 1440 {
                timeRemaining = avgTimeToEmpty
            } else {
                let amperage = (battery?["InstantAmperage"] as? Int) ?? (battery?["Amperage"] as? Int) ?? 0
                if let rawCurrent, amperage < -50 {
                    let calculated = Int((Double(rawCurrent) / abs(Double(amperage))) * 60.0)
                    if calculated > 0 && calculated < 1440 {
                        timeRemaining = calculated
                        isTimeEstimated = true
                    }
                }
            }
        }

        var health: Double?
        if let rawMax, let designCapacity {
            health = BatteryMath.health(rawMaxCapacity: rawMax, designCapacity: designCapacity)
        }
        let rawTemperature = (battery?["Temperature"] as? NSNumber)?.intValue
        let temperature = rawTemperature.flatMap { raw -> Double? in
            let degrees = BatteryMath.celsius(fromRawTemperature: raw)
            return raw != 0 && (-20...100).contains(degrees) ? degrees : nil
        } ?? batteryTemperatureFallback()

        // Adapter & Cable inspection
        var adapterInfo: AdapterInfo? = nil

        var reportedAdapterWatts: Int?
        if isConnected {
            let details = (battery?["AdapterDetails"] as? [String: Any])
                ?? ((battery?["AppleRawAdapterDetails"] as? [[String: Any]])?.first)
            reportedAdapterWatts = details?["Watts"] as? Int ?? battery?["Watts"] as? Int
            adapterInfo = AdapterInfo(
                isConnected: true, watts: reportedAdapterWatts,
                adapterName: details?["Name"] as? String ?? details?["Description"] as? String ?? "Power adapter",
                vendor: details?["Manufacturer"] as? String ?? "Unavailable"
            )
        }

        let voltageMV = (battery?["Voltage"] as? Int) ?? (batteryData?["Voltage"] as? Int)
        let amperageMA = (battery?["InstantAmperage"] as? Int)
            ?? (battery?["Amperage"] as? Int)
            ?? (batteryData?["InstantAmperage"] as? Int)
            ?? (batteryData?["Amperage"] as? Int)

        var systemWatts: Double? = nil
        if let v = voltageMV, let a = amperageMA {
            systemWatts = (Double(v) * Double(a)) / 1_000_000.0
        }

        let isLPM = ProcessInfo.processInfo.isLowPowerModeEnabled

        return PowerSnapshot(
            levelFraction: maxCapacity > 0 ? min(1.0, Double(currentCapacity) / Double(maxCapacity)) : 0,
            healthFraction: health,
            isCharging: isCharging,
            isACConnected: isConnected,
            timeRemainingMinutes: timeRemaining,
            isTimeEstimated: isTimeEstimated,
            cycleCount: cycleCount,
            temperatureCelsius: temperature,
            adapter: adapterInfo,
            voltageMillivolts: voltageMV,
            amperageMilliamp: amperageMA,
            remainingCapacityMAh: rawCurrent,
            fullCapacityMAh: rawMax,
            designCapacityMAh: designCapacity,
            reportedAdapterWatts: reportedAdapterWatts,
            systemWatts: systemWatts,
            isLowPowerMode: isLPM
        )
    }

    private func smartBatteryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault,
            IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS
        else { return nil }
        return unmanaged?.takeRetainedValue() as? [String: Any]
    }
}
