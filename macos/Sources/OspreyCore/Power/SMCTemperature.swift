import Foundation
import IOKit

/// Reads the SoC (CPU) temperature from AppleSMC.
///
/// Apple Silicon exposes per-core die temperatures under FourCC keys in the
/// `Tp…` family (`Tg…` is GPU, `Tm…` is memory). The specific sub-codes differ
/// every generation (M1 `Tp01/Tp05…`, M5 `Tp0X/Tp0O…`), so instead of a
/// hardcoded per-generation table this scans the SMC key list once, keeps every
/// `Tp…` sensor that reports a plausible temperature, and takes their median.
/// Intel CPU package sensors use TC0 keys and can report signed fixed-point values.
///
/// No root or entitlement is required – a read-only `AppleSMC` connection is
/// enough. Being a private API, it rules out App Store sandboxing, which does
/// not apply to this directly-distributed app.
public final class SMCTemperature {
    private var connection: io_connect_t = 0
    private var sensorKeys: [String: [UInt32]]?

    public init() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        IOServiceOpen(service, mach_task_self_, 0, &connection)
        IOObjectRelease(service)
    }

    deinit {
        if connection != 0 { IOServiceClose(connection) }
    }

    /// Median of all `Tp…` core sensors, in °C, or `nil` when unavailable.
    public func cpuTemperature() -> Double? {
        temperature(family: "Tp")
    }

    func gpuTemperature() -> Double? {
        temperature(family: "Tg")
    }

    func batteryTemperature() -> Double? {
        guard connection != 0 else { return nil }
        for name in ["TB0T", "TB1T"] {
            if let reading = readTemperatureKey(Self.fourCC(name), allowFixedPoint: true), reading > 0, reading < 100 {
                return Double(reading)
            }
        }
        return nil
    }

    private func temperature(family: String) -> Double? {
        guard connection != 0 else { return nil }
        if sensorKeys == nil { sensorKeys = discoverKeys() }
        guard let keys = sensorKeys?[family] else { return nil }

        let values = keys.compactMap { key -> Float? in
            guard let value = readTemperatureKey(key, allowFixedPoint: true), value > 0, value < 130 else { return nil }
            return value
        }
        return Self.aggregate(values)
    }

    /// A real die temperature stays around this even under sustained load;
    /// a median above it means the sensor set is unreliable, so we report `nil`.
    static let plausibleCeiling: Double = 110

    /// Robust central temperature from the collected core sensors, in °C, or `nil`.
    ///
    /// Uses the median rather than the mean so a single misreporting `Tp…`
    /// sensor – which the broad 0–130°C per-sensor filter can let through – can't
    /// drag the figure above the real die temperature. As a final guard, an
    /// implausibly hot median (`> plausibleCeiling`) is dropped as unreliable.
    static func aggregate(_ values: [Float]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        let median = sorted.count.isMultiple(of: 2)
            ? (Double(sorted[mid - 1]) + Double(sorted[mid])) / 2
            : Double(sorted[mid])
        return median <= plausibleCeiling ? median : nil
    }

    /// Discover CPU and integrated GPU sensors in a single registry scan.
    private func discoverKeys() -> [String: [UInt32]] {
        var result = [String: [UInt32]]()
        for index in 0..<keyCount() {
            let key = key(atIndex: index)
            let name = Self.fourCCString(key)
            let family = String(name.prefix(2))
            guard family == "Tp" || family == "Tg" else { continue }
            if let value = readTemperatureKey(key), value > 0, value < 130 {
                result[family, default: []].append(key)
            }
        }
        if result["Tp"] == nil {
            result["Tp"] = ["TC0P", "TC0D", "TC0E", "TC0F"].map(Self.fourCC).filter {
                readTemperatureKey($0, allowFixedPoint: true) != nil
            }
        }
        return result
    }

    // MARK: - SMC protocol

    private func call(_ input: inout SMCParamStruct, _ output: inout SMCParamStruct) -> kern_return_t {
        let size = MemoryLayout<SMCParamStruct>.stride
        var outSize = size
        return IOConnectCallStructMethod(connection, KERNEL_INDEX_SMC, &input, size, &output, &outSize)
    }

    private func keyCount() -> UInt32 {
        var input = SMCParamStruct()
        var info = SMCParamStruct()
        input.key = Self.fourCC("#KEY")
        input.data8 = CMD_READ_KEYINFO
        guard call(&input, &info) == kIOReturnSuccess else { return 0 }
        input.keyInfo.dataSize = info.keyInfo.dataSize
        input.data8 = CMD_READ_BYTES
        var output = SMCParamStruct()
        guard call(&input, &output) == kIOReturnSuccess else { return 0 }
        let b = output.bytes
        return (UInt32(b.0) << 24) | (UInt32(b.1) << 16) | (UInt32(b.2) << 8) | UInt32(b.3)
    }

    private func key(atIndex index: UInt32) -> UInt32 {
        var input = SMCParamStruct()
        var output = SMCParamStruct()
        input.data8 = CMD_READ_INDEX
        input.data32 = index
        guard call(&input, &output) == kIOReturnSuccess else { return 0 }
        return output.key
    }

    private func readTemperatureKey(_ key: UInt32, allowFixedPoint: Bool = false) -> Float? {
        var input = SMCParamStruct()
        var info = SMCParamStruct()
        input.key = key
        input.data8 = CMD_READ_KEYINFO
        guard call(&input, &info) == kIOReturnSuccess else { return nil }
        let fixed = allowFixedPoint && info.keyInfo.dataType == Self.fourCC("sp78") && info.keyInfo.dataSize == 2
        guard fixed || (info.keyInfo.dataType == Self.fourCC("flt ") && info.keyInfo.dataSize == 4) else { return nil }
        input.keyInfo = info.keyInfo
        input.data8 = CMD_READ_BYTES
        var output = SMCParamStruct()
        guard call(&input, &output) == kIOReturnSuccess else { return nil }
        let b = output.bytes
        if fixed { return Float(Int16(bitPattern: UInt16(b.0) << 8 | UInt16(b.1))) / 256 }
        return Float(bitPattern: UInt32(b.0) | UInt32(b.1) << 8 | UInt32(b.2) << 16 | UInt32(b.3) << 24)
    }

    func fanValue(_ name: String) -> Int? {
        guard connection != 0 else { return nil }
        var input = SMCParamStruct(), info = SMCParamStruct(), output = SMCParamStruct()
        input.key = Self.fourCC(name)
        input.data8 = CMD_READ_KEYINFO
        guard call(&input, &info) == kIOReturnSuccess, info.result == 0 else { return nil }
        input.keyInfo = info.keyInfo
        input.data8 = CMD_READ_BYTES
        guard call(&input, &output) == kIOReturnSuccess, output.result == 0 else { return nil }
        let b = output.bytes
        switch (Self.fourCCString(info.keyInfo.dataType), info.keyInfo.dataSize) {
        case ("ui8 ", 1): return Int(b.0)
        case ("fpe2", 2): return Int(UInt16(b.0) << 8 | UInt16(b.1)) / 4
        case ("flt ", 4):
            let value = Float(bitPattern: UInt32(b.0) | UInt32(b.1) << 8 | UInt32(b.2) << 16 | UInt32(b.3) << 24)
            return value.isFinite && (0...100_000).contains(value) ? Int(value.rounded()) : nil
        default: return nil
        }
    }

    // MARK: - FourCC helpers

    static func fourCC(_ s: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in s.utf8 { result = (result << 8) + UInt32(byte) }
        return result
    }

    static func fourCCString(_ value: UInt32) -> String {
        let bytes = [UInt8((value >> 24) & 0xff), UInt8((value >> 16) & 0xff),
                     UInt8((value >> 8) & 0xff), UInt8(value & 0xff)]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}

// MARK: - Raw SMC structs (must match the AppleSMC kernel struct layout, 80 bytes)

private let KERNEL_INDEX_SMC: UInt32 = 2
private let CMD_READ_BYTES: UInt8 = 5
private let CMD_READ_KEYINFO: UInt8 = 9
private let CMD_READ_INDEX: UInt8 = 8

private typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

private struct SMCVersion {
    var major: UInt8 = 0, minor: UInt8 = 0, build: UInt8 = 0, reserved: UInt8 = 0
    var release: UInt16 = 0
}

private struct SMCPLimitData {
    var version: UInt16 = 0, length: UInt16 = 0
    var cpuPLimit: UInt32 = 0, gpuPLimit: UInt32 = 0, memPLimit: UInt32 = 0
}

/// `dataAttributes` is followed by 3 explicit pad bytes so this matches the C
/// struct's 12-byte size; without them Swift packs it to 9 and the enclosing
/// struct drops to 76 bytes, which the kernel rejects with kIOReturnBadArgument.
private struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    var pad0: UInt8 = 0, pad1: UInt8 = 0, pad2: UInt8 = 0
}

private struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0)
}
