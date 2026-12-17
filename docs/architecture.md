# Osprey Architecture & Cross-Platform Design

This document details the hybrid architectural model of **Osprey**, explaining how the high-performance cross-platform Rust engine interfaces with the native Swift/SwiftUI presentation layer on macOS.

---

## 1. Architectural Philosophy: The Hybrid Model

Osprey is engineered around a strict separation of concerns:

```mermaid
flowchart TD
    subgraph CoreEngine ["1. Cross-Platform Core Engine (Rust `src/`)"]
        direction TB
        HardwareScanner["Hardware Topology Scanner"]
        SMARTEngine["NVMe / ATA S.M.A.R.T. Parser"]
        VitalsCollector["CPU / Memory / Swap / Network Collector"]
        AdvisoryEngine["System Longevity & Reboot Advisory"]
        AlertDispatcher["Multi-Channel Alert Dispatcher (Telegram / Discord / Slack / Email)"]
        CLIRenderer["Terminal Dashboard & Live Top Interface"]
    end

    subgraph NativeMacOS ["2. Native macOS Presentation Client (Swift `macos/`)"]
        direction TB
        DesktopWidget["Desktop HUD Widget (NSWindow Desktop Wallpaper & Pin-on-top Layers)"]
        SMARTInspector["Storage S.M.A.R.T. Inspector Window"]
        BatteryInspector["Battery & Power Telemetry Window (Authentic Hardware Verification)"]
        AlertSettings["Thresholds & Webhook Channels Settings"]
        AppUpdater["In-App Software Update Service (GitHub Releases)"]
        MenuBar["Menu Bar Extra & Real-time Metrics Readout"]
    end

    subgraph TargetOS ["3. Operating System Interfaces"]
        LinuxSys["Linux (/proc, /sys, lsblk, smartctl)"]
        MacSys["macOS Subsystems (Mach host_statistics, sysctl, IOKit, SMC, PMU)"]
    end

    TargetOS --> CoreEngine
    MacSys --> NativeMacOS
    CoreEngine <--> NativeMacOS
```

### Why a Hybrid Architecture?

| Component | Language | Rationale |
| :--- | :--- | :--- |
| **Telemetry Core** | **Rust** | Shares the CLI, browser dashboard and report formats across macOS and Linux, with platform-specific collectors for hardware data. |
| **macOS Client** | **Swift 6 & SwiftUI** | First-party integration with Apple Human Interface Guidelines (HIG), native Cocoa `NSWindow` layering (Desktop wallpaper level vs Floating window level), `MenuBarExtra`, and direct IOKit / PMU power integration without bridge overhead. |

---

## 2. Platform collectors

The Rust CLI runs on macOS and Linux. Both builds embed the browser dashboard. See the [platform guide](../README.md#platform-support) for release packages and first-run commands.

| Reading | Linux data source |
| --- | --- |
| CPU, processes and memory | `sysinfo` samples utilization, memory and process data. The collector also reads `/proc/meminfo` and `/proc/swaps` for memory and swap details. |
| Drives and partitions | The scanner enumerates `/sys/block`, skips devices such as loop and zram, and queries `lsblk` for partition details. |
| S.M.A.R.T. | The optional `smartctl` executable returns JSON attributes for accessible drives supported by the driver or USB bridge. |
| Battery | The collector searches `/sys/class/power_supply` for a present system battery and reads the fields provided by its driver. |
| Network | The collector reads `/proc/net/route` for the default IPv4 interface and looks up its addresses through `sysinfo`. |

The macOS CLI enumerates disks through `diskutil` and uses `smartctl` for detailed readings when available. The SwiftUI desktop client is a separate macOS application. The Linux CLI can serve the browser dashboard with `osprey widget --no-open` or run a one-shot advisory check with `osprey notify`.

---

## 3. Native macOS Presentation Architecture

The macOS application located in `macos/` utilizes native macOS frameworks:

1. **Window Hierarchy & Leveling**:
   * **Desktop Wallpaper Mode**: The widget window (`DesktopWindow`) resides at `CGWindowLevelForKey(.desktopIconWindow) + 1`. It rests permanently on the desktop wallpaper behind all application windows without capturing focus.
   * **Pin on Top Mode**: When toggled, the widget level is promoted to `.floating`.
   * **Inspector Elevation**: Inspector windows (`SMARTInspectorView`, `BatteryInspectorView`, `AlertSettingsView`, `UpdateView`) observe `NSWindow.didBecomeKeyNotification` to dynamically match or exceed the widget level, guaranteeing they never open behind the floating widget.

2. **Hardware Mount Observers**:
   * Listens for `NSWorkspace.didMountNotification` and `NSWorkspace.didUnmountNotification`.
   * When an external USB-C or Thunderbolt NVMe drive is connected, Osprey instantly rescans drive topology without requiring manual refresh.

3. **In-App Auto-Update Pipeline**:
   * `UpdateChecker` queries the GitHub Releases API (`api.github.com/repos/kraloveckey/osprey/releases/latest`).
   * Evaluates semantic versions against `CoreInfo.version`.
   * Displays release notes with options to install directly or visit GitHub.

---

## 4. Visual Interface Gallery

### 1. Multi-Section Desktop Floating HUD
Real-time vitals, CPU core loads, memory breakdown with Swap tracking, SMART status, battery condition, network rates, and top 5 processes:

![Osprey Multi-Section Desktop Widget](assets/desktop-widget.png)

### 2. Storage S.M.A.R.T. Inspector Window
Deep NVMe & ATA health diagnostics, raw hexadecimal registers, APFS container mapping, and controller feature flags:

![Osprey S.M.A.R.T. Inspector](assets/smart-inspector.png)

### 3. Battery & Real-Time Power Flow Inspector
Net instant power draw in Watts, pack voltage (mV), amperage load (mA), lifetime cycle count, health degradation, OEM adapter & cable authentication, Low Power Mode state, and text/JSON diagnostic report export:

![Osprey Battery & Power Flow Inspector](assets/battery-inspector.png)

### 4. Hardware Thermal Sensors & Cooling Architecture
Per-core silicon junction thermistors, Left/Right Turbofans tachometers (RPM and % load), and macOS Dynamic Thermal Policy:

![Osprey Thermal Sensors & Cooling](assets/thermal-inspector.png)

### 5. Network Throughput & Active Sockets Inspector
Wi-Fi telemetry, real-time download/upload benchmarks, and live process socket monitor with search, filters (All, Established, Listening), and 1-click process termination:

![Osprey Network Inspector & Active Sockets](assets/network-inspector.png)

### 6. Process Inspector & Task Manager
Live per-app CPU load, RSS memory footprint, thread counts, quick search filtering, and 1-click process termination:

![Osprey Process Inspector](assets/process-inspector.png)

### 7. Storage Junk Cleaner & Maintenance
Fast reclamation of Xcode build caches, simulator runtimes, system log files, user caches, downloads, and trash:

![Osprey Storage Junk Cleaner](assets/disk-cleaner.png)

### 8. Storage Speed Benchmark
Sequential read/write throughput and random 4K IOPS storage performance benchmarking:

![Osprey Storage Speed Benchmark](assets/smart-benchmark.png)

### 9. Alert Channels & Thresholds Configuration
Real-time auto-saving preferences, thermal threshold picker, SSD swap wear warning, low battery trigger, and webhook channels (Telegram, Discord, Slack, Email):

![Osprey Alert Channels & Thresholds](assets/alert-settings.png)

### 10. Menu Bar Extra & Reboot Advisory
Compact system menu featuring live metrics, reboot advisory prompt, one-click refresh, and inspector shortcuts:

![Osprey Menu Bar Extra](assets/menu-bar-dropdown.png)

### 11. In-App Software Update Service
Zero-dependency GitHub release version checking with semantic comparison, release notes rendering, and direct installation:

![Osprey In-App Update Service](assets/update-window.png)
