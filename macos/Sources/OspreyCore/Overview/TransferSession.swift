import Foundation

/// Read/write or receive/transmit counters, in bytes.
struct BytePair: Equatable {
    var incoming: UInt64 = 0
    var outgoing: UInt64 = 0

    func delta(since previous: Self) -> Self {
        Self(incoming: incoming >= previous.incoming ? incoming - previous.incoming : 0,
             outgoing: outgoing >= previous.outgoing ? outgoing - previous.outgoing : 0)
    }

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(incoming: lhs.incoming + rhs.incoming, outgoing: lhs.outgoing + rhs.outgoing)
    }
}

struct TransferStats {
    var total = BytePair()
    var incomingRate = 0.0
    var outgoingRate = 0.0
    var incomingPeak = 0.0
    var outgoingPeak = 0.0
    var duration = 0.0

    mutating func record(_ bytes: BytePair, interval: Double) {
        total = total + bytes
        duration += interval
        incomingRate = Double(bytes.incoming) / interval
        outgoingRate = Double(bytes.outgoing) / interval
        incomingPeak = max(incomingPeak, incomingRate)
        outgoingPeak = max(outgoingPeak, outgoingRate)
    }
}

/// Difference each device independently so attaching a busy interface or disk
/// cannot add its lifetime counters to the current session.
struct TransferSession {
    private var baseline: [String: BytePair] = [:]
    private var lastTime: TimeInterval?
    private(set) var devices: [String: TransferStats] = [:]
    private(set) var stats = TransferStats()
    private(set) var hasRates = false

    mutating func record(_ sample: [String: BytePair]?, at now: TimeInterval) {
        defer { baseline = sample ?? [:]; lastTime = sample == nil ? nil : now }
        hasRates = false
        guard let sample else { devices = [:]; return }
        for key in baseline.keys where sample[key] == nil { devices.removeValue(forKey: key) }
        guard let lastTime, now > lastTime else { return }
        let interval = now - lastTime
        var sum = BytePair()
        for (key, current) in sample {
            guard let previous = baseline[key] else { continue }
            let delta = current.delta(since: previous)
            devices[key, default: TransferStats()].record(delta, interval: interval)
            sum = sum + delta
        }
        stats.record(sum, interval: interval)
        hasRates = true
    }
}
