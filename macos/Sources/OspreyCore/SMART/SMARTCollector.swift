import Foundation

public struct DrivePartitionInfo: Identifiable, Sendable, Codable {
    public var id: String { name + mountPoint }
    public let name: String
    public let mountPoint: String
    public let fsType: String
    public let totalBytes: UInt64
    public let usedBytes: UInt64
    public let freeBytes: UInt64
    public let totalFormatted: String
    public let usedFormatted: String
    public let freeFormatted: String
    public let usedPercent: Double
    public let isSystem: Bool

    public init(
        name: String,
        mountPoint: String,
        fsType: String,
        totalBytes: UInt64,
        usedBytes: UInt64,
        freeBytes: UInt64,
        totalFormatted: String,
        usedFormatted: String,
        freeFormatted: String,
        usedPercent: Double,
        isSystem: Bool
    ) {
        self.name = name
        self.mountPoint = mountPoint
        self.fsType = fsType
        self.totalBytes = totalBytes
        self.usedBytes = usedBytes
        self.freeBytes = freeBytes
        self.totalFormatted = totalFormatted
        self.usedFormatted = usedFormatted
        self.freeFormatted = freeFormatted
        self.usedPercent = usedPercent
        self.isSystem = isSystem
    }
}

public struct SMARTAttribute: Identifiable, Sendable, Codable {
    public var id: Int
    public let name: String
    public let current: Int?
    public let worst: Int?
    public let threshold: Int?
    public let rawHex: String
    public let rawDec: String
    public let status: String

    public init(
        id: Int,
        name: String,
        current: Int? = nil,
        worst: Int? = nil,
        threshold: Int? = nil,
        rawHex: String = "0x0",
        rawDec: String = "0",
        status: String = "normal"
    ) {
        self.id = id
        self.name = name
        self.current = current
        self.worst = worst
        self.threshold = threshold
        self.rawHex = rawHex
        self.rawDec = rawDec
        self.status = status
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(name, forKey: .name)
        try values.encode(current, forKey: .current)
        try values.encode(worst, forKey: .worst)
        try values.encode(threshold, forKey: .threshold)
        try values.encode(rawHex, forKey: .rawHex)
        try values.encode(rawDec, forKey: .rawDec)
        try values.encode(status, forKey: .status)
    }
}

public struct SMARTDriveInfo: Identifiable, Sendable, Codable {
    public var id: String { diskId }
    public let diskId: String
    public let deviceNode: String
    public let model: String
    public let serialNumber: String
    public let firmwareVersion: String
    public let protocolName: String
    public let mediaType: String
    public let sizeFormatted: String
    public let sizeBytes: UInt64?
    public let isInternal: Bool
    public let healthPercent: Int?
    public let healthStatus: String
    public let temperatureC: Int?
    public var temperatureF: Int? { temperatureC.map { Int((Double($0) * 9 / 5 + 32).rounded()) } }
    public var temperatureText: String { Fmt.measurement(temperatureC, "°C") }
    public var healthText: String { Fmt.measurement(healthPercent, "%") }
    public let availableSparePercent: Int?
    public let availableSpareThreshold: Int?
    public let percentageUsed: Int?
    public let dataUnitsWrittenBytes: UInt64?
    public let dataUnitsReadBytes: UInt64?
    public let tbwWritten: Double?
    public let tbwRead: Double?
    public let powerOnHours: UInt64?
    public let powerCycleCount: UInt64?
    public let unsafeShutdowns: UInt64?
    public let criticalWarning: Int?
    public let mediaErrors: UInt64?
    public let numErrLogEntries: UInt64?
    public let attributes: [SMARTAttribute]
    public let partitions: [DrivePartitionInfo]

    public init(
        diskId: String,
        deviceNode: String,
        model: String,
        serialNumber: String = "Unknown",
        firmwareVersion: String = "Unknown",
        protocolName: String = "Unavailable",
        mediaType: String = "Unavailable",
        sizeFormatted: String = "Unavailable",
        sizeBytes: UInt64? = nil,
        isInternal: Bool = true,
        healthPercent: Int? = nil,
        healthStatus: String = "Unavailable",
        temperatureC: Int? = nil,
        availableSparePercent: Int? = nil,
        availableSpareThreshold: Int? = nil,
        percentageUsed: Int? = nil,
        dataUnitsWrittenBytes: UInt64? = nil,
        dataUnitsReadBytes: UInt64? = nil,
        tbwWritten: Double? = nil,
        tbwRead: Double? = nil,
        powerOnHours: UInt64? = nil,
        powerCycleCount: UInt64? = nil,
        unsafeShutdowns: UInt64? = nil,
        criticalWarning: Int? = nil,
        mediaErrors: UInt64? = nil,
        numErrLogEntries: UInt64? = nil,
        attributes: [SMARTAttribute] = [],
        partitions: [DrivePartitionInfo] = []
    ) {
        self.diskId = diskId
        self.deviceNode = deviceNode
        self.model = model
        self.serialNumber = serialNumber
        self.firmwareVersion = firmwareVersion
        self.protocolName = protocolName
        self.mediaType = mediaType
        self.sizeFormatted = sizeFormatted
        self.sizeBytes = sizeBytes
        self.isInternal = isInternal
        self.healthPercent = healthPercent
        self.healthStatus = healthStatus
        self.temperatureC = temperatureC
        self.availableSparePercent = availableSparePercent
        self.availableSpareThreshold = availableSpareThreshold
        self.percentageUsed = percentageUsed
        self.dataUnitsWrittenBytes = dataUnitsWrittenBytes
        self.dataUnitsReadBytes = dataUnitsReadBytes
        self.tbwWritten = tbwWritten
        self.tbwRead = tbwRead
        self.powerOnHours = powerOnHours
        self.powerCycleCount = powerCycleCount
        self.unsafeShutdowns = unsafeShutdowns
        self.criticalWarning = criticalWarning
        self.mediaErrors = mediaErrors
        self.numErrLogEntries = numErrLogEntries
        self.attributes = attributes
        self.partitions = partitions
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(diskId, forKey: .diskId)
        try values.encode(deviceNode, forKey: .deviceNode)
        try values.encode(model, forKey: .model)
        try values.encode(serialNumber, forKey: .serialNumber)
        try values.encode(firmwareVersion, forKey: .firmwareVersion)
        try values.encode(protocolName, forKey: .protocolName)
        try values.encode(mediaType, forKey: .mediaType)
        try values.encode(sizeFormatted, forKey: .sizeFormatted)
        try values.encode(sizeBytes, forKey: .sizeBytes)
        try values.encode(isInternal, forKey: .isInternal)
        try values.encode(healthPercent, forKey: .healthPercent)
        try values.encode(healthStatus, forKey: .healthStatus)
        try values.encode(temperatureC, forKey: .temperatureC)
        try values.encode(availableSparePercent, forKey: .availableSparePercent)
        try values.encode(availableSpareThreshold, forKey: .availableSpareThreshold)
        try values.encode(percentageUsed, forKey: .percentageUsed)
        try values.encode(dataUnitsWrittenBytes, forKey: .dataUnitsWrittenBytes)
        try values.encode(dataUnitsReadBytes, forKey: .dataUnitsReadBytes)
        try values.encode(tbwWritten, forKey: .tbwWritten)
        try values.encode(tbwRead, forKey: .tbwRead)
        try values.encode(powerOnHours, forKey: .powerOnHours)
        try values.encode(powerCycleCount, forKey: .powerCycleCount)
        try values.encode(unsafeShutdowns, forKey: .unsafeShutdowns)
        try values.encode(criticalWarning, forKey: .criticalWarning)
        try values.encode(mediaErrors, forKey: .mediaErrors)
        try values.encode(numErrLogEntries, forKey: .numErrLogEntries)
        try values.encode(attributes, forKey: .attributes)
        try values.encode(partitions, forKey: .partitions)
    }
}

public struct SMARTSnapshot: Sendable {
    public let drives: [SMARTDriveInfo]
    public let primaryDrive: SMARTDriveInfo?
    public let highestTempC: Int?
    public let isOverheating: Bool

    public init(
        drives: [SMARTDriveInfo] = [],
        primaryDrive: SMARTDriveInfo? = nil,
        highestTempC: Int? = nil,
        isOverheating: Bool = false
    ) {
        self.drives = drives
        self.primaryDrive = primaryDrive ?? drives.first
        self.highestTempC = highestTempC
        self.isOverheating = isOverheating
    }
}

public final class SMARTCollector: @unchecked Sendable {
    private var lastAlertTimestamp: Date?

    public init() {}

    public func sample() -> SMARTSnapshot {
        let diskIds = enumeratePhysicalDisks()
        let containers = apfsContainers()
        let drives = diskIds.compactMap { inspectDrive(diskId: $0, containers: containers) }
        let primary = drives.first(where: { $0.isInternal }) ?? drives.first
        let maxTemp = drives.compactMap(\.temperatureC).max()
        let threshold = UserDefaults.standard.double(forKey: WidgetSettings.diskTempThresholdKey)
        let effectiveThreshold = threshold > 0 ? threshold : WidgetSettings.defaultDiskTempThreshold
        let isOverheating = maxTemp.map { Double($0) >= effectiveThreshold } ?? false

        // Check if we need to dispatch overheat alerts
        if isOverheating {
            let now = Date()
            if lastAlertTimestamp == nil || now.timeIntervalSince(lastAlertTimestamp!) > 1800 { // 30 min cooldown
                lastAlertTimestamp = now
                if let maxTemp, let hotDrive = drives.first(where: { $0.temperatureC == maxTemp }) {
                    AlertDispatcher.dispatchHardwareAlert(
                        title: "Disk Overheating Warning",
                        driveModel: hotDrive.model,
                        temperatureC: maxTemp,
                        thresholdC: effectiveThreshold,
                        healthStatus: hotDrive.healthStatus
                    )
                }
            }
        }

        return SMARTSnapshot(
            drives: drives,
            primaryDrive: primary,
            highestTempC: maxTemp,
            isOverheating: isOverheating
        )
    }

    private func enumeratePhysicalDisks() -> [String] {
        var diskIds: [String] = []
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["list", "physical"]
        let pipe = Pipe()
        process.standardOutput = pipe

        if (try? process.run()) != nil {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let text = String(data: data, encoding: .utf8) {
                for line in text.components(separatedBy: "\n") {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("/dev/disk") && trimmed.contains("physical") {
                        if let space = trimmed.firstIndex(of: " ") {
                            let node = String(trimmed[..<space])
                            let id = node.replacingOccurrences(of: "/dev/", with: "")
                            if !diskIds.contains(id) {
                                diskIds.append(id)
                            }
                        }
                    }
                }
            }
        }

        return diskIds
    }

    private func diskInfo(_ arguments: [String]) -> [String: Any] {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        task.arguments = arguments
        task.standardOutput = pipe
        guard (try? task.run()) != nil else { return [:] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return [:] }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
    }

    private func apfsContainers() -> [String: Set<String>] {
        let containers = diskInfo(["apfs", "list", "-plist"])["Containers"] as? [[String: Any]] ?? []
        var result: [String: Set<String>] = [:]
        for container in containers {
            guard let name = container["ContainerReference"] as? String,
                  let stores = container["PhysicalStores"] as? [[String: Any]] else { continue }
            result[name] = Set(stores.compactMap { $0["DeviceIdentifier"] as? String })
        }
        return result
    }

    private func inspectDrive(diskId: String, containers: [String: Set<String>]) -> SMARTDriveInfo? {
        let info = diskInfo(["info", "-plist", diskId])
        guard info["DeviceIdentifier"] as? String == diskId, let internalDrive = info["Internal"] as? Bool else { return nil }
        let device = "/dev/" + diskId
        var json: [String: Any] = [:]
        if let bin = findSmartctl() {
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: bin)
            task.arguments = ["-a", "-j", device]
            task.standardOutput = pipe
            if (try? task.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            }
        }
        return Self.drive(diskId: diskId, internalDrive: internalDrive, info: info, json: json,
                          partitions: getPartitions(diskId: diskId, isInternal: internalDrive, containers: containers))
    }

    static func drive(diskId: String, internalDrive: Bool, info: [String: Any], json: [String: Any],
                      partitions: [DrivePartitionInfo]) -> SMARTDriveInfo {
        let nvme = json["nvme_smart_health_information_log"] as? [String: Any] ?? [:]
        let ata = json["ata_smart_attributes"] as? [String: Any]
        let status = (json["smart_status"] as? [String: Any])?["passed"] as? Bool
        let wear = nvme["percentage_used"] as? Int
        let health = wear.map { max(0, 100 - $0) }
        let warning = nvme["critical_warning"] as? Int
        let temperature = nvme["temperature"] as? Int ?? (json["temperature"] as? [String: Any])?["current"] as? Int
        let diskStatus = info["SMARTStatus"] as? String
        let healthStatus: String
        if status == false || diskStatus == "Failing" || (warning ?? 0) > 0 || health.map({ $0 < 50 }) == true {
            healthStatus = "BAD"
        } else if health.map({ $0 < 85 }) == true || temperature.map({ $0 > 65 }) == true {
            healthStatus = "CAUTION"
        } else if status == true || diskStatus == "Verified" {
            healthStatus = "GOOD"
        } else { healthStatus = "Unavailable" }

        func counter(_ value: Any?) -> UInt64? {
            guard let number = value as? NSNumber else { return nil }
            return UInt64(exactly: number)
        }
        func bytes(_ key: String) -> UInt64? {
            guard let units = counter(nvme[key]) else { return nil }
            let (result, overflow) = units.multipliedReportingOverflow(by: 512_000)
            return overflow ? nil : result
        }
        let written = bytes("data_units_written"), read = bytes("data_units_read")
        var attributes: [SMARTAttribute] = []
        let fields = ["critical_warning", "temperature", "available_spare", "available_spare_threshold", "percentage_used",
                      "data_units_read", "data_units_written", "host_reads", "host_writes", "controller_busy_time",
                      "power_cycles", "power_on_hours", "unsafe_shutdowns", "media_errors", "num_err_log_entries"]
        for (index, key) in fields.enumerated() {
            guard let raw = counter(nvme[key]) else { continue }
            attributes.append(SMARTAttribute(id: index + 1, name: key.replacingOccurrences(of: "_", with: " ").capitalized,
                rawHex: String(format: "0x%llX", raw), rawDec: String(raw), status: "reported"))
        }
        for row in ata?["table"] as? [[String: Any]] ?? [] {
            guard let id = row["id"] as? Int, let raw = row["raw"] as? [String: Any] else { continue }
            let number = counter(raw["value"])
            let value = row["value"] as? Int, threshold = row["thresh"] as? Int
            let status: String
            if let value, let threshold { status = value <= threshold && threshold > 0 ? "critical" : "normal" }
            else { status = "reported" }
            attributes.append(SMARTAttribute(id: id, name: row["name"] as? String ?? "Attribute \(id)", current: value,
                worst: row["worst"] as? Int, threshold: threshold, rawHex: number.map { String(format: "0x%llX", $0) } ?? "Unavailable",
                rawDec: raw["string"] as? String ?? number.map(String.init) ?? "Unavailable", status: status))
        }
        let size = counter(info["TotalSize"]) ?? counter(info["Size"])
        let solidState = info["SolidState"] as? Bool
        return SMARTDriveInfo(diskId: diskId, deviceNode: "/dev/" + diskId,
            model: json["model_name"] as? String ?? info["MediaName"] as? String ?? diskId,
            serialNumber: json["serial_number"] as? String ?? "Unavailable", firmwareVersion: json["firmware_version"] as? String ?? "Unavailable",
            protocolName: info["BusProtocol"] as? String ?? (json["device"] as? [String: Any])?["protocol"] as? String ?? "Unavailable",
            mediaType: solidState.map { $0 ? "SSD" : "Rotational" } ?? "Unavailable", sizeFormatted: size.map(Fmt.storageSize) ?? "Unavailable",
            sizeBytes: size, isInternal: internalDrive, healthPercent: health, healthStatus: healthStatus, temperatureC: temperature,
            availableSparePercent: nvme["available_spare"] as? Int, availableSpareThreshold: nvme["available_spare_threshold"] as? Int,
            percentageUsed: wear, dataUnitsWrittenBytes: written, dataUnitsReadBytes: read,
            tbwWritten: written.map { Double($0) / 1e12 }, tbwRead: read.map { Double($0) / 1e12 },
            powerOnHours: counter(nvme["power_on_hours"]) ?? counter((json["power_on_time"] as? [String: Any])?["hours"]),
            powerCycleCount: counter(nvme["power_cycles"]) ?? counter(json["power_cycle_count"]),
            unsafeShutdowns: counter(nvme["unsafe_shutdowns"]), criticalWarning: warning,
            mediaErrors: counter(nvme["media_errors"]), numErrLogEntries: counter(nvme["num_err_log_entries"]),
            attributes: attributes, partitions: partitions)
    }

    private func findSmartctl() -> String? {
        let candidates = [
            "/opt/homebrew/sbin/smartctl",
            "/usr/local/sbin/smartctl",
            "/opt/homebrew/bin/smartctl",
            "/usr/local/bin/smartctl",
            "/usr/bin/smartctl"
        ]
        return candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) })
    }

    private func getPartitions(diskId: String, isInternal: Bool, containers: [String: Set<String>]) -> [DrivePartitionInfo] {
        var parts: [DrivePartitionInfo] = []
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeIsInternalKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: []) else {
            return []
        }

        for url in urls {
            var s = statfs()
            guard statfs(url.path, &s) == 0 else { continue }
            let devNode = withUnsafeBytes(of: s.f_mntfromname) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }
            let fsName = withUnsafeBytes(of: s.f_fstypename) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }.uppercased()

            let node = URL(fileURLWithPath: devNode).lastPathComponent
            let direct = node == diskId || node.hasPrefix(diskId + "s")
            let apfs = containers.contains { container, stores in
                node.hasPrefix(container + "s") && stores.contains { $0 == diskId || $0.hasPrefix(diskId + "s") }
            }
            guard direct || apfs else { continue }

            if let vals = try? url.resourceValues(forKeys: Set(keys)) {
                let name = vals.volumeName ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)
                if isInternal && url.path != "/" && (url.path.hasPrefix("/System/Volumes") || url.path.hasPrefix("/Volumes/Recovery")) {
                    continue
                }

                guard let capacity = vals.volumeTotalCapacity, capacity > 0,
                      let available = vals.volumeAvailableCapacity, available >= 0 else { continue }
                let total = UInt64(capacity), free = UInt64(available)
                let used = total >= free ? total - free : 0
                let usedFraction = total > 0 ? Double(used) / Double(total) : 0.0

                parts.append(DrivePartitionInfo(
                    name: name,
                    mountPoint: url.path,
                    fsType: fsName,
                    totalBytes: total,
                    usedBytes: used,
                    freeBytes: free,
                    totalFormatted: Fmt.storageSize(total),
                    usedFormatted: Fmt.storageSize(used),
                    freeFormatted: Fmt.storageSize(free),
                    usedPercent: usedFraction * 100.0,
                    isSystem: url.path == "/"
                ))
            }
        }

        return parts
    }
}
