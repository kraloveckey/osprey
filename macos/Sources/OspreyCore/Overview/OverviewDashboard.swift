import SwiftUI

struct OverviewDashboard: View {
    let store: MetricsStore
    let select: (OverviewResource) -> Void
    @State private var gpuSamples: [GraphicsSample] = []
    @State private var gpuHistory = History()
    @State private var trackedGPU: UInt64?

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 10) {
            card(.cpu, store.cpu.map { Fmt.percent($0.totalUsage) }, history: store.cpuHistory.values)
            card(.memory, store.memory.map { Fmt.percent($0.usedFraction) }, history: store.memoryHistory.values)
            let gpu = gpuSamples.first
            card(.gpu, gpu?.utilization.map(Fmt.percent), history: gpuHistory.values, subtitle: gpu?.name)
            card(.power, store.power.map { Fmt.percent($0.levelFraction) }, history: store.powerHistory.values,
                 subtitle: store.power.map { $0.isACConnected ? "AC connected" : "On battery" })
            card(.network, store.netRates.map { "↓ " + Fmt.rate($0.download) }, history: store.netInHistory.values,
                 subtitle: store.netRates.map { "↑ " + Fmt.rate($0.upload) }, secondaryHistory: store.netOutHistory.values)
            card(.disk, store.diskIO.map { "R " + Fmt.rate($0.read) }, history: store.diskReadHistory.values,
                 subtitle: store.diskIO.map { "W " + Fmt.rate($0.write) }, secondaryHistory: store.diskWriteHistory.values)
            card(.processes, store.topProcesses.first.map { Fmt.percent($0.cpuFraction) }, history: [],
                 subtitle: store.topProcesses.first?.name)
            card(.thermals, store.cpuTemperature.map { String(format: "%.1f °C", $0) } ?? store.thermalState.displayName,
                 history: store.thermalHistory.compactMap(\.cpu),
                 subtitle: store.cpuTemperature == nil ? "System thermal state" : store.thermalState.displayName)
        }.task {
            while !Task.isCancelled {
                let rows = await Task.detached(priority: .utility) { GraphicsCollector.sample(includeClients: false) }.value
                guard !Task.isCancelled else { return }
                gpuSamples = rows
                if trackedGPU != rows.first?.id { gpuHistory = History(); trackedGPU = rows.first?.id }
                if let active = rows.first?.utilization { gpuHistory.push(active) }
                try? await Task.sleep(for: .seconds(max(2, store.effectiveRefreshInterval())))
            }
        }
    }

    private func card(_ resource: OverviewResource, _ number: String?, history: [Double],
                      subtitle: String? = nil, secondaryHistory: [Double] = []) -> some View {
        Button { select(resource) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(resource.rawValue).font(.headline)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2)
                }.foregroundStyle(resource.tint)
                Text(number ?? "–").font(.title3.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                if !history.isEmpty {
                    SparklineView(values: history, color: resource.tint)
                }
                if !secondaryHistory.isEmpty {
                    SparklineView(values: secondaryHistory, color: resource == .network ? .red : .yellow)
                }
            }.padding(12).frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                .background(resource.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .contextMenu { Button("Open \(resource.rawValue) overview") { select(resource) } }
    }
}
