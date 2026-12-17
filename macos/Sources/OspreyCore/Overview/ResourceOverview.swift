import SwiftUI

public enum OverviewResource: String, CaseIterable {
    case overview = "Overview", cpu = "CPU", disk = "Disk", gpu = "GPU", memory = "Memory", network = "Network", power = "Power", processes = "Processes", thermals = "Thermals"

    var tint: Color {
        switch self {
        case .cpu: .blue
        case .memory: .green
        case .gpu: .purple
        case .network: .orange
        case .disk: .cyan
        case .overview: .teal
        case .power: .mint
        case .processes: .indigo
        case .thermals: .pink
        }
    }
}

struct ThermalPanelHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

public struct ResourceOverview: View {
    let store: MetricsStore
    @State private var resource: OverviewResource

    @State private var pending: ProcessTarget?
    @State private var feedback: String?
    private let onClose: (() -> Void)?

    public init(store: MetricsStore, initial: OverviewResource = .overview, onClose: (() -> Void)? = nil) {
        self.onClose = onClose
        self.store = store
        _resource = State(initialValue: initial)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                RoundedRectangle(cornerRadius: 2).fill(resource.tint).frame(width: 4, height: 22)
                Text(resource == .overview ? "System Overview" : resource.rawValue + " Overview").font(.title2.weight(.bold))
                Spacer()
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark.circle.fill").font(.title3) }
                        .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel("Close overview")
                }
            }.padding(.horizontal, 18).padding(.top, 14).background(thermalHeightProbe)
            VStack(spacing: 5) {
                tabButton(.overview)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 4), spacing: 5) {
                    ForEach(OverviewResource.allCases.dropFirst(), id: \.self) { tab in tabButton(tab) }
                }
            }
                .padding(.horizontal, 18).padding(.vertical, 8).background(thermalHeightProbe)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch resource {
                    case .overview: OverviewDashboard(store: store) { resource = $0 }
                    case .thermals: thermals
                    case .power: power
                    case .processes: processes
                    case .cpu: cpu
                    case .memory: memory
                    case .gpu: GraphicsOverview(temperature: store.gpuTemperature, interval: store.effectiveRefreshInterval())
                    case .network: network
                    case .disk: disk
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(18).background(thermalHeightProbe)
            }.id(resource)
            if let target = pending {
                VStack(alignment: .leading, spacing: 7) {
                    Text("Quit \(target.name) (PID \(String(target.pid)))?").bold().lineLimit(2)
                    Text("Force Quit can discard unsaved work.").font(.caption).foregroundStyle(.secondary)
                    HStack {
                        Button("Cancel") { pending = nil }
                        Spacer()
                        Button("Quit") { signal(target, force: false) }
                        Button("Force Quit", role: .destructive) { signal(target, force: true) }
                    }
                }.padding(12).background(.regularMaterial)
            } else if let feedback {
                HStack {
                    Text(feedback).font(.callout).textSelection(.enabled)
                    Spacer()
                    Button { self.feedback = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }.padding(10)
            }
        }.font(.body).foregroundStyle(.primary).tint(resource.tint)
        .background(Color(nsColor: .windowBackgroundColor))
        .onChange(of: resource) { _, _ in pending = nil; feedback = nil }
    }

    @ViewBuilder private var thermalHeightProbe: some View {
        if onClose != nil && resource == .thermals {
            GeometryReader { geometry in
                Color.clear.preference(key: ThermalPanelHeight.self, value: geometry.size.height)
            }
        }
    }

    private func tabButton(_ tab: OverviewResource) -> some View {
        Button { resource = tab } label: {
            Text(tab.rawValue).font(.callout.weight(tab == resource ? .bold : .regular))
                .frame(maxWidth: .infinity).padding(.vertical, 4)
                .background(tab == resource ? tab.tint.opacity(0.22) : Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(tab == resource ? tab.tint.opacity(0.7) : Color.secondary.opacity(0.36)))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(tab == resource ? .isSelected : [])
    }

    private var thermals: some View {
        ThermalOverview(readings: store.thermalHistory, state: store.thermalState, hasBattery: store.power != nil)
    }

    @ViewBuilder private var cpu: some View {
        if let cpu = store.cpu {
            OverviewCard(store.systemInfo?.chip ?? "Processor") {
                HStack(alignment: .center) {
                    OverviewGauge("Temperature", store.cpuTemperature.map { String(format: "%.0f°", $0) },
                                  fraction: store.cpuTemperature.map { $0 / 100 }, tint: .orange)
                    Spacer()
                    OverviewGauge("Active", Fmt.percent(cpu.totalUsage), fraction: cpu.totalUsage, tint: .blue,
                                  first: cpu.systemFraction, large: true)
                    Spacer()
                    OverviewGauge("Nominal GHz", nominalCPUFrequency.map { String(format: "%.2f", Double($0) / 1e9) },
                                  fraction: nil, tint: .blue)
                }.padding(.vertical, 7)
                Divider()
                value("System", Fmt.percent(cpu.systemFraction), dot: .red)
                value("User", Fmt.percent(cpu.userFraction), dot: .blue)
                value("Idle", Fmt.percent(1 - cpu.totalUsage), dot: .gray)
            }
            OverviewCard("System") {
                value("Logical cores", String(cpu.coreCount))
                ForEach(cpuGroups, id: \.name) { group in
                    value(group.name + " cores", String(group.count))
                }
                if let info = store.systemInfo { value("Uptime", SystemInfoSnapshot.formatUptime(info.uptime)) }
                ForEach(Array(zip([1, 5, 15], cpu.loadAverage)), id: \.0) { minutes, load in
                    value("Load · \(minutes) min", String(format: "%.2f", load))
                }
            }
            cpuProcesses
            OverviewCard("Per-core activity") {
                LazyVGrid(columns: [.init(.adaptive(minimum: 95), spacing: 16)], spacing: 12) {
                    ForEach(cpu.perCore.indices, id: \.self) { index in
                        VStack(alignment: .leading, spacing: 4) {
                            value("Core \(index + 1)", Fmt.percent(cpu.perCore[index])).font(.caption)
                            ProgressView(value: cpu.perCore[index])
                        }
                    }
                }
            }
        } else { unavailable }
    }

    @ViewBuilder private var memory: some View {
        if let mem = store.memory {
            OverviewCard("Physical memory") {
                HStack(spacing: 25) {
                    OverviewGauge("Used", Fmt.percent(mem.usedFraction), fraction: mem.usedFraction, tint: .green, large: true)
                    VStack(spacing: 9) {
                        value("Used", Fmt.storageSize(mem.used), dot: .green)
                        value("Free", Fmt.storageSize(mem.free), dot: .gray)
                        value("Total", Fmt.storageSize(mem.total))
                    }
                }.padding(.vertical, 6)
                Divider()
                ForEach([("Active pages", mem.appMemory), ("Cached", mem.cached), ("Wired", mem.wired), ("Compressed", mem.compressed)], id: \.0) { entry in
                    value(entry.0, Fmt.storageSize(entry.1) + "  ·  " + Fmt.percent(Double(entry.1) / Double(max(mem.total, 1))), dot: .green)
                }
            }
            OverviewCard("Pressure and swap") {
                HStack {
                    Text("Memory pressure").foregroundStyle(.secondary)
                    Spacer()
                    let level = store.memoryPressure.flatMap(MemoryPressureLevel.init(rawValue:))
                    let color = level?.color ?? .gray
                    Text(level?.label ?? "Unavailable")
                        .font(.callout.bold()).foregroundStyle(color).padding(.horizontal, 10).padding(.vertical, 3)
                        .background(color.opacity(0.14), in: Capsule())
                }
                if store.memoryPressure == 2 || store.memoryPressure == 4 {
                    Text("Memory pressure is elevated. Quitting an unused app can free memory.").font(.caption).foregroundStyle(.secondary)
                }
                if let swap = store.advisory, swap.swapAvailable {
                    value("Swap used", Fmt.storageSize(swap.swapUsedBytes))
                    value("Swap free", Fmt.storageSize(swap.swapTotalBytes - min(swap.swapUsedBytes, swap.swapTotalBytes)))
                    value("Swap total", Fmt.storageSize(swap.swapTotalBytes))
                    ProgressView(value: Double(swap.swapUsedBytes) / Double(max(swap.swapTotalBytes, 1)))
                } else { value("Swap", "Unavailable") }
            }
            memoryProcesses
        } else { unavailable }
    }

    private var cpuProcesses: some View {
        OverviewCard("Top processes by CPU") {
            if store.topProcesses.isEmpty { unavailable }
            ForEach(store.topProcesses.prefix(8), id: \.pid) { p in
                ProcessLine(name: p.name, pid: p.pid, detail: Fmt.storageSize(p.memoryBytes),
                            amount: Fmt.percent(p.cpuFraction), tint: .blue, onQuit: action(p.pid, p.name, p.startTime))
            }
        }
    }

    private var memoryProcesses: some View {
        OverviewCard("Top processes by memory") {
            if store.memoryProcesses.isEmpty { unavailable }
            ForEach(store.memoryProcesses, id: \.pid) { p in
                let cpu = store.memoryProcessCPU[p.pid]
                let detail = "PID \(String(p.pid))" + (cpu.map { "  ·  CPU " + Fmt.percent($0) } ?? "")
                ProcessLine(name: p.name, pid: p.pid, detail: detail, amount: Fmt.storageSize(p.memoryBytes), tint: .green,
                            onQuit: action(p.pid, p.name, p.startTime))
            }
        }
    }

    private func action(_ pid: Int32, _ name: String, _ startTime: UInt64) -> (() -> Void)? {
        let target = ProcessTarget(pid: pid, name: name, startTime: startTime)
        guard target.canSignal else { return nil }
        return { feedback = nil; pending = target }
    }

    private func signal(_ target: ProcessTarget, force: Bool) {
        pending = nil
        do {
            try target.terminate(force: force)
            feedback = "\(force ? "Force Quit" : "Quit") sent to \(target.name)."
            store.refreshProcesses()
        } catch { feedback = "\(target.name): \(error.localizedDescription)" }
    }

    private var processes: some View {
        VStack(alignment: .leading, spacing: 18) {
            cpuProcesses
            memoryProcesses
        }
    }

    @ViewBuilder private var power: some View {
        if let power = store.power {
            OverviewCard("Battery and power") {
                HStack(spacing: 18) {
                    OverviewGauge("Charge", Fmt.percent(power.levelFraction), fraction: power.levelFraction, tint: .mint, large: true)
                    VStack(spacing: 8) {
                        value("Power source", power.isACConnected ? "AC adapter" : "Battery")
                        value("Charging", power.isCharging ? "Yes" : "No")
                        if let watts = power.reportedAdapterWatts, watts > 0 { value("Adapter rating", "\(watts) W") }
                    }
                }
                Divider()
                if let health = power.healthFraction { value("Battery health", Fmt.percent(health)) }
                if let cycles = power.cycleCount { value("Cycle count", String(cycles)) }
                if let temp = power.temperatureCelsius { value("Temperature", String(format: "%.1f °C", temp)) }
                if let time = power.timeRemainingMinutes, time > 0 {
                    value(power.isCharging ? "Estimated time to full" : "Estimated time remaining", BatteryMath.formatMinutes(time))
                }
                value("Low Power Mode", power.isLowPowerMode ? "On" : "Off")
            }
            OverviewCard("Battery measurements") {
                if let mv = power.voltageMillivolts { value("Voltage", String(format: "%.2f V", Double(mv) / 1000)) }
                if let ma = power.amperageMilliamp { value("Current", "\(ma.formatted()) mA") }
                if let watts = power.systemWatts { value("Battery power flow", String(format: "%+.2f W", watts)) }
                if let capacity = power.remainingCapacityMAh { value("Remaining capacity", "\(capacity.formatted()) mAh") }
                if let capacity = power.fullCapacityMAh { value("Full charge capacity", "\(capacity.formatted()) mAh") }
                if let capacity = power.designCapacityMAh { value("Design capacity", "\(capacity.formatted()) mAh") }
                if power.voltageMillivolts == nil && power.amperageMilliamp == nil && power.remainingCapacityMAh == nil
                    && power.fullCapacityMAh == nil && power.designCapacityMAh == nil { unavailable }
            }
        } else { Text("Battery telemetry unavailable on this Mac.").foregroundStyle(.secondary) }
    }

    private var network: some View {
        VStack(alignment: .leading, spacing: 18) {
            transfers(store.networkSession, incoming: "Download", outgoing: "Upload")
            OverviewCard("Network interfaces") {
                if store.interfaces.isEmpty { unavailable }
                ForEach(store.interfaces) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Image(systemName: item.symbol).foregroundStyle(.orange)
                            Text(item.displayName ?? item.id).font(.headline)
                            if item.displayName != nil { Text(item.id).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            Text(item.active ? "Active" : "Down").font(.caption.bold()).foregroundStyle(item.active ? Color.orange : .secondary)
                        }
                        ForEach(item.addresses, id: \.self) { Text(($0.contains(":") ? "IPv6  ·  " : "IPv4  ·  ") + $0).font(.caption).foregroundStyle(.secondary) }
                        if let stats = store.networkSession.devices[item.id] {
                            value("↓ " + speed(stats.incomingRate), "↑ " + speed(stats.outgoingRate))
                            Text("Session  ↓ \(Fmt.storageSize(stats.total.incoming))   ↑ \(Fmt.storageSize(stats.total.outgoing))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if item.id != store.interfaces.last?.id { Divider() }
                }
            }
        }
    }

    private var disk: some View {
        VStack(alignment: .leading, spacing: 18) {
            transfers(store.diskSession, incoming: "Read", outgoing: "Write")
            OverviewCard("Recent disk activity") {
                if store.diskReadHistory.values.count > 1 {
                    value("Read", store.diskIO.map { speed($0.read) } ?? "–", dot: .cyan)
                    SparklineView(values: store.diskReadHistory.values, color: .cyan)
                    value("Write", store.diskIO.map { speed($0.write) } ?? "–", dot: .yellow)
                    SparklineView(values: store.diskWriteHistory.values, color: .yellow)
                } else { Text("Waiting for I/O samples…").foregroundStyle(.secondary) }
            }
            OverviewCard("Mounted volumes") {
                if store.volumes.isEmpty { unavailable }
                ForEach(store.volumes) { volume in
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Image(systemName: "internaldrive.fill").foregroundStyle(.cyan)
                            Text(volume.name).font(.headline)
                            Spacer()
                            Text(volume.id == "/" ? "System · " + volume.usage.fileSystem : volume.usage.fileSystem).font(.caption.bold()).foregroundStyle(.secondary)
                        }
                        Text(volume.id).font(.caption).foregroundStyle(.secondary)
                        ProgressView(value: volume.usage.usedFraction)
                        value("Used", Fmt.storageSize(volume.usage.used))
                        value("Available", Fmt.storageSize(volume.usage.free))
                        value("Capacity", Fmt.storageSize(volume.usage.total))
                    }
                    if volume.id != store.volumes.last?.id { Divider() }
                }
            }
        }
    }

    private func transfers(_ session: TransferSession, incoming: String, outgoing: String) -> some View {
        let stats = session.stats
        return HStack(alignment: .top, spacing: 12) {
            transferColumn(incoming, rate: session.hasRates ? stats.incomingRate : nil, peak: stats.incomingPeak,
                           bytes: stats.total.incoming, duration: stats.duration, color: resource.tint)
            transferColumn(outgoing, rate: session.hasRates ? stats.outgoingRate : nil, peak: stats.outgoingPeak,
                           bytes: stats.total.outgoing, duration: stats.duration, color: resource == .disk ? .yellow : .red)
        }
    }

    private func transferColumn(_ label: String, rate: Double?, peak: Double, bytes: UInt64, duration: Double, color: Color) -> some View {
        OverviewCard(label) {
            Text(rate.map(speed) ?? "–").font(.title.bold().monospacedDigit()).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
            value("Peak", duration > 0 ? speed(peak) : "–")
            value("Average", duration > 0 ? speed(Double(bytes) / duration) : "–")
            Divider()
            value("Session", duration > 0 ? Fmt.storageSize(bytes) : "–")
        }
    }

    private func speed(_ rate: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file) + "/s"
    }

    private var unavailable: some View { Text("No sample available").foregroundStyle(.secondary) }
}

private let cpuGroups: [(name: String, count: Int)] = {
    guard let count = KernelValue.integer("hw.nperflevels"), (1...16).contains(count) else { return [] }
    return (0..<count).compactMap { index in
        let prefix = "hw.perflevel\(index)."
        guard let name = KernelValue.string(prefix + "name"), let cores = KernelValue.integer(prefix + "physicalcpu") else { return nil }
        return (name, cores)
    }
}()

private let nominalCPUFrequency: UInt64? = {
    var hz: UInt64 = 0
    var size = MemoryLayout.size(ofValue: hz)
    guard sysctlbyname("hw.cpufrequency", &hz, &size, nil, 0) == 0, hz > 0 else { return nil }
    return hz
}()

private func value(_ label: String, _ number: String, dot: Color? = nil) -> some View {
    HStack {
        if let dot { Circle().fill(dot).frame(width: 7, height: 7) }
        Text(label).foregroundStyle(.secondary)
        Spacer(minLength: 6)
        Text(number).monospacedDigit().multilineTextAlignment(.trailing)
    }
}

struct OverviewCard<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline)
            content
        }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.76), in: RoundedRectangle(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.08)) }
    }
}

private struct ProcessLine: View {
    let name: String
    let pid: Int32
    let detail: String
    let amount: String
    let tint: Color
    var onQuit: (() -> Void)? = nil
    @State private var icon: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon { Image(nsImage: icon).resizable() }
                else { Image(systemName: "app.dashed").foregroundStyle(tint) }
            }.frame(width: 23, height: 23)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(amount).foregroundStyle(tint).fontWeight(.semibold).monospacedDigit()
            if let onQuit {
                Button(action: onQuit) { Image(systemName: "xmark.circle") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Quit \(name)…")
                    .accessibilityLabel("Quit \(name)")
            }
        }.task(id: pid) { icon = NSRunningApplication(processIdentifier: pid)?.icon }
    }
}

private struct OverviewGauge: View {
    let title: String
    let number: String?
    let fraction: Double?
    let tint: Color
    let first: Double
    let large: Bool
    init(_ title: String, _ number: String?, fraction: Double?, tint: Color, first: Double = 0, large: Bool = false) {
        self.title = title
        self.number = number
        self.fraction = fraction
        self.tint = tint
        self.first = first
        self.large = large
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().stroke(tint.opacity(0.14), lineWidth: large ? 9 : 6)
                if let fraction, fraction > 0 {
                    Circle().trim(from: 0, to: min(1, fraction))
                        .stroke(tint, style: StrokeStyle(lineWidth: large ? 9 : 6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                if first > 0 {
                    Circle().trim(from: 0, to: min(1, first)).stroke(.red, lineWidth: 9).rotationEffect(.degrees(-90))
                }
                Text(number ?? "–").font(.system(size: large ? 23 : 16, weight: .bold, design: .rounded))
                    .monospacedDigit().foregroundStyle(large ? Color.primary : tint)
            }.frame(width: large ? 94 : 65, height: large ? 94 : 65)
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }.accessibilityElement(children: .combine)
    }
}

private struct GraphicsOverview: View {
    let temperature: Double?
    let interval: Double
    @State private var clients: [UInt64: [GraphicsClient]] = [:]
    @State private var samples: [GraphicsSample] = []
    @State private var averages: [UInt64: (sum: Double, count: Int)] = [:]
    @State private var updated: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if samples.isEmpty { Text(updated == nil ? "Reading graphics counters…" : "No graphics device available").foregroundStyle(.secondary) }
            ForEach(samples) { gpu in
                OverviewCard(gpu.name) {
                    HStack {
                        OverviewGauge("Renderer", gpu.renderer.map(Fmt.percent), fraction: gpu.renderer, tint: .purple)
                        Spacer()
                        OverviewGauge("Active", gpu.utilization.map(Fmt.percent), fraction: gpu.utilization, tint: .purple, large: true)
                        Spacer()
                        OverviewGauge("Tiler", gpu.tiler.map(Fmt.percent), fraction: gpu.tiler, tint: .purple)
                    }.padding(.vertical, 7)
                }
                OverviewCard("Engine utilization") {
                    value("Renderer", gpu.renderer.map(Fmt.percent) ?? "Unavailable")
                    value("Tiler", gpu.tiler.map(Fmt.percent) ?? "Unavailable")
                    value("Status", gpu.utilization.map { $0 > 0 ? "Active" : "Idle" } ?? "Unavailable")
                    value("Compute", gpu.compute.map(Fmt.percent) ?? "Unavailable")
                    value("Video", gpu.video.map(Fmt.percent) ?? "Unavailable")
                    if let other = gpu.other { value("Other", Fmt.percent(other)) }
                    if let temperature, gpu.name.hasPrefix("Apple"), samples.count == 1 {
                        value("Temperature", String(format: "%.1f °C", temperature))
                    }
                    if let cores = gpu.cores { value("GPU cores", String(cores)) }
                    if let avg = averages[gpu.id] { value("Average while open", Fmt.percent(avg.sum / Double(avg.count))) }
                    if let updated { value("Last sample", updated.formatted(date: .omitted, time: .standard)) }
                }
                OverviewCard("GPU client connections") {
                    let rows = clients[gpu.id] ?? []
                    if rows.isEmpty { Text("No client data available").foregroundStyle(.secondary) }
                    ForEach(rows) { client in
                        ProcessLine(name: client.name, pid: client.id, detail: "PID " + String(client.id), amount: String(client.connections), tint: .purple)
                    }
                }
            }
        }.task {
            var nextClients = Date.distantPast
            while !Task.isCancelled {
                let includeClients = Date() >= nextClients
                let snapshot = await Task.detached(priority: .utility) { GraphicsCollector.sample(includeClients: includeClients) }.value
                guard !Task.isCancelled else { return }
                if includeClients {
                    clients = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.id, $0.clients) })
                    nextClients = Date(timeIntervalSinceNow: 10)
                }
                samples = snapshot
                for gpu in samples {
                    if let fraction = gpu.utilization {
                        let old = averages[gpu.id] ?? (0, 0)
                        averages[gpu.id] = (old.sum + fraction, old.count + 1)
                    }
                }
                updated = Date()
                try? await Task.sleep(for: .seconds(max(1, interval)))
            }
        }
    }
}

enum MemoryPressureLevel: Int {
    case normal = 1, warning = 2, critical = 4

    var label: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

    var color: Color {
        switch self {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}
