import IOKit
import Metal

struct GraphicsClient: Identifiable, Sendable {
    let id: Int32
    let name: String
    var connections: Int
}

struct GraphicsSample: Identifiable, Sendable {
    let id: UInt64
    let name: String
    let cores: Int?
    let utilization: Double?
    let renderer: Double?
    let tiler: Double?
    let compute: Double?
    let video: Double?
    let other: Double?
    let clients: [GraphicsClient]
}

enum GraphicsCollector {
    static func sample(includeClients: Bool) -> [GraphicsSample] {
        let devices = MTLCopyAllDevices()
        var rows = [GraphicsSample]()
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var entry = IOIteratorNext(iterator)
            while entry != 0 {
                defer {
                    IOObjectRelease(entry)
                    entry = IOIteratorNext(iterator)
                }
                var id: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(entry, &id) == KERN_SUCCESS else { continue }
                rows.append(sample(id: id, name: devices.first { $0.registryID == id }?.name, entry: entry, includeClients: includeClients))
            }
        }
        for device in devices where !rows.contains(where: { $0.id == device.registryID }) {
            let entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(device.registryID))
            defer { if entry != 0 { IOObjectRelease(entry) } }
            rows.append(sample(id: device.registryID, name: device.name, entry: entry, includeClients: includeClients))
        }
        return rows.sorted { $0.id < $1.id }
    }

    private static func sample(id: UInt64, name: String?, entry: io_registry_entry_t, includeClients: Bool) -> GraphicsSample {
        func property(_ name: String) -> Any? {
            guard entry != 0 else { return nil }
            return IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        }
        let stats = property("PerformanceStatistics") as? [String: Any]
        func fraction(_ key: String) -> Double? {
            guard let number = stats?[key] as? NSNumber, (0...100).contains(number.doubleValue) else { return nil }
            return number.doubleValue / 100
        }
        return GraphicsSample(id: id, name: name ?? property("model") as? String ?? "Graphics processor",
                              cores: (property("gpu-core-count") as? NSNumber)?.intValue,
                              utilization: fraction("Device Utilization %"), renderer: fraction("Renderer Utilization %"),
                              tiler: fraction("Tiler Utilization %"), compute: fraction("Compute Utilization %"),
                              video: fraction("Video Engine Utilization %"), other: fraction("Other Utilization %"),
                              clients: includeClients ? clients(of: entry) : [])
    }

    private static func clients(of entry: io_registry_entry_t) -> [GraphicsClient] {
        var iterator: io_iterator_t = 0
        guard entry != 0, IORegistryEntryGetChildIterator(entry, kIOServicePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var clients = [Int32: GraphicsClient]()
        var child = IOIteratorNext(iterator)
        while child != 0 {
            defer {
                IOObjectRelease(child)
                child = IOIteratorNext(iterator)
            }
            guard let creator = IORegistryEntryCreateCFProperty(child, "IOUserClientCreator" as CFString,
                                                                 kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                  creator.hasPrefix("pid "), let comma = creator.firstIndex(of: ","),
                  let pid = Int32(creator[creator.index(creator.startIndex, offsetBy: 4)..<comma])
            else { continue }
            let name = creator[creator.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            clients[pid, default: GraphicsClient(id: pid, name: name, connections: 0)].connections += 1
        }
        return Array(clients.values.sorted {
            if $0.connections == $1.connections { return $0.id < $1.id }
            return $0.connections > $1.connections
        }.prefix(8))
    }

}
