import Foundation

/// Cumulative I/O byte counters since system boot (sum across all non-loopback interfaces).
public struct NetIOCounters: Equatable {
    public let bytesIn: UInt64
    public let bytesOut: UInt64

    public init(bytesIn: UInt64, bytesOut: UInt64) {
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Current download/upload rates in bytes per second.
public struct NetIORates: Equatable {
    public let download: Double
    public let upload: Double

    public init(download: Double, upload: Double) {
        self.download = download
        self.upload = upload
    }
}

/// Addresses and routing details for the primary network service.
public struct NetworkInfo: Equatable {
    public let interfaceName: String
    public let localIP: String?

    public let interfaceLabel: String
    public let router: String?
    public let subnetMask: String?
    public let wifiIP: String?
    public let wifiName: String?
    public let wifiRate: Int?

    public init(interfaceName: String, localIP: String?, interfaceLabel: String? = nil,
                router: String? = nil, subnetMask: String? = nil, wifiIP: String? = nil, wifiName: String? = nil, wifiRate: Int? = nil) {
        self.interfaceName = interfaceName
        self.localIP = localIP
        self.interfaceLabel = interfaceLabel ?? interfaceName
        self.router = router
        self.subnetMask = subnetMask
        self.wifiName = wifiName
        self.wifiIP = wifiIP
        self.wifiRate = wifiRate
    }

    static func addressText(_ address: String?, masked: Bool) -> String {
        guard let address else { return "Unavailable" }
        return masked ? "Hidden" : address
    }
}
