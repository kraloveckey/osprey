import CoreWLAN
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

    public func info() -> NetworkInfo? {
        info(interfaces: interfaces())
    }

    func info(interfaces: [InterfaceDetails]) -> NetworkInfo? {
        guard let store = SCDynamicStoreCreate(nil, "osprey" as CFString, nil, nil) else { return nil }
        func state(_ key: String) -> [String: Any] {
            SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any] ?? [:]
        }
        for family in ["IPv4", "IPv6"] {
            let global = state("State:/Network/Global/" + family)
            guard let name = global["PrimaryInterface"] as? String else { continue }
            let service = (global["PrimaryService"] as? String).map { state("State:/Network/Service/\($0)/\(family)") } ?? [:]
            let wifi = Self.wifiInterface(for: name, in: interfaces)
            let radio = wifi.flatMap { CWWiFiClient.shared().interface(withName: $0.id) }
            let linkQuality = wifi.flatMap { state("State:/Network/Interface/\($0.id)/LinkQuality")["LinkQuality"] as? Int }
            let rate = wifi?.id == name ? radio?.transmitRate() : nil
            return Self.routeInfo(name: name, ipv4: family == "IPv4", global: global, service: service,
                                  interfaces: interfaces, wifiName: radio?.ssid(), wifiRate: rate.flatMap { $0 > 0 ? Int($0) : nil },
                                  wifiRSSI: radio?.rssiValue(), wifiLinkQuality: linkQuality)
        }
        return nil
    }

    private static func wifiInterface(for route: String, in interfaces: [InterfaceDetails]) -> InterfaceDetails? {
        interfaces.first { $0.id == route && $0.active && $0.symbol == "wifi" }
            ?? interfaces.first { $0.active && $0.symbol == "wifi" && !$0.addresses.isEmpty }
    }

    static func routeInfo(name: String, ipv4: Bool, global: [String: Any], service: [String: Any],
                          interfaces: [InterfaceDetails], wifiName: String? = nil, wifiRate: Int? = nil,
                          wifiRSSI: Int? = nil, wifiLinkQuality: Int? = nil) -> NetworkInfo {
        let device = interfaces.first { $0.id == name }
        let config = service["InterfaceName"] as? String == name ? service : [:]
        let addresses = config["Addresses"] as? [String] ?? []
        let address = addresses.first ?? device?.addresses.first { ipv4 ? !$0.contains(":") : $0.contains(":") }
        let wifi = wifiInterface(for: name, in: interfaces).flatMap { $0.id != name ? $0 : nil }
        let wifiIP = wifi?.addresses.first { !$0.contains(":") } ?? wifi?.addresses.first
        let label = device?.symbol == "wifi" ? "Wi-Fi" : device?.displayName
        return NetworkInfo(interfaceName: name, localIP: address,
                           interfaceLabel: label.flatMap { $0 == name ? nil : "\($0) · \(name)" },
                           router: global["Router"] as? String ?? config["Router"] as? String,
                           subnetMask: (config["SubnetMasks"] as? [String])?.first,
                           wifiIP: wifiIP, wifiName: wifiName, wifiRate: wifiRate,
                           macAddress: device?.macAddress, wifiRSSI: wifiRSSI, wifiLinkQuality: wifiLinkQuality)
    }
}

struct InterfaceDetails: Identifiable {
    let id: String
    var active: Bool
    var addresses: [String] = []
    var displayName: String?
    var symbol = "network"
    var macAddress: String?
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

    // sockaddr_dl stores the current link address immediately after the interface name.
    static func macAddress(from bytes: UnsafeRawBufferPointer) -> String? {
        guard let data = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data), bytes.count >= data else { return nil }
        var header = sockaddr_dl()
        withUnsafeMutableBytes(of: &header) { $0.copyMemory(from: UnsafeRawBufferPointer(rebasing: bytes.prefix(data))) }
        guard header.sdl_family == UInt8(AF_LINK), header.sdl_alen == 6 else { return nil }
        let start = data + Int(header.sdl_nlen)
        guard start + 6 <= bytes.count else { return nil }
        let address = bytes[start..<start + 6]
        guard address.contains(where: { $0 != 0 }), !address.elementsEqual([2, 0, 0, 0, 0, 0]) else { return nil }
        return address.map { String(format: "%02x", $0) }.joined(separator: ":")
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
            if addr.pointee.sa_family == UInt8(AF_LINK) {
                rows[name]?.macAddress = Self.macAddress(from: UnsafeRawBufferPointer(start: addr, count: Int(addr.pointee.sa_len)))
                continue
            }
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
