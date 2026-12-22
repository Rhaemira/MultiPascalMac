# Multi-Pascal Mac

**A native macOS workbench for the MPWin / Multi-Pascal teaching language.**

Multi-Pascal Mac combines a Pascal-family source editor, compiler front end, interpreter, and deterministic multi-process / virtual-processor simulator in a single SwiftUI and AppKit application. It is designed for exploring how parallel programs are scheduled, synchronized, and executed—not for benchmarking native CPU threads.

<p align="center">
  <a href="https://github.com/Rhaemira/MultiPascalMac/releases/latest"><strong>Download the latest release</strong></a>
  ·
  <a href="https://github.com/Rhaemira/MultiPascalMac/releases">All releases</a>
  ·
  <a href="docs/DISTRIBUTION.md">Build from source</a>
</p>

<p align="center">
  <a href="https://github.com/Rhaemira/MultiPascalMac/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/Rhaemira/MultiPascalMac/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/License-MIT-blue.svg"></a>
  <img alt="Platform: macOS 14+" src="https://img.shields.io/badge/platform-macOS%2014%2B-lightgrey">
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-orange">
<p align="center">
  <img src="docs/screenshots/01-workspace.png" alt="Multi-Pascal Mac Workspace" width="850">
</p>

**Maintainer:** Amirali Yazdani · **Platform:** macOS 14 or later · **Version line:** 1.1.0 development

> **Architecture:** The automated release workflow currently produces an Apple Silicon (arm64) DMG. The CI matrix also builds the app on an Intel macOS runner, but a separate Intel DMG is not yet published. Intel Macs can build the project from source natively.

## What it includes

### A focused programming workspace

- Native source editor with themed line-number gutter, syntax highlighting, breakpoints, search, and source-line navigation.
- Eight editor color themes: **Xcode Dark**, **Xcode Light**, **Midnight**, **Nord**, **Dracula**, **Monokai**, **Solarized Dark**, and **Solarized Light**.
- Independent **System / Light / Dark** application appearance and **Blue / Purple / Emerald / Rose / Amber / Graphite** accent choices. Preferences persist between launches.
- Minimalist unified macOS toolbar with subtle Liquid Glass status pills (macOS 26+, with translucent material fallback on macOS 14–15), translucent hairline-separated Inspector (`⌘⌥I`), categorized Samples menus, and quick Copy/Save Log actions.
- Configurable editor font family and size, with ⌘+ / ⌘− zoom shortcuts and ⌘0 reset.

<p align="center">
  <img src="docs/screenshots/02-debugger.png" alt="Debugger" width="420">&nbsp;
  <img src="docs/screenshots/03-processes.png" alt="Processes" width="420">
</p>
<p align="center">
  <img src="docs/screenshots/04-activity.png" alt="Activity" width="420">&nbsp;
  <img src="docs/screenshots/05-settings.png" alt="Settings" width="420">
</p>

### Debug and inspect execution

- Compile, Run, Stop, Continue, **Step Into**, and **Step Over**.
- Source breakpoints with per-line hit counts.
- A process-aware pause indicator, for example: `Paused · Line 6 · Process P3 · Processor 2`.
- Variable snapshots, non-consuming channel queue/receiver state, and saved watch expressions for the selected process. Watch evaluation is read-only: routine calls and channel reads are deliberately not evaluated.
- Process selection shared between the Processes inspector, debugger variables, and Activity filtering.
- Processor workload graphs sourced from per-processor simulator counters, with every configured processor retained (including idle processors) and delayed intervals separated from busy work.
- Processor activity timelines with selectable events that follow the corresponding process and source line. Delay intervals use processor-local virtual clocks; the timeline is not a globally synchronized wall-clock trace. Workload percentages are relative to the busiest simulated processor, not host CPU utilization.
- In-app accent colors, editor theme/font preferences, and ⌘+ / ⌘− font-size shortcuts are independent of the macOS-wide accent preference.
- A one-click jump back to the currently paused source statement.

### Explore the MPWin model

- MPWin constructs including `FORALL`, `FORK` / `JOIN`, grouping, processor placement, ports, channels, and spinlocks.
- Integer, real, Boolean, and character values; arrays, records, pointers, named types, procedures, and functions within the implemented dialect.
- `READ` / `READLN` from the input panel or a file.
- Topology-aware communication delays, scheduling policies, timing parameters, process trees, event traces, and virtual-time metrics.
- A command-line runner for repeatable examples and automated smoke tests.

## Get started

### Download

Use the [latest GitHub Release](https://github.com/Rhaemira/MultiPascalMac/releases/latest) to download the DMG. A release is expected to include a SHA-256 checksum alongside the disk image. For public distribution, prefer a Developer ID-signed and notarized build; unsigned CI packages are development artifacts and may trigger Gatekeeper warnings.

### Build and run from source

Requirements: **macOS 14 Sonoma or later** and Xcode with a Swift 6-capable toolchain.

1. Clone or download this repository.
2. Open `Package.swift` in Xcode.
3. Select the `MultiPascalMac` scheme and **My Mac** as the run destination.
4. Build and run.

The app bundle and DMG scripts are macOS-only. The `MPWinCore` library, CLI runner, and core tests can also run on Linux; a Linux build cannot validate AppKit or SwiftUI behavior.

## Included examples

| Sample | Category | What it demonstrates | Expected program output |
| --- | --- | --- | --- |
| `HelloParallel.mpf` | Basics | Minimal `FORALL` program | `1 64` |
| `ParallelMatrixMultiplication.mpf` | Basics | Row-parallel 8×8 matrix product | Checksum `2688` |
| `Processors.mpf` | Basics | Explicit `@` processor placement | `0 3` |
| `ReadExample.mpf` | Basics | `READ` / `READLN` | `Value=42` |
| `RankSortParallel.mpf` | Parallel Sorts | Parallel RankSort with file input | `1 2 3 3 5 7 8 9` |
| `MergeSortParallel.mpf` | Parallel Sorts | Recursive `FORK` / `JOIN` parallel merge sort | `1 3 7 11 15 19 28 42 55 64 80 99` |
| `QuickSortParallel.mpf` | Parallel Sorts | Recursive `FORK` / `JOIN` parallel quicksort | `2 5 8 13 21 32 34 44 51 64 77 89` |
| `OddEvenSortParallel.mpf` | Parallel Sorts | Lockstep `FORALL` odd–even transposition sort | `9 12 18 27 45 61 73 84` |
| `BitonicSortParallel.mpf` | Parallel Sorts | Batcher bitonic sorting network on `Hypercube(3)` | `5 14 18 29 37 62 88 91` |
| `ShearSortParallel.mpf` | Parallel Sorts | 2D mesh snake-order sort on `Mesh2(4)` | 4×4 snake grid `1..16` |
| `WorkerPoolDynamic.mpf` | Worker Pools | Dynamic 1-for-1 `FORK` / `JOIN` pool + `Spinlock` | `6 21 45 78 120 171 231 300` |
| `WorkerPoolChannels.mpf` | Worker Pools | Master–worker pool on `Star(4)` with channels | `Jobs=6 SumOfSquares=91` |
| `Channels.mpf` | Channels | Channel communication (`FORK` + `JOIN`) | `42` |
| `PipelineChannels.mpf` | Channels | 4-stage linear channel pipeline on `Line(4)` | `19 27 35 43` |

See [`docs/SAMPLE_EXPECTED_OUTPUTS.md`](docs/SAMPLE_EXPECTED_OUTPUTS.md) for complete commands and expected output. Program output is written to standard output. Use `--stats` to write performance statistics to standard error; use `--trace` for processor activity events. Values depend on the configured simulator timing model. [`docs/BENCHMARKS.md`](docs/BENCHMARKS.md) records host-time measurements for the interpreter, distinct from simulated performance metrics.

## Command-line runner

From the repository root:

```sh
swift build -c release
swift run mpwin Samples/HelloParallel.mpf
swift run mpwin Samples/RankSortParallel.mpf --input Samples/RankSortParallel.in
```

Options:

```text
--input <file|->       Read READ/READLN input from a file or standard input
--time-limit <n>       Stop when simulated time reaches n
--policy <policy>      round-robin, random, or shortest-job-first
--seed <n>             Set the scheduler/variation seed
--free                 Disable simulated timing costs
--check                Parse and compile without executing
--json                 Emit output, metrics, outcome, diagnostics and trace as JSON
--trace                Write processor activity events to standard error
--stats                Write performance statistics to standard error
-h, --help             Display command-line help
```

## Test and validate

```sh
swift test
swift build -c release
Scripts/check-golden.sh .build/release/mpwin
Scripts/check-cli.sh .build/release/mpwin
Scripts/benchmark.sh .build/release/mpwin
```

GitHub Actions runs the core tests, builds all three SwiftPM products, compares every bundled sample against exact golden files, verifies CLI modes, and packages an unsigned DMG on `macos-26-intel` on every push and pull request (with optional `macos-26` Apple Silicon runs via `workflow_dispatch` and tag releases). The app's deployment target remains macOS 14; see [`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md) and [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) for the runtime validation boundary.

Before publishing a release, also run the macOS GUI checklist in [`docs/RELEASE_CHECKLIST.md`](docs/RELEASE_CHECKLIST.md), including appearance/theme switching, debugger controls, editor focus, and window resizing.

## How parallelism is modeled

The machine is a **deterministic, single-threaded interpreter/simulator**. It schedules several simulated processes across virtual processors and estimates parallel elapsed time from each processor's modeled workload. It does **not** create one native operating-system thread per simulated processor.

Processor activity and speedup represent simulated cost units—not host CPU utilization or measured native parallel speed. The timing model has not been fully calibrated against the original Windows MPWin executable.

## Architecture and language compatibility

- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) — component diagram and execution flow.
- [`docs/COMPATIBILITY.md`](docs/COMPATIBILITY.md) — supported constructs, known limits, and validation scope.
- [`docs/TIMING_MODEL.md`](docs/TIMING_MODEL.md) — configurable costs, virtual clocks, communication hop rules and scheduling estimates.
- [`docs/MPWinSpec.md`](docs/MPWinSpec.md) — recovered language and runtime notes, with source references.
- [`docs/COMPILER_CHOICES.md`](docs/COMPILER_CHOICES.md) — research into possible external compiler components.
- [`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md) — project structure and development commands.

Multi-Pascal Mac implements a documented subset of the MPWin / Multi-Pascal dialect. It is not a general-purpose compiler for every Pascal dialect, and compatibility with every historical MPWin program is not guaranteed. Enumerated types, subrange types, sets, packed arrays, variant records, files, and string variables are outside the recovered subset. String literals and output are supported. Safety limits currently cap simulated storage at 1,000,000 words and process creation at 10,000 processes.

## Build a DMG

On macOS:

```sh
chmod +x BuildMacApp.command PackageDMG.command
./PackageDMG.command
```

The output is `dist/Multi-Pascal-Mac-1.1.0-Amirali-Yazdani.dmg` by default. Override the version with `VERSION=1.2.0 ./PackageDMG.command`. A local build is unsigned unless signing variables are configured. See [`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md) for manual signing/notarization and the automated tag-triggered release workflow.

## Privacy, license, and citation

Source code and input are processed locally; the current implementation does not include analytics or telemetry. See [`PRIVACY.md`](PRIVACY.md).

Original code in this repository is released under the MIT License; see [`LICENSE`](LICENSE). The implementation is a clean-room reimplementation informed by the historical MPWin documentation and examples referenced in [`docs/MPWinSpec.md`](docs/MPWinSpec.md). The original MPWin application and its manuals are not included.

For academic citation, see [`CITATION.cff`](CITATION.cff).

Copyright © 2026 Amirali Yazdani.
