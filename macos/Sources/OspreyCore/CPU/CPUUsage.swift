/// Pure math: CPU usage computed from tick deltas between two samples.
/// If the core count differs between samples, extra cores are silently dropped (zip).
public enum CPUUsage {
    public static func perCore(previous: CPUSample, current: CPUSample) -> [Double] {
        zip(previous.cores, current.cores).map { prev, cur in
            let delta = cur.delta(since: prev)
            return delta.total > 0 ? Double(delta.busy) / Double(delta.total) : 0
        }
    }

    /// Aggregate weighted by ticks across all cores (rather than a per-core mean –
    /// more stable when deltas are uneven between samples).
    public static func total(previous: CPUSample, current: CPUSample) -> Double {
        var busy: UInt64 = 0
        var all: UInt64 = 0
        for (prev, cur) in zip(previous.cores, current.cores) {
            let delta = cur.delta(since: prev)
            busy += delta.busy
            all += delta.total
        }
        guard all > 0 else { return 0 }
        return min(1.0, Double(busy) / Double(all))
    }

    public static func topCores(_ usages: [Double], count: Int) -> [CoreUsage] {
        usages.enumerated()
            // on equal usage – stable order by core index (prevents UI flickering)
            .sorted { $0.element != $1.element ? $0.element > $1.element : $0.offset < $1.offset }
            .prefix(count)
            .map { CoreUsage(index: $0.offset, usage: $0.element) }
    }

    public static func snapshot(
        previous: CPUSample,
        current: CPUSample,
        loadAverage: [Double],
        topCount: Int = 3
    ) -> CPUSnapshot {
        var usages = [Double]()
        usages.reserveCapacity(min(previous.cores.count, current.cores.count))
        var user: UInt64 = 0
        var system: UInt64 = 0
        var ticks: UInt64 = 0
        for (prev, cur) in zip(previous.cores, current.cores) {
            let delta = cur.delta(since: prev)
            usages.append(delta.total > 0 ? Double(delta.busy) / Double(delta.total) : 0)
            user += delta.user + delta.nice
            system += delta.system
            ticks += delta.total
        }
        var snapshot = CPUSnapshot(
            totalUsage: ticks > 0 ? Double(user + system) / Double(ticks) : 0,
            topCores: topCores(usages, count: topCount),
            loadAverage: loadAverage,
            coreCount: usages.count
        )
        snapshot.userFraction = ticks > 0 ? Double(user) / Double(ticks) : 0
        snapshot.systemFraction = ticks > 0 ? Double(system) / Double(ticks) : 0
        snapshot.perCore = usages
        return snapshot
    }
}
