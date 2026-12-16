import AppKit
import XCTest
@testable import OspreyCore

final class OverviewTests: XCTestCase {
    func testMenuBarDestinationsAndResourceOrder() {
        XCTAssertEqual(MenuBarMetricKind.allCases.map(\.overview), [.cpu, .memory, .thermals, .network, .disk])
        let names = OverviewResource.allCases.map(\.rawValue)
        XCTAssertEqual(names.first, "Overview")
        XCTAssertEqual(Array(names.dropFirst()), names.dropFirst().sorted())
    }

    @MainActor
    func testClicksInsidePanelOnAnchorAndUnderWidget() {
        _ = NSApplication.shared
        func window() -> NSWindow {
            NSWindow(contentRect: NSRect(x: 0, y: 0, width: 260, height: 160), styleMask: [.borderless],
                     backing: .buffered, defer: false)
        }
        let widget = window(), content = window()
        let button = NSView(frame: NSRect(x: 20, y: 90, width: 40, height: 24))
        widget.contentView?.addSubview(button)
        XCTAssertFalse(OverviewPopover.isOutside(content, at: .zero, content: content, anchor: button))
        XCTAssertFalse(OverviewPopover.isOutside(widget, at: NSPoint(x: 32, y: 98), content: content, anchor: button))
        XCTAssertTrue(OverviewPopover.isOutside(widget, at: NSPoint(x: 32, y: 15), content: content, anchor: button))
        XCTAssertTrue(OverviewPopover.isOutside(nil, at: .zero, content: content, anchor: button))
    }

    @MainActor
    func testWidgetAndStatusPanelPlacementOnSecondDisplay() {
        let screen = CGRect(x: -1440, y: 35, width: 1440, height: 840)
        let high = CGRect(x: -1240, y: 790, width: 20, height: 16)
        let side = OverviewPopover.placement(anchor: high, screen: screen, preferred: .maxY)
        XCTAssertEqual(side.edge, .maxX)
        XCTAssertEqual(side.size.height, 545)
        let bar = CGRect(x: -250, y: screen.maxY, width: 32, height: 20)
        XCTAssertEqual(OverviewPopover.placement(anchor: bar, screen: screen, preferred: .minY).edge, .minY)
        let small = CGRect(x: 0, y: 0, width: 660, height: 450)
        let compact = OverviewPopover.placement(anchor: CGRect(x: 300, y: 210, width: 20, height: 16),
                                                screen: small, preferred: .maxY)
        XCTAssertGreaterThan(compact.size.height, 100)
        XCTAssertLessThan(compact.size.height, small.height)
    }

    func testProcessActionRejectsReusedPIDAndSignalsOnlyTestChild() throws {
        for force in [false, true] {
            let child = Process()
            child.executableURL = URL(fileURLWithPath: "/bin/sleep")
            child.arguments = ["10"]
            try child.run()
            defer { if child.isRunning { child.terminate() } }
            let row = try XCTUnwrap(ProcessCollector().sample().first { $0.pid == child.processIdentifier })
            let stale = ProcessTarget(pid: row.pid, name: row.name, startTime: row.startTime &+ 1)
            XCTAssertThrowsError(try stale.terminate(force: force))
            XCTAssertTrue(child.isRunning)
            try ProcessTarget(pid: row.pid, name: row.name, startTime: row.startTime).terminate(force: force)
            child.waitUntilExit()
            XCTAssertEqual(child.terminationReason, .uncaughtSignal)
            XCTAssertEqual(child.terminationStatus, force ? SIGKILL : SIGTERM)
        }
        XCTAssertFalse(ProcessTarget(pid: getpid(), name: "Self", startTime: 1).canSignal)
    }

    func testAttachResetDisconnectAndSamplingGap() {
        var session = TransferSession()
        session.record(["a": .init(incoming: 10, outgoing: 100)], at: 1)
        XCTAssertFalse(session.hasRates)
        session.record(["a": .init(incoming: 30, outgoing: 105), "b": .init(incoming: 900)], at: 3)
        XCTAssertEqual(session.stats.incomingRate, 10)
        XCTAssertEqual(session.stats.total.outgoing, 5)
        session.record(["a": .init(incoming: 5), "b": .init(incoming: 930)], at: 4)
        session.record(["a": .init(incoming: 8)], at: 5)
        XCTAssertNil(session.devices["b"])
        XCTAssertEqual(session.stats.total.incoming, 53)
        XCTAssertEqual(session.stats.incomingPeak, 30)
        session.record(nil, at: 6)
        session.record(["a": .init(incoming: 10_000)], at: 16)
        XCTAssertFalse(session.hasRates)
        XCTAssertEqual(session.stats.total.incoming, 53)
    }

    func testCPUStateBreakdownAndTickRollover() {
        let previous = CPUSample(cores: [.init(user: UInt64(UInt32.max) - 1, system: 0, idle: 0, nice: 0)])
        let current = CPUSample(cores: [.init(user: 0, system: 1, idle: 6, nice: 1)])
        let cpu = CPUUsage.snapshot(previous: previous, current: current, loadAverage: [])
        XCTAssertEqual(cpu.userFraction, 0.3)
        XCTAssertEqual(cpu.systemFraction, 0.1)
        XCTAssertEqual(cpu.perCore, [0.4])
        XCTAssertEqual(cpu.totalUsage, 0.4)
    }

    @MainActor
    func testWorkloadStopsAndCanRestart() async throws {
        let target = StressTarget(id: "test", name: "CPU", workers: 1, qos: .utility)
        let gpu = StressTarget(id: "gpu", name: "GPU", workers: 1, qos: .utility, available: false)
        let controller = StressController(targets: [target, gpu])
        XCTAssertTrue(controller.sessionConclusion.contains("Not run: CPU"))
        XCTAssertTrue(controller.sessionConclusion.contains("Unavailable: GPU"))
        controller.start(target, seconds: 1)
        controller.start(target, seconds: 60)
        controller.recordCPU(0.99)
        controller.recordCPU(0.20)
        controller.recordCPU(0.60)
        controller.recordTemperature(42)
        controller.recordTemperature(39)
        for _ in 0..<100 where controller.isRunning(target.id) { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertFalse(controller.isRunning(target.id))
        XCTAssertEqual(controller.messages[target.id], "Completed")
        let completed = try XCTUnwrap(controller.results[target.id])
        XCTAssertEqual(completed.samples.count, 2)
        XCTAssertEqual(completed.samples.meanCPU, 0.40)
        XCTAssertEqual(completed.samples.peakCPU, 0.60)
        XCTAssertEqual(completed.samples.peakTemperature, 42)
        XCTAssertTrue(controller.sessionConclusion.hasPrefix("1 of 1"))
        XCTAssertTrue(completed.conclusion(for: target).contains("ran to its time limit"))
        XCTAssertGreaterThan(completed.work, 0)
        XCTAssertGreaterThanOrEqual(completed.seconds, 1)
        XCTAssertGreaterThan(completed.throughput, 0)
        controller.start(target)
        try await Task.sleep(for: .milliseconds(80))
        controller.stopAll()
        for _ in 0..<100 where controller.isRunning(target.id) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertFalse(controller.isRunning(target.id))
        XCTAssertEqual(controller.messages[target.id], "Stopped")
        let stopped = try XCTUnwrap(controller.results[target.id])
        XCTAssertGreaterThan(stopped.work, 0)
        XCTAssertLessThan(stopped.seconds, 60)
        XCTAssertNil(stopped.error)
        XCTAssertTrue(controller.sessionConclusion.hasPrefix("0 of 1"))
        XCTAssertTrue(controller.sessionConclusion.contains("Stopped: CPU"))
        XCTAssertTrue(stopped.conclusion(for: target).contains("partial run"))
        XCTAssertNil(stopped.samples.meanCPU)
        XCTAssertNil(stopped.samples.peakTemperature)
    }

    func testFailedMetalConclusionIncludesDriverError() {
        let target = StressTarget(id: "gpu", name: "GPU", workers: 1, qos: .utility)
        let result = StressResult(outcome: .failed, seconds: 0.1, work: 0, error: "Command buffer failed.",
                                  samples: StressSamples(), initialThermal: .nominal, thermalState: .fair)
        XCTAssertEqual(result.conclusion(for: target), "The Metal compute workload could not finish. Command buffer failed.")
    }

    @MainActor
    func testMetalWorkloadWhenAvailable() async throws {
        let controller = StressController()
        guard let gpu = controller.targets.first(where: { $0.isGPU && $0.available }) else { throw XCTSkip("No Metal device available") }
        controller.start(gpu, seconds: 2)
        for _ in 0..<200 where controller.isRunning(gpu.id) { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertFalse(controller.isRunning(gpu.id))
        XCTAssertEqual(controller.messages[gpu.id], "Completed")
        XCTAssertGreaterThan(try XCTUnwrap(controller.results[gpu.id]).work, 0)
    }
}
