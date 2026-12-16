import Foundation
import Metal
import Observation

struct StressTarget: Identifiable {
    let id: String
    let name: String
    let workers: Int
    let qos: DispatchQoS.QoSClass
    var available = true
    var isGPU: Bool { id == "gpu" }

    static func discover() -> [Self] {
        var targets = [Self]()
        if let levels = KernelValue.integer("hw.nperflevels"), (1...16).contains(levels) {
            for index in (0..<levels).reversed() {
                let prefix = "hw.perflevel\(index)."
                guard let count = KernelValue.integer(prefix + "physicalcpu"), count > 0,
                      let name = KernelValue.string(prefix + "name") else { continue }
                let qos: DispatchQoS.QoSClass
                switch name.lowercased() {
                case "efficiency": qos = .background
                case "super": qos = .userInteractive
                default: qos = .userInitiated
                }
                targets.append(Self(id: prefix, name: name + " cores", workers: count, qos: qos))
            }
        }
        if targets.isEmpty {
            targets.append(Self(id: "cpu", name: "CPU", workers: max(1, ProcessInfo.processInfo.activeProcessorCount), qos: .userInitiated))
        }
        if let gpu = MTLCreateSystemDefaultDevice() {
            targets.append(Self(id: "gpu", name: "GPU · " + gpu.name, workers: 1, qos: .utility))
        } else {
            targets.append(Self(id: "gpu", name: "GPU", workers: 1, qos: .utility, available: false))
        }
        return targets
    }
}

/// One cancellation token per run. Workers check the deadline between small batches.
private final class StressRun: @unchecked Sendable {
    let started = DispatchTime.now()
    let deadline: DispatchTime
    private let lock = NSLock()
    private var cancelled = false
    private var checksum: UInt64 = 0
    private var work: UInt64 = 0
    private let initialThermal = ProcessInfo.processInfo.thermalState
    private var samples = StressSamples()
    private var errorMessage: String?
    private var ended = DispatchTime.now()
    private var finalThermal: ProcessInfo.ThermalState = .nominal

    func workerFinished() {
        lock.withLock {
            ended = .now()
            finalThermal = ProcessInfo.processInfo.thermalState
        }
    }
    func fail(_ error: Error) { lock.withLock { errorMessage = error.localizedDescription } }
    func recordCPU(_ usage: Double) {
        lock.withLock {
            guard !cancelled, DispatchTime.now() < deadline else { return }
            samples.recordCPU(usage)
        }
    }

    func recordTemperature(_ celsius: Double) {
        lock.withLock {
            guard !cancelled, DispatchTime.now() < deadline else { return }
            samples.peakTemperature = max(samples.peakTemperature ?? celsius, celsius)
        }
    }

    func result() -> StressResult {
        lock.withLock {
            let failure = errorMessage ?? (!cancelled && work == 0 ? "No units of work finished before the deadline." : nil)
            return StressResult(outcome: failure != nil ? .failed : (cancelled ? .stopped : .completed),
                         seconds: Double(ended.uptimeNanoseconds - started.uptimeNanoseconds) / 1e9,
                         work: work, error: failure, samples: samples, initialThermal: initialThermal, thermalState: finalThermal)
        }
    }

    init(seconds: Int) { deadline = .now() + .seconds(seconds) }

    func cancel() {
        lock.withLock {
            if DispatchTime.now() < deadline { cancelled = true }
        }
    }

    var shouldContinue: Bool {
        DispatchTime.now() < deadline && !lock.withLock { cancelled }
    }

    func runCPU(seed: UInt64) {
        var value = seed
        var iterations: UInt64 = 0
        defer {
            lock.withLock {
                checksum ^= value
                work += iterations
            }
        }
        while shouldContinue {
            for _ in 0..<32_768 {
                value ^= value << 13
                value ^= value >> 7
                value ^= value << 17
            }
            iterations += 32_768
        }
    }

    func runGPU() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw StressError("Metal device unavailable.")
        }
        let kernel = """
        #include <metal_stdlib>
        using namespace metal;
        kernel void workload(device float *output [[buffer(0)]], uint i [[thread_position_in_grid]]) {
            float value = float(i) * 0.00001f;
            for (uint n = 0; n < 256; ++n) value = fract(fma(value, 1.6180339f, 0.137f));
            output[i] = value;
        }
        """
        let library = try device.makeLibrary(source: kernel, options: nil)
        let elements = 65_536
        guard let function = library.makeFunction(name: "workload"),
              let output = device.makeBuffer(length: elements * MemoryLayout<Float>.stride, options: .storageModePrivate)
        else { throw StressError("Could not allocate the Metal workload.") }
        let pipeline = try device.makeComputePipelineState(function: function)
        while shouldContinue {
            try autoreleasepool {
                guard let command = queue.makeCommandBuffer(), let encoder = command.makeComputeCommandEncoder() else {
                    throw StressError("Could not create a Metal command.")
                }
                encoder.setComputePipelineState(pipeline)
                encoder.setBuffer(output, offset: 0, index: 0)
                let width = pipeline.threadExecutionWidth
                encoder.dispatchThreadgroups(MTLSize(width: elements / width, height: 1, depth: 1),
                                             threadsPerThreadgroup: MTLSize(width: width, height: 1, depth: 1))
                encoder.endEncoding()
                command.commit()
                command.waitUntilCompleted()
                if let error = command.error { throw error }
                lock.withLock { work += 1 }
            }
        }
    }
}

private struct StressError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct StressSamples {
    private var hasBaseline = false
    private var totalCPU = 0.0
    private(set) var count = 0
    private(set) var peakCPU: Double?
    var peakTemperature: Double?
    var meanCPU: Double? { count == 0 ? nil : totalCPU / Double(count) }

    mutating func recordCPU(_ usage: Double) {
        // The first tick can include activity from before this run.
        guard hasBaseline else { hasBaseline = true; return }
        count += 1
        totalCPU += usage
        peakCPU = max(peakCPU ?? usage, usage)
    }
}

enum StressOutcome: String {
    case completed = "Completed"
    case stopped = "Stopped"
    case failed = "Failed"
}

struct StressResult {
    let outcome: StressOutcome
    var status: String { outcome.rawValue }
    let seconds: Double
    let work: UInt64
    let error: String?
    let samples: StressSamples
    let initialThermal: ProcessInfo.ThermalState
    let thermalState: ProcessInfo.ThermalState
    var throughput: Double { seconds > 0 ? Double(work) / seconds : 0 }
    func conclusion(for target: StressTarget) -> String {
        let workload = target.isGPU ? "Metal compute workload" : "CPU workload"
        let thermal: String
        switch thermalState {
        case .nominal: thermal = "macOS reported normal thermal conditions at the end."
        case .fair: thermal = "macOS reported mild thermal pressure at the end."
        case .serious: thermal = "macOS reported serious thermal pressure at the end. Allow the Mac to cool before another run."
        case .critical: thermal = "macOS reported critical thermal pressure at the end. Stop other stress workloads and let the Mac cool."
        @unknown default: thermal = "The final thermal state could not be interpreted."
        }
        switch outcome {
        case .completed: return "The " + workload + " ran to its time limit. " + thermal
        case .stopped: return "The " + workload + " stopped early. These measurements cover the partial run. " + thermal
        case .failed: return "The " + workload + " could not finish. " + (error ?? "The cause was unavailable.")
        }
    }

}

extension ProcessInfo.ThermalState {
    var displayName: String {
        switch self {
        case .nominal: return "Nominal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "Unknown"
        }
    }
}

@MainActor @Observable
final class StressController {
    let targets: [StressTarget]
    private(set) var results: [String: StressResult] = [:]
    private var runs: [String: StressRun] = [:]
    private(set) var messages: [String: String] = [:]

    init(targets: [StressTarget] = StressTarget.discover()) { self.targets = targets }

    func isRunning(_ id: String) -> Bool { runs[id] != nil }

    var sessionConclusion: String {
        let available = targets.filter(\.available)
        let finished = available.filter { !isRunning($0.id) && results[$0.id]?.outcome == .completed }.count
        var lines = ["\(finished) of \(available.count) available profiles completed the full run."]
        var groups: [String: [String]] = [:]
        for target in targets {
            let label: String
            if !target.available { label = "Unavailable" }
            else if isRunning(target.id) { label = "In progress" }
            else if let result = results[target.id] {
                if result.outcome == .completed { continue }
                label = result.status
            } else { label = "Not run" }
            groups[label, default: []].append(target.name)
        }
        for label in ["Failed", "Stopped", "In progress", "Not run", "Unavailable"] {
            if let names = groups[label] { lines.append(label + ": " + names.joined(separator: ", ") + ".") }
        }
        let elevated = available.filter { target in
            guard !isRunning(target.id), let last = results[target.id] else { return false }
            return last.thermalState == .serious || last.thermalState == .critical
        }
        if !elevated.isEmpty {
            lines.append("Serious or critical thermal pressure at finish: " + elevated.map(\.name).joined(separator: ", ") + ".")
        }
        return lines.joined(separator: " ")
    }

    func start(_ target: StressTarget, seconds: Int = 60) {
        guard target.available, runs[target.id] == nil, seconds > 0 else { return }
        let run = StressRun(seconds: seconds)
        runs[target.id] = run
        messages[target.id] = "Running"
        let group = DispatchGroup()
        let queue = DispatchQueue.global(qos: target.qos)
        for worker in 0..<target.workers {
            queue.async(group: group) {
                defer { run.workerFinished() }
                if target.isGPU {
                    do { try run.runGPU() }
                    catch {
                        run.fail(error)
                    }
                } else {
                    run.runCPU(seed: UInt64(worker + 1))
                }
            }
        }
        group.notify(queue: .main) {
            self.runs[target.id] = nil
            let result = run.result()
            self.results[target.id] = result
            self.messages[target.id] = result.status
        }
    }

    func recordCPU(_ fraction: Double) {
        for run in runs.values { run.recordCPU(fraction) }
    }

    func recordTemperature(_ celsius: Double?) {
        guard let celsius else { return }
        for run in runs.values { run.recordTemperature(celsius) }
    }

    func stop(_ id: String) {
        guard let run = runs[id] else { return }
        run.cancel()
        messages[id] = "Stopped"
    }

    func stopAll() { for id in runs.keys { stop(id) } }
}
