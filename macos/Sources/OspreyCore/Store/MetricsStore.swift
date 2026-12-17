import DiskArbitration
import Foundation
import IOKit.ps
import Observation
import SystemConfiguration

/// Central snapshot store. Polls collectors on timers at different frequencies
/// and publishes the results for SwiftUI.
@MainActor
@Observable
public final class MetricsStore {
    @ObservationIgnored private var stressSession: StressController?
    var stressController: StressController {
        if let stressSession { return stressSession }
        let controller = StressController()
        stressSession = controller
        return controller
    }
    private(set) var thermalState = ProcessInfo.processInfo.thermalState
    private(set) var thermalHistory: [ThermalReading] = []
    public private(set) var cpu: CPUSnapshot?
    public private(set) var memory: MemorySnapshot?
    public private(set) var diskUsage: DiskUsageSnapshot?
    public private(set) var diskIO: DiskIORates?
    public private(set) var power: PowerSnapshot?
    public private(set) var cpuTemperature: Double?
    private(set) var gpuTemperature: Double?
    public private(set) var netRates: NetIORates?
    public private(set) var networkInfo: NetworkInfo?
    public private(set) var topProcesses: [ProcessUsage] = []
    public private(set) var systemInfo: SystemInfoSnapshot?
    public private(set) var healthScore: Int = 100
    private(set) var memoryHistory = History()
    private(set) var powerHistory = History()
    public private(set) var cpuHistory = History()
    public private(set) var netInHistory = History()
    public private(set) var netOutHistory = History()
    public private(set) var diskReadHistory = History()
    public private(set) var diskWriteHistory = History()
    public private(set) var advisory: AdvisorySnapshot?
    public private(set) var smart: SMARTSnapshot?

    @ObservationIgnored private let cpuCollector = CPUCollector()
    @ObservationIgnored private let memoryCollector = MemoryCollector()
    @ObservationIgnored private let diskCollector = DiskCollector()
    @ObservationIgnored private let powerCollector = PowerCollector()
    @ObservationIgnored private let networkCollector = NetworkCollector()
    @ObservationIgnored private let processCollector = ProcessCollector()
    @ObservationIgnored private let systemInfoCollector = SystemInfoCollector()
    @ObservationIgnored private let smcTemperature = SMCTemperature()
    @ObservationIgnored private let advisoryCollector = AdvisoryCollector()
    @ObservationIgnored private let smartCollector = SMARTCollector()

    @ObservationIgnored private var previousCPU: CPUSample?
    private(set) var diskSession = TransferSession()
    private(set) var networkSession = TransferSession()
    private(set) var interfaces: [InterfaceDetails] = []
    private(set) var volumes: [VolumeDetails] = []
    private(set) var memoryPressure: Int?
    private var rankings = ProcessRankings([])
    var memoryProcesses: [ProcSample] { rankings.byMemory }
    var memoryProcessCPU: [Int32: Double] { rankings.memoryCPU }

    @ObservationIgnored private var lastSMARTPoll: TimeInterval?
    @ObservationIgnored var smartInspectorVisible = false
    @ObservationIgnored private var storageRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var previousProcs: (samples: [ProcSample], at: Date)?
    @ObservationIgnored private var timers: [Timer] = []
    @ObservationIgnored private var powerWatcherSource: CFRunLoopSource?
    @ObservationIgnored private var powerStateObserver: AnyObject?
    @ObservationIgnored private var networkStore: SCDynamicStore?
    @ObservationIgnored private var daSession: DASession?
    @ObservationIgnored private var isSamplingSMART = false
    @ObservationIgnored private var needsResampleSMART = false
    @ObservationIgnored private var isSamplingProcesses = false

    public init() {}

    deinit {
        if let networkStore { SCDynamicStoreSetDispatchQueue(networkStore, nil) }
        timers.forEach { $0.invalidate() }
        if let powerWatcherSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerWatcherSource, .commonModes)
        }
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
        }
    }

    public var isLowPowerModeActive: Bool {
        if ProcessInfo.processInfo.isLowPowerModeEnabled { return true }
        if let p = power, !p.isCharging, !p.isACConnected, p.levelFraction < 0.20 {
            return true
        }
        return false
    }

    public func effectiveRefreshInterval() -> Double {
        let base = max(
            1.0,
            UserDefaults.standard.object(forKey: WidgetSettings.refreshIntervalKey) as? Double
                ?? WidgetSettings.defaultRefreshInterval
        )
        let batterySaver = UserDefaults.standard.object(forKey: WidgetSettings.batterySaverModeKey) as? Bool
            ?? WidgetSettings.defaultBatterySaverMode
        if batterySaver && isLowPowerModeActive {
            return max(base, 3.0)
        }
        return base
    }

    public func adaptTimerIntervals() {
        let fastInterval = effectiveRefreshInterval()
        guard !timers.isEmpty else { return }
        let currentTimer = timers[0]
        if abs(currentTimer.timeInterval - fastInterval) > 0.05 {
            currentTimer.invalidate()
            timers[0] = makeTimer(fastInterval, tolerance: fastInterval * 0.2) { $0.refreshFast() }
        }
    }

    public func start() {
        stop() // a repeated start() must not leave stale timers in the RunLoop
        diskSession = TransferSession()
        networkSession = TransferSession()
        refreshFast()
        refreshProcesses()
        refreshDiskUsage()
        refreshPower()
        refreshAdvisory()
        startHardwareWatchers()

        powerStateObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.adaptTimerIntervals()
            }
        }

        // Kick off immediate follow-up sample so deltas (CPU %, Disk IO, Net IO, Top Processes) populate immediately
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.refreshFast()
            self?.refreshProcesses()
        }

        let interval = effectiveRefreshInterval()
        timers = [
            makeTimer(interval, tolerance: interval * 0.2) { $0.refreshFast() },
            makeTimer(5, tolerance: 1) { $0.refreshProcesses() },
            makeTimer(10, tolerance: 2) { $0.pollAdvisory() },
            makeTimer(60, tolerance: 15) { $0.refreshDiskUsage() },
            makeTimer(30, tolerance: 8) { $0.refreshPower() },
        ]
    }

    private func makeTimer(
        _ interval: TimeInterval,
        tolerance: TimeInterval,
        _ body: @escaping (MetricsStore) -> Void
    ) -> Timer {
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in if let self { body(self) } }
        }
        timer.tolerance = tolerance
        return timer
    }

    private func startHardwareWatchers() {
        var context = SCDynamicStoreContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                            retain: nil, release: nil, copyDescription: nil)
        if let store = SCDynamicStoreCreate(nil, "osprey.routes" as CFString, { _, _, context in
            guard let context else { return }
            let owner = Unmanaged<MetricsStore>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor [weak owner] in owner?.refreshNetworkInfo() }
        }, &context) {
            let patterns = ["State:/Network/Global/IPv[46]", "State:/Network/Service/[^/]+/IPv[46]"]
            if SCDynamicStoreSetNotificationKeys(store, nil, patterns as CFArray),
               SCDynamicStoreSetDispatchQueue(store, .main) {
                networkStore = store
            }
        }

        // 1. Instant Power Connect/Disconnect Watcher
        let powerSource = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let store = Unmanaged<MetricsStore>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                store.refreshBattery()
            }
        }, Unmanaged.passUnretained(self).toOpaque())

        if let powerSource = powerSource?.takeRetainedValue() {
            self.powerWatcherSource = powerSource
            CFRunLoopAddSource(CFRunLoopGetMain(), powerSource, .commonModes)
        }

        // 2. Instant Disk Connect/Disconnect Watcher
        if let session = DASessionCreate(kCFAllocatorDefault) {
            self.daSession = session
            DASessionSetDispatchQueue(session, DispatchQueue.main)

            DARegisterDiskAppearedCallback(session, nil, { disk, context in
                guard let context else { return }
                let store = Unmanaged<MetricsStore>.fromOpaque(context).takeUnretainedValue()
                Task { @MainActor in
                    store.scheduleStorageRefresh()
                }
            }, Unmanaged.passUnretained(self).toOpaque())

            DARegisterDiskDisappearedCallback(session, nil, { disk, context in
                guard let context else { return }
                let store = Unmanaged<MetricsStore>.fromOpaque(context).takeUnretainedValue()
                if let bsdName = DADiskGetBSDName(disk) {
                    let diskId = String(cString: bsdName)
                    Task { @MainActor in
                        store.removeDrive(diskId: diskId)
                        store.scheduleStorageRefresh()
                    }
                }
            }, Unmanaged.passUnretained(self).toOpaque())
        }
    }

    /// Disk Arbitration and workspace notifications can describe several volumes on one device.
    public func scheduleStorageRefresh() {
        storageRefreshTask?.cancel()
        storageRefreshTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            self?.refreshDiskUsage()
            self?.refreshAdvisory()
        }
    }

    public func removeDrive(diskId: String) {
        guard let current = smart else { return }
        let cleanId = diskId.replacingOccurrences(of: "/dev/", with: "")
        let filtered = current.drives.filter { drive in
            drive.diskId != cleanId
        }
        if filtered.count != current.drives.count {
            smart = SMARTSnapshot(
                drives: filtered,
                primaryDrive: filtered.first(where: { $0.isInternal }),
                highestTempC: filtered.compactMap(\.temperatureC).max(),
                isOverheating: filtered.contains { drive in
                    let threshold = UserDefaults.standard.object(forKey: WidgetSettings.diskTempThresholdKey) as? Double ?? WidgetSettings.defaultDiskTempThreshold
                    return drive.temperatureC.map { Double($0) >= threshold } ?? false
                }
            )
        }
    }

    public func stop() {
        storageRefreshTask?.cancel()
        storageRefreshTask = nil
        timers.forEach { $0.invalidate() }
        timers = []
        if let powerWatcherSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), powerWatcherSource, .commonModes)
            self.powerWatcherSource = nil
        }
        if let powerStateObserver {
            NotificationCenter.default.removeObserver(powerStateObserver)
            self.powerStateObserver = nil
        }
        if let networkStore { SCDynamicStoreSetDispatchQueue(networkStore, nil) }
        networkStore = nil
        self.daSession = nil
    }

    /// CPU + Memory + Disk I/O: every 2 seconds.
    public func refreshFast() {
        if let ticks = cpuCollector.sampleTicks() {
            if let prev = previousCPU {
                cpu = CPUUsage.snapshot(
                    previous: prev,
                    current: ticks,
                    loadAverage: cpuCollector.loadAverage()
                )
                if let snapshot = cpu {
                    cpuHistory.push(snapshot.totalUsage)
                    stressSession?.recordCPU(snapshot.totalUsage)
                }
            }
            previousCPU = ticks
        }
        if let mem = memoryCollector.sample() {
            memory = mem
            memoryHistory.push(mem.usedFraction)
        }
        memoryPressure = KernelValue.integer("kern.memorystatus_vm_pressure_level")
        let now = ProcessInfo.processInfo.systemUptime
        diskSession.record(diskCollector.deviceCounters(), at: now)
        if diskSession.hasRates {
            let stats = diskSession.stats
            diskIO = DiskIORates(read: stats.incomingRate, write: stats.outgoingRate)
            diskReadHistory.push(stats.incomingRate)
            diskWriteHistory.push(stats.outgoingRate)
        } else {
            diskIO = nil
        }
        networkSession.record(networkCollector.interfaceCounters(), at: now)
        if networkSession.hasRates {
            let stats = networkSession.stats
            netRates = NetIORates(download: stats.incomingRate, upload: stats.outgoingRate)
            netInHistory.push(stats.incomingRate)
            netOutHistory.push(stats.outgoingRate)
        } else {
            netRates = nil
        }
        healthScore = HealthScore.compute(
            cpu: cpu?.totalUsage,
            memUsedFraction: memory?.usedFraction,
            diskUsedFraction: diskUsage?.usedFraction,
            batteryHealth: power?.healthFraction,
            batteryLevel: power?.levelFraction,
            isCharging: power?.isCharging ?? false
        )
    }

    /// Top processes: every 5 seconds. Offloaded to background utility queue
    /// so proc_listallpids and proc_pid_rusage loop over 500+ pids never blocks the main thread.
    public func refreshProcesses() {
        guard !isSamplingProcesses else { return }
        isSamplingProcesses = true
        let collector = processCollector
        let prev = previousProcs
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let procSamples = collector.sample()
            let now = Date()
            var calculatedTop: [ProcessUsage] = []
            if !procSamples.isEmpty {
                if let prev {
                    calculatedTop = ProcessMath.top(
                        previous: prev.samples,
                        current: procSamples,
                        interval: now.timeIntervalSince(prev.at)
                    )
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.rankings = ProcessRankings(procSamples, previous: prev?.samples ?? [], interval: prev.map { now.timeIntervalSince($0.at) } ?? 0)
                self.isSamplingProcesses = false
                if !procSamples.isEmpty {
                    if !calculatedTop.isEmpty {
                        self.topProcesses = calculatedTop
                    }
                    self.previousProcs = (procSamples, now)
                } else {
                    self.previousProcs = nil
                }
            }
        }
    }

    /// Disk usage: every 60 seconds (changes slowly).
    public func refreshDiskUsage() {
        volumes = diskCollector.volumes()
        if let usage = volumes.first(where: { $0.id == "/" })?.usage ?? diskCollector.usage() {
            diskUsage = usage
        }
    }

    private func refreshBattery() {
        power = powerCollector.sample { smcTemperature.batteryTemperature() }
        adaptTimerIntervals()
    }

    /// Sample hardware history and interface details on the regular polling interval.
    public func refreshPower() {
        refreshBattery()
        if let power { powerHistory.push(power.levelFraction) }
        cpuTemperature = smcTemperature.cpuTemperature()
        gpuTemperature = smcTemperature.gpuTemperature()
        thermalHistory.append(ThermalReading(time: Date(), cpu: cpuTemperature, gpu: gpuTemperature, battery: power?.temperatureCelsius))
        if thermalHistory.count > 30 { thermalHistory.removeFirst() }
        thermalState = ProcessInfo.processInfo.thermalState
        stressSession?.recordTemperature(cpuTemperature)
        refreshNetworkInfo()
        systemInfo = systemInfoCollector.sample()
    }

    private func refreshNetworkInfo() {
        interfaces = networkCollector.interfaces()
        networkInfo = networkCollector.info(interfaces: interfaces)
    }

    private func pollAdvisory() {
        advisory = advisoryCollector.sample()
        guard !isSamplingSMART else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if smartInspectorVisible || smart?.isOverheating == true || now - (lastSMARTPoll ?? -.infinity) >= 60 {
            refreshSMART()
        }
    }

    /// Manual refreshes and disk changes bypass the background SMART cadence.
    public func refreshAdvisory() {
        advisory = advisoryCollector.sample()
        refreshSMART()
    }

    private func refreshSMART() {
        if isSamplingSMART {
            needsResampleSMART = true
            return
        }
        lastSMARTPoll = ProcessInfo.processInfo.systemUptime
        isSamplingSMART = true
        needsResampleSMART = false
        let collector = smartCollector
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let snapshot = collector.sample()
            DispatchQueue.main.async {
                self?.smart = snapshot
                self?.isSamplingSMART = false
                if self?.needsResampleSMART == true {
                    self?.refreshSMART()
                }
            }
        }
    }
}



/// Most samples only feed CPU history. Rank memory once, on the first request for this sample.
private final class ProcessRankings {
    let samples: [ProcSample]
    lazy var byMemory = Array(samples.sorted {
        if $0.memoryBytes == $1.memoryBytes { return $0.pid < $1.pid }
        return $0.memoryBytes > $1.memoryBytes
    }.prefix(8))

    private let previous: [ProcSample]
    private let interval: TimeInterval
    lazy var memoryCPU = Dictionary(uniqueKeysWithValues:
        ProcessMath.top(previous: previous, current: byMemory, interval: interval, count: byMemory.count)
            .map { ($0.pid, $0.cpuFraction) })

    init(_ samples: [ProcSample], previous: [ProcSample] = [], interval: TimeInterval = 0) {
        self.samples = samples
        self.previous = previous
        self.interval = interval
    }
}
