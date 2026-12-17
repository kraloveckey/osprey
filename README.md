# Osprey

<div align="center">
  <img src="assets/logo.png" width="112" height="112" alt="Osprey Logo">
  <h3>Osprey – Hardware Telemetry, System Monitor & S.M.A.R.T. Engine</h3>
  <p>Unified macOS &amp; Linux hardware monitor: deep NVMe/ATA storage S.M.A.R.T. diagnostics, battery degradation telemetry, a native floating desktop HUD and menu bar extra on macOS, and a full-featured terminal CLI on both platforms.</p>
</div>

[![CI](https://github.com/kraloveckey/osprey/actions/workflows/ci.yml/badge.svg)](https://github.com/kraloveckey/osprey/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg?style=flat-square)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-macOS%20%7C%20Linux-lightgrey?style=flat-square)](#platform-support)
[![Language: Rust](https://img.shields.io/badge/language-Rust%201.80+-orange.svg?style=flat-square)](https://www.rust-lang.org/)

---

## Visual Interface Tour

The images below show earlier releases. In 1.2.0, unavailable sensor readings are marked in the inspectors and disk benchmark results appear after a completed run.

### 1. Multi-Section Desktop Floating HUD
Features live vitals, CPU core loads, memory breakdown with Swap tracking, SMART status, battery condition, network rates, and top 5 processes:
<p align="center">
  <img src="docs/assets/desktop-widget.png" width="680" alt="Osprey Desktop Widget Preview">
</p>

### 2. Storage S.M.A.R.T. Inspector
Reported NVMe and ATA health attributes, raw counter values and mounted partitions associated with the selected drive:
<p align="center">
  <img src="docs/assets/smart-inspector.png" width="680" alt="Osprey S.M.A.R.T. Inspector">
</p>

### 3. Battery & Real-Time Power Flow Inspector
Net instant power draw in Watts, pack voltage (mV), amperage load (mA), lifetime cycle count, battery health, reported adapter name and power rating, Low Power Mode state, and text/JSON diagnostic report export:
<p align="center">
  <img src="docs/assets/battery-inspector.png" width="680" alt="Osprey Battery & Power Flow Inspector">
</p>

### 4. Hardware Thermal Sensors & Cooling Architecture
Available CPU, GPU, battery and primary drive temperatures, SMC fan speeds and macOS thermal state:
<p align="center">
  <img src="docs/assets/thermal-inspector.png" width="680" alt="Osprey Thermal Sensors & Cooling">
</p>

### 5. Network Throughput & Active Sockets Inspector
Wi-Fi telemetry (BSSID, RSSI, channel, PHY mode), real-time download/upload benchmarks, and live process socket monitor with search, filters (All, Established, Listening), and 1-click process termination:
<p align="center">
  <img src="docs/assets/network-inspector.png" width="680" alt="Osprey Network Inspector & Active Sockets">
</p>

### 6. Process Inspector & Task Manager
Live per-app CPU load, RSS memory footprint, thread counts, quick search filtering, and 1-click process termination:
<p align="center">
  <img src="docs/assets/process-inspector.png" width="680" alt="Osprey Process Inspector">
</p>

### 7. Storage Junk Cleaner & Maintenance
Fast reclamation of Xcode build caches, simulator runtimes, system log files, user caches, downloads, and trash:
<p align="center">
  <img src="docs/assets/disk-cleaner.png" width="680" alt="Osprey Storage Junk Cleaner">
</p>

### 8. Storage Speed Benchmark
Sequential read/write throughput and random 4K IOPS storage performance benchmarking:
<p align="center">
  <img src="docs/assets/smart-benchmark.png" width="680" alt="Osprey Storage Speed Benchmark">
</p>

### 9. Alert Channels & Real-time Webhooks
Configurable thermal thresholds, SSD swap wear warnings, and real-time webhook dispatchers (Telegram, Discord, Slack, Email):
<p align="center">
  <img src="docs/assets/alert-settings.png" width="580" alt="Osprey Alert Channels & Thresholds">
</p>

### 10. Menu Bar Extra & Quick Actions
Left-click a menu bar reading for its resource overview. Right-click or Control-click any reading for settings and inspectors. The status icon also opens this menu. Under **Settings → Menu bar metrics**, enable **System overview** for a dashboard shortcut, or turn off **Status icon**. If all other buttons are unavailable, Osprey shows the status icon so you can reach settings. Use the **Spacing** slider to adjust extra space between the fixed-width metric columns from 0 to 24 points. Choose 0 for the tightest layout. Click preference controls to change several settings with the menu open. A green check means Optimal. A red triangle signals Warning or Critical.

### 11. In-App Software Update Service
Zero-dependency GitHub release version checking with semantic comparison, release notes rendering, and direct installation:
<p align="center">
  <img src="docs/assets/update-window.png" width="580" alt="Osprey In-App Update Service">
</p>

### 12. Resource Overview

Open **Resource Overview…** from the menu, click the grid in the widget title bar, or enable the optional dashboard button in the menu bar. The Overview tab comes first. Its eight cards open the corresponding resource details. Right-click a card for its contextual command. The chart beside a widget section opens that section directly. To dismiss a popover, click outside, click its anchor again, press Escape or use the close button.

- **CPU** shows user, system and idle time, every logical core, load averages and the busiest processes. A process using one full core reads 100%. Temperature and nominal CPU frequency appear when macOS supplies them.
- **Memory** shows the footprint of the largest accessible processes, memory pressure, swap and a breakdown of physical memory.
- **Power** shows charge, health, cycles, reported adapter rating, voltage, signed battery current and power flow, and remaining, full and design charge capacity when available. **Processes** combines CPU and memory rankings. In either ranking, click the × beside a process and choose **Quit** or **Force Quit**. Osprey checks the process start time before sending the signal.
- **GPU** shows device and engine utilization where the driver exposes counters. The client list ranks processes by open GPU connections. GPU utilization sampling runs while the panel is open. Its client list refreshes at most once per ten seconds. Connection counts and engine utilization are labeled separately.
- **Thermals** shows the macOS thermal state, available CPU, GPU and battery temperatures. Each sensor has a time-stamped trend with its current reading and sampled minimum and maximum. A sensor without a reading is identified below the charts. The temperature item in the menu bar opens this view directly.
- **Network and disk** show current rates, peaks, averages and bytes transferred during the monitoring session. Network details include interface addresses and traffic. Disk details include recent read and write graphs, capacity and available space on mounted local volumes.

<p align="center">
  <img src="docs/assets/system-overview.png" width="395" alt="Osprey system dashboard with clickable resource cards">
  <img src="docs/assets/resource-overview.png" width="395" alt="Osprey CPU overview showing system and user activity, load averages and processes on Apple M5">
</p>

<details>
<summary>More resource screenshots</summary>

<p align="center">
  <img src="docs/assets/overview-memory.png" width="370" alt="Memory overview in Osprey">
  <img src="docs/assets/overview-gpu.png" width="370" alt="GPU overview in Osprey">
</p>

<p align="center">
  <img src="docs/assets/overview-power.png" width="370" alt="Power overview in Osprey">
  <img src="docs/assets/overview-processes.png" width="370" alt="Processes overview in Osprey">
</p>

<p align="center">
  <img src="docs/assets/overview-network.png" width="370" alt="Network overview in Osprey">
  <img src="docs/assets/overview-disk.png" width="370" alt="Disk overview in Osprey">
</p>

<p align="center">
  <img src="docs/assets/overview-thermals.png" width="370" alt="Thermals overview in Osprey">
</p>

</details>

The refresh setting controls live CPU and transfer metrics. Background SMART scans run about once per minute, and every ten seconds while the SMART inspector is open or a drive reports overheating. Manual refreshes and disk changes trigger a scan. Changing the refresh interval keeps session totals and history intact.

### 13. CPU and GPU Stress Tests

Open **Stress Tests…** from the menu bar. Click **Run** beside a CPU group or Metal device, then **Stop** to finish early. Each run lasts up to 60 seconds. Closing the window stops its workloads. CPU profiles use the physical core count for each performance level reported by macOS and request a scheduling priority. macOS controls core placement. Macs without named core groups get a general CPU test.

**Session summary** counts the available profiles whose latest run reached its time limit. It names profiles that failed, stopped early, are still running, have not run, or are unavailable. The summary flags profiles that ended under serious or critical thermal pressure. Each CPU and Metal result includes a short conclusion. Failed runs include the error, and stopped runs retain their partial measurements.

**Latest results** keeps the last run for each profile until Osprey quits. Each report shows the outcome, elapsed time, total CPU iterations or completed Metal dispatches, average throughput and the initial and final system thermal states. Reports include average and peak system-wide CPU activity over complete sampling intervals, the sample count, and peak sampled CPU temperature when a sensor reading arrived during the run. GPU throughput includes initialization time. Completion describes this workload over the measured interval.

<p align="center">
  <img src="docs/assets/stress-tests.png" width="500" alt="Osprey session summary and individual conclusion after a CPU stress test">
</p>

---

## Key Capabilities

- **Unified System Telemetry & Composite Health Score**:
  - Live composite health score (0-100) combining CPU thermal stress, memory saturation, storage fill, and battery degradation.
  - Full-width system vitals header (SoC chip brand, total physical RAM, OS version, kernel uptime).
- **CPU & Core Load Telemetry**:
  - Global CPU utilization, load averages (1m / 5m / 15m), CPU temperature (AppleSMC on macOS – app and CLI, hwmon on Linux), top-3 busiest cores breakdown, and live historical sparkline trend.
- **Memory Pressure & Architecture**:
  - Used, free, cached, and available memory with clean byte formatting and visual load bars.
  - One-click memory purge to flush inactive file system memory buffers.
- **Deep Storage S.M.A.R.T. Engine**:
  - Root volume filesystem usage and live disk I/O read/write transfer rates.
  - Direct Apple Fabric NVMe Log Page 0x02 decoding: percentage used / wear level, spare capacity %, host bytes read/written (TBW), composite temperature, power-on hours, and unsafe shutdowns.
  - External USB, Thunderbolt, and SATA physical drive auto-discovery and sequential/random 4K benchmark engine.
- **Power & Real-Time Energy Flow**:
  - Charge level %, health percentage, state (Charging, Discharging, AC Idle), lifetime cycle count, pack voltage (mV), and battery temperature.
  - Real-time instant wattage calculation: (Voltage * Amperage) / 1,000,000 for precise live energy draw in Watts.
  - Low Power Mode detection and reported charging adapter details.
  - Text and JSON battery report exporter.
- **Hardware Thermal Matrix & Fan Tachometers**:
  - Available CPU, GPU, battery and primary drive temperature readings.
  - Fan count and actual RPM on Macs that expose SMC fan keys.
- **Network I/O & Active Sockets Inspector**:
  - The desktop widget shows the primary route, local IP, router and a separate Wi-Fi IP when another interface carries the default route. Rates and session totals cover all monitored interfaces. The widget also shows the current route interface’s MAC address and Wi-Fi signal strength in dBm when available. If the radio omits RSSI, the widget uses the Wi-Fi driver’s link quality rating when reported. Settings > Hide widget network identifiers masks IP and MAC addresses and hides the Wi-Fi name.
  - Active network connections and listening sockets monitor with search, state filters, and 1-click process termination.
- **Usage History & Telemetry Export**:
  - Retrospective 1h/6h/24h usage scrubber for CPU, memory, and top processes.
  - Full CSV and JSON history export with custom timeframes.
- **System Degradation & Reboot Advisory Engine**:
  - Real-time detection of virtual memory swap accumulation (e.g., > 3 GB / > 8 GB paged to SSD).
  - Continuous kernel uptime tracking (> 14 / > 28 days) and memory compressor load evaluation.
  - Headroom monitoring on APFS boot container (< 18% / < 12% free space).
  - Clear actionable guidance: alerts when a quick restart will flush swap files, restore unified memory bandwidth, and reduce SSD write fatigue.
  - Native macOS Notification Center alerts via `osprey notify` or HUD 1-click trigger.
- **Native Desktop Floating HUD & App Bundle**:
  - Native borderless, translucent Cocoa window with Apple Design aesthetics living right on the desktop.
  - Zero browser chrome, zero URL bars, zero tab clutter.
  - Sizing presets (`S`, `M`, `L`, `XL`) to switch between compact vitals and comprehensive multi-section diagnostics.
  - Resizing: the right edge widens the columns; the bottom edge or the corner zooms the whole widget proportionally (70–200 %, also via `−`/`+`). The height always fits the content exactly – nothing is clipped, no empty gaps. Double-click the bottom edge or the corner to reset to 100 %.
  - Instant Activity Monitor launch on clicking CPU, Memory, or Disk section headers.
  - Standalone macOS `.app` bundle builder (`make app` creates `dist/Osprey.app` with Retina `AppIcon.icns`).
- **Zero Runtime Dependencies**:
  - Single self-contained Rust CLI binary (~2.5 MB) with the web dashboard assets embedded.
  - Optional: `smartctl` (smartmontools) for S.M.A.R.T. data on Linux and external drives; reading S.M.A.R.T. on Linux usually needs `sudo`.


---

## Architecture

For detailed cross-platform design, Linux kernel abstractions, and macOS Cocoa windowing, see [Architecture & System Design](docs/architecture.md).

```mermaid
flowchart TD
    subgraph HostSystem [Host Hardware & OS]
        NVMe[Apple Silicon NVMe / SATA Storage]
        Batt[Battery Controller / IOKit]
        Sys[Kernel / Sysctl / Sysinfo Subsystem]
        Net[Network Interfaces & Routing Table]
    end

    subgraph OspreyCore [Osprey Telemetry Core]
        Scan[Topology Scanner: diskutil / sysfs]
        Smart[S.M.A.R.T. Engine: Log Page 0x02 Parser]
        BattEngine[Battery Collector: ioreg / sysfs]
        SysEngine[Vitals & Process Engine: sysinfo]
        NetEngine[Network I/O Monitor]
        HealthEngine[Composite Health Score Evaluator]
    end

    subgraph Interfaces [Presentation Layer]
        CLI[Terminal CLI: ANSI Dashboard & Live Top]
        Widget[Desktop HUD: Interactive Desktop HUD Server]
        Report[S.M.A.R.T. Diagnostic Report Generator]
        API[Embedded HTTP REST & Metrics Endpoints]
    end

    HostSystem --> OspreyCore
    OspreyCore --> Interfaces
```

---

## Installation & Quick Start

### Option 1: Direct Download (Pre-built GitHub Releases) – Recommended

Pre-compiled standalone packages are available for macOS and Linux on [GitHub Releases](https://github.com/kraloveckey/osprey/releases/latest).

#### Which package should I download?

| Release File | Operating System | Architecture | What is inside & How to use |
| :--- | :--- | :--- | :--- |
| **`Osprey-macOS-arm64.zip`** | **macOS 14+** | **Apple Silicon (M1 / M2 / M3 / M4 / M5)** | **Full native macOS desktop app (`Osprey.app`)**.<br>Includes the floating desktop HUD widget, menu bar status item, visual inspectors (S.M.A.R.T., Battery, Thermals, Network, Processes, Disk Cleaner, Storage Benchmark), and bundled CLI tool.<br>👉 **Installation:** Download, double-click to unzip, and drag `Osprey.app` into your `/Applications` folder. |
| **`osprey-macos-arm64.tar.gz`** | **macOS** | **Apple Silicon (aarch64)** | **Standalone terminal CLI binary (`osprey`)**.<br>Designed for terminal telemetry, background scripts, cron jobs, and interactive `osprey top` monitoring without launching the GUI desktop app.<br>👉 **Installation:** `tar -xzvf osprey-macos-arm64.tar.gz && sudo mv osprey /usr/local/bin/` |
| **`osprey-macos-x86_64.tar.gz`** | **macOS** | **Intel (x86_64)** | **Standalone terminal CLI binary (`osprey`)**.<br>For older Intel-based Mac machines.<br>👉 **Installation:** `tar -xzvf osprey-macos-x86_64.tar.gz && sudo mv osprey /usr/local/bin/` |
| **`osprey-linux-x86_64.tar.gz`** | **Linux** | **x86_64 (GNU/Linux)** | **Standalone terminal CLI binary (`osprey`)**.<br>For Linux distributions (Ubuntu, Debian, Fedora, Arch, CentOS, openSUSE, etc.). Provides NVMe/ATA S.M.A.R.T. health (via `smartctl`), CPU temperature from hwmon, battery health, and system telemetry in the terminal.<br>👉 **Installation:** `tar -xzvf osprey-linux-x86_64.tar.gz && sudo mv osprey /usr/local/bin/` |
| **`osprey-linux-arm64.tar.gz`** | **Linux** | **arm64 / aarch64 (GNU/Linux)** | Same CLI for ARM machines (Raspberry Pi 4/5 with 64-bit OS, Ampere/Graviton servers, Linux VMs on Apple Silicon).<br>👉 **Installation:** `tar -xzvf osprey-linux-arm64.tar.gz && sudo mv osprey /usr/local/bin/` |

#### One-Liner Quick CLI Installation:

**macOS (Apple Silicon):**
```bash
curl -sSL https://github.com/kraloveckey/osprey/releases/latest/download/osprey-macos-arm64.tar.gz | tar -xz && sudo mv osprey /usr/local/bin/
osprey scan
```

**Linux (x86_64 or arm64 – picked automatically):**
```bash
ARCH=$(uname -m | sed 's/aarch64/arm64/')
curl -sSL "https://github.com/kraloveckey/osprey/releases/latest/download/osprey-linux-${ARCH}.tar.gz" | tar -xz && sudo mv osprey /usr/local/bin/
osprey scan
```

### Option 2: Homebrew (macOS, CLI also on Linux)

Use the Osprey repository as a Homebrew tap:

```bash
brew tap kraloveckey/osprey https://github.com/kraloveckey/osprey.git

# Desktop app and bundled CLI on Apple Silicon
brew install --cask kraloveckey/osprey/osprey

# Standalone CLI on macOS or Linux
brew install --formula kraloveckey/osprey/osprey
```

The release includes `osprey-homebrew.tar.gz` with the formula and cask pinned to that version and its package checksums.

### Option 3: Build from Source

#### Prerequisites
- macOS 14+ (Apple Silicon or Intel) or Linux (x86_64 / aarch64)
- Rust 1.80+ (`cargo`) and Xcode 15+ (for macOS app bundle)

```bash
git clone https://github.com/kraloveckey/osprey.git
cd osprey

# Build native macOS app bundle (dist/Osprey.app):
make app
open dist/Osprey.app

# Or compile optimized standalone Rust CLI binary (target/release/osprey):
cargo build --release
```

---

## CLI Usage Cheatsheet

### 1. High-Level System & Hardware Scan
Display the unified system header, CPU, memory, disk, network, power, physical drive S.M.A.R.T. status, and top processes:
```bash
./target/release/osprey scan
```

### 2. Live Updating Terminal Monitor (`top` Mode)
Launch interactive terminal monitoring refreshed every 1 second with live bars and status indicators:
```bash
./target/release/osprey top
```

### 3. Detailed S.M.A.R.T. Telemetry for Specific Disk
Inspect detailed S.M.A.R.T. attributes and health registers for an internal or external drive:
```bash
./target/release/osprey info disk0
```

### 4. Battery Health & Degradation Telemetry
Display cycle count, full charge capacity vs. design capacity, pack voltage, and charging state:
```bash
./target/release/osprey battery
```

### 5. Standardized Diagnostics Text Report
Export a diagnostics report matching standardized storage diagnostics specifications:
```bash
./target/release/osprey report > disk_health_report.txt
```

### 6. System Degradation Check & Desktop Notification
Check whether the system needs attention and send a desktop notification (macOS Notification Center, or `notify-send` on Linux):
```bash
./target/release/osprey notify
```
- **macOS:** swap paged to the SSD, long uptime, low boot-volume space, an oversized WindowServer.
- **Linux:** disk-backed swap relative to RAM, nearly full zram, low root-filesystem space, and pending updates that need a reboot (`/var/run/reboot-required`). Long uptime alone is not flagged, and memory/disk pressure is reported as "free resources", not "reboot".
- Exit code: `0` all good, `1` advisory, `2` reboot recommended, so it works from cron or a systemd timer on headless machines.

### 7. Machine-Readable JSON Telemetry Stream
Output full structured telemetry for pipeline ingestion or monitoring integrations:
```bash
./target/release/osprey json
```

### 8. Native Floating Desktop HUD Widget
Launch the local dashboard server (macOS: opens as an app-style window in Chrome/Brave if installed, otherwise the default browser; Linux: opens the default browser via `xdg-open`). The server binds to `127.0.0.1` by default and sends no CORS headers, so other websites cannot read your telemetry:
```bash
./target/release/osprey widget
# or simply:
./target/release/osprey
```

Available widget options:
- `--port <PORT>`: Specify local port (default: 4242).
- `--host <HOST>`: Specify bind address (default: 127.0.0.1).
- `--no-open`: Run server in background without launching widget window.

### 9. Build Standalone macOS .app Bundle
Compile and assemble `dist/Osprey.app` with native Retina icon:
```bash
make app
open dist/Osprey.app
```

---

## Test Verification

Run the test suite:
```bash
cargo test
```

The unit tests cover NVMe Log Page 0x02 decoding, ATA S.M.A.R.T. parsing, byte/rate unit formatting, diagnostics text export, composite health score calculations, reboot advisory evaluation, and Linux block-device filtering. CI runs them on macOS, Linux x86_64 and Linux arm64. On macOS, `swift test --package-path macos` also checks per-core tick rollover, transfer accounting, CPU workload cancellation and Metal execution when a device is available.

---

## License

Distributed under the [MIT License](LICENSE). Copyright (c) 2026 kraloveckey.

