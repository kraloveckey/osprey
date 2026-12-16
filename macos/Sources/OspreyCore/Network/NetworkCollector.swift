import Foundation
import SystemConfiguration
import Darwin

/// Collects live network I/O counters and primary interface info from the OS.
public final class NetworkCollector {
    private var useLinkCounters: Bool?
    public init() {}

    /// Returns cumulative byte counters summed across all non-loopback interfaces,
    /// or nil if `getifaddrs` fails.
    public func ioCounters() -> NetIOCounters? {
        guard let devices = interfaceCounters() else { return nil }
        let total = devices.values.reduce(BytePair(), +)
        return NetIOCounters(bytesIn: total.incoming, bytesOut: total.outgoing)
    }

    private func linkCounters() -> [String: BytePair]? {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let base = ifap else { return nil }
        defer { freeifaddrs(base) }

        var result = [String: BytePair]()

        var cursor: UnsafeMutablePointer<ifaddrs>? = base
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }

            // Skip loopback interfaces.
            guard (ifa.pointee.ifa_flags & UInt32(IFF_LOOPBACK)) == 0 else { continue }

            // AF_LINK addresses carry the interface data struct (if_data) in ifa_data.
            guard ifa.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) else { continue }

            guard let dataPtr = ifa.pointee.ifa_data else { continue }
            let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
            result[String(cString: ifa.pointee.ifa_name)] = BytePair(incoming: UInt64(ifData.ifi_ibytes), outgoing: UInt64(ifData.ifi_obytes))
        }

        return result
    }

    /// Returns the primary network interface name and its IPv4 address,
    /// or nil when the machine is offline or the dynamic store is unavailable.
    public func info() -> NetworkInfo? {
        guard let store = SCDynamicStoreCreate(nil, "osprey" as CFString, nil, nil) else {
            return nil
        }


        guard
            let raw = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString),
            let dict = raw as? [String: Any],
            let iface = dict["PrimaryInterface"] as? String
        else {
            return nil
        }

        let ip = ipv4Address(for: iface)
        return NetworkInfo(interfaceName: iface, localIP: ip)
    }

    // MARK: - Private helpers

    /// Finds the IPv4 address of the named interface via a second getifaddrs pass.
    private func ipv4Address(for name: String) -> String? {
        var ifap: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifap) == 0, let base = ifap else { return nil }
        defer { freeifaddrs(base) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = base
        while let ifa = cursor {
            defer { cursor = ifa.pointee.ifa_next }

            guard
                String(cString: ifa.pointee.ifa_name) == name,
                ifa.pointee.ifa_addr?.pointee.sa_family == UInt8(AF_INET),
                let addrPtr = ifa.pointee.ifa_addr
            else { continue }

            var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            return addrPtr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { sinPtr in
                var addr = sinPtr.pointee.sin_addr
                guard let cstr = inet_ntop(AF_INET, &addr, &buf, socklen_t(INET_ADDRSTRLEN)) else {
                    return nil
                }
                return String(cString: cstr)
            }
        }
        return nil
    }
}

struct InterfaceDetails: Identifiable {
    let id: String
    var active: Bool
    var addresses: [String] = []
    var displayName: String?
    var symbol = "network"
}

extension NetworkCollector {
    /// NET_RT_IFLIST2 supplies 64-bit counters even on very busy interfaces.
    func interfaceCounters() -> [String: BytePair]? {
        if let useLinkCounters { return useLinkCounters ? linkCounters() : routeCounters() }
        // Keep the same counter width for the lifetime of this collector.
        let counters = routeCounters()
        useLinkCounters = counters == nil
        return counters ?? linkCounters()
    }

    private func routeCounters() -> [String: BytePair]? {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return nil }
        // Resolve all interface indices in one pass instead of one lookup per interface.
        guard let names = if_nameindex() else { return nil }
        defer { if_freenameindex(names) }
        var namesByIndex = [UInt32: String]()
        var item = names
        while let name = item.pointee.if_name {
            namesByIndex[item.pointee.if_index] = String(cString: name)
            item = item.advanced(by: 1)
        }
        return buffer.withUnsafeBytes { data in
            var result = [String: BytePair]()
            var offset = 0
            while offset + 4 <= size {
                let length = Int(data.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                guard length >= 4, length <= size - offset else { return nil }
                defer { offset += length }
                guard data[offset + 3] == RTM_IFINFO2, length >= MemoryLayout<if_msghdr2>.size else { continue }
                let message = data.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                guard message.ifm_flags & IFF_LOOPBACK == 0 else { continue }
                guard let name = namesByIndex[UInt32(message.ifm_index)] else { continue }
                result[name] = BytePair(incoming: message.ifm_data.ifi_ibytes, outgoing: message.ifm_data.ifi_obytes)
            }
            return result
        }
    }

    func interfaces() -> [InterfaceDetails] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let head else { return [] }
        defer { freeifaddrs(head) }
        var rows = [String: InterfaceDetails]()
        var cursor: UnsafeMutablePointer<ifaddrs>? = head
        while let item = cursor?.pointee {
            cursor = item.ifa_next
            guard item.ifa_flags & UInt32(IFF_LOOPBACK) == 0, let addr = item.ifa_addr else { continue }
            let name = String(cString: item.ifa_name)
            let up = item.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING)
            if rows[name] == nil { rows[name] = InterfaceDetails(id: name, active: up) }
            guard [AF_INET, AF_INET6].contains(Int32(addr.pointee.sa_family)) else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                rows[name]?.addresses.append(String(cString: host))
            }
        }
        for iface in SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] ?? [] {
            guard let name = SCNetworkInterfaceGetBSDName(iface) as String?, rows[name] != nil else { continue }
            rows[name]?.displayName = SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?
            rows[name]?.symbol = SCNetworkInterfaceGetInterfaceType(iface) == kSCNetworkInterfaceTypeIEEE80211 ? "wifi" : "network"
        }
        return rows.values.sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }
}
