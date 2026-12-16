import SwiftUI

public struct StressTestsView: View {
    private var controller: StressController { store.stressController }
    private let store: MetricsStore

    public init(store: MetricsStore) { self.store = store }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Stress tests", systemImage: "waveform.path.ecg").font(.title2.bold())
            HStack {
                Text(store.systemInfo?.chip ?? "This Mac").bold()
                Spacer()
                if let cpu = store.cpu { Text("CPU " + Fmt.percent(cpu.totalUsage)) }
                if let temp = store.cpuTemperature { Text(String(format: "%.0f °C", temp)) }
            }.monospacedDigit()
            GroupBox {
                VStack(spacing: 0) {
                    ForEach(controller.targets) { target in
                        if target.id != controller.targets.first?.id { Divider() }
                        HStack(spacing: 12) {
                            Image(systemName: target.isGPU ? "square.3.layers.3d" : "cpu")
                                .foregroundStyle(Theme.header)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(target.name).font(.headline)
                                Text(target.isGPU ? (target.available ? "Metal compute" : "Metal device unavailable") : "\(target.workers) worker threads")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let status = controller.messages[target.id] {
                                Text(status).font(.caption).foregroundStyle(.secondary)
                            }
                            Button(controller.isRunning(target.id) ? "Stop" : "Run") {
                                if controller.isRunning(target.id) { controller.stop(target.id) }
                                else { controller.start(target) }
                            }.frame(minWidth: 48).disabled(!target.available)
                        }.padding(10)
                    }
                }
            }
            if !controller.results.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Session summary", systemImage: "list.clipboard").font(.headline)
                    Text(controller.sessionConclusion).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Text("Latest results").font(.headline).padding(.top, 5)
                    ForEach(controller.targets) { target in
                        if let result = controller.results[target.id], !controller.isRunning(target.id) {
                            Divider()
                            HStack {
                                Text(target.name).bold()
                                Spacer()
                                Text(result.status).foregroundStyle(result.error == nil ? Color.secondary : Color.red)
                            }
                            let units = target.isGPU ? "dispatches" : "iterations"
                            Text("\(result.seconds.formatted(.number.precision(.fractionLength(2)))) s · \(result.work.formatted()) \(units) · \(result.throughput.formatted(.number.precision(.fractionLength(0)))) \(units)/s")
                                .font(.caption.monospacedDigit()).textSelection(.enabled)
                            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 5) {
                                resultRow("Thermal state · start → finish", result.initialThermal.displayName + " → " + result.thermalState.displayName)
                                if let mean = result.samples.meanCPU, let peak = result.samples.peakCPU {
                                    resultRow("System CPU · average / peak", Fmt.percent(mean) + " / " + Fmt.percent(peak))
                                    resultRow("CPU samples", String(result.samples.count))
                                } else { resultRow("System CPU", "No complete sampling interval") }
                                if let temp = result.samples.peakTemperature {
                                    resultRow("Peak sampled CPU temperature", String(format: "%.1f °C", temp))
                                }
                            }.font(.caption)
                            Text(result.conclusion(for: target)).font(.callout)
                                .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    }
                }.padding(12).background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            }
            Text("Each test runs for up to 60 seconds. CPU profiles set thread count and scheduling priority. macOS chooses the cores. Closing this window stops all tests.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(20).frame(minWidth: 450, idealWidth: 495)
        .onDisappear { controller.stopAll() }
    }

    private func resultRow(_ label: String, _ reading: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(reading).monospacedDigit().textSelection(.enabled)
        }
    }
}
