import Foundation
import IOKit

/// Root volume usage + cumulative I/O counters from IOKit.
public struct DiskCollector {
    public init() {}

    public func usage(path: String = "/") -> DiskUsageSnapshot? {
        let url = URL(fileURLWithPath: path)
        guard
            let values = try? url.resourceValues(forKeys: [
                .volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
            ]),
            let total = values.volumeTotalCapacity,
            let available = values.volumeAvailableCapacityForImportantUsage ?? values.volumeAvailableCapacity.map(Int64.init)
        else { return nil }

        var fs = statfs()
        let fsName: String
        if statfs(path, &fs) == 0 {
            fsName = withUnsafeBytes(of: fs.f_fstypename) { raw in
                String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
            }.uppercased()
        } else {
            fsName = "?"
        }
        // max(0, …): APFS can return a negative available capacity under purgeable pressure,
        // and UInt64(negative) is a runtime trap.
        return DiskUsageSnapshot(
            total: UInt64(max(0, total)),
            free: UInt64(max(0, available)),
            fileSystem: fsName
        )
    }

    /// Sum of counters across all IOBlockStorageDriver entries (internal SSD + external drives).
    public func ioCounters() -> DiskIOCounters? {
        guard let devices = deviceCounters() else { return nil }
        let total = devices.values.reduce(BytePair(), +)
        return DiskIOCounters(bytesRead: total.incoming, bytesWritten: total.outgoing)
    }

    func deviceCounters() -> [String: BytePair]? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOBlockStorageDriver"),
            &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var counters = [String: BytePair]()
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var id: UInt64 = 0
            if IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS,
               let stats = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
               let read = stats["Bytes (Read)"] as? UInt64, let write = stats["Bytes (Write)"] as? UInt64 {
                counters[String(id)] = BytePair(incoming: read, outgoing: write)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return counters.isEmpty ? nil : counters
    }
}

struct VolumeDetails: Identifiable {
    let id: String
    let name: String
    let usage: DiskUsageSnapshot
}

extension DiskCollector {
    func volumes() -> [VolumeDetails] {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeIsLocalKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys),
                                                         options: .skipHiddenVolumes) ?? []
        return urls.compactMap { url in
            guard let info = try? url.resourceValues(forKeys: keys), info.volumeIsLocal == true,
                  let snapshot = usage(path: url.path) else { return nil }
            return VolumeDetails(id: url.path, name: info.volumeName ?? url.lastPathComponent, usage: snapshot)
        }.sorted { $0.id < $1.id }
    }
}
