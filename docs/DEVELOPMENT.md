# Development Guide

**Maintainer:** Amirali Yazdani

## Repository layout

```text
Sources/
├── MPWinCore/             Lexer, parser, AST, loader, evaluator, machine, debugger snapshots
├── MultiPascalMac/        SwiftUI/AppKit app, preferences, editor, focused view files
└── mpwin/                 Command-line runner
Tests/MPWinCoreTests/      Core regression, semantic and golden-program tests
Tests/Golden/              Exact expected output for each bundled sample
Samples/                   MPWin source programs and input fixtures
Scripts/                   Golden-output, CLI integration and benchmark scripts
docs/                      Architecture, timing, samples, compatibility, screenshots, distribution
.github/workflows/         CI matrix and tag-triggered release pipeline
```

## Local workflow

From the repository root:

```sh
swift test
swift build -c release
swift run mpwin Samples/HelloParallel.mpf
swift run mpwin Samples/ParallelMatrixMultiplication.mpf
swift run mpwin Samples/RankSortParallel.mpf --input Samples/RankSortParallel.in
```

When changing parser or runtime behavior, add a focused regression test in `Tests/MPWinCoreTests/` before changing the implementation. Keep regression tests near the feature under test. The sample corpus has exact golden files in `Tests/Golden/`; `GoldenProgramTests` exercises the core directly, while `Scripts/check-golden.sh` exercises the CLI. `Scripts/check-cli.sh` covers structured CLI modes and legacy text decoding. `Scripts/benchmark.sh` measures interpreter host time on two small deterministic programs; those host-time values are not simulated MPWin timing metrics. Prefer observable output and diagnostics over private implementation details.

## Core execution pipeline

1. `Parser.swift` tokenizes and parses source into the syntax representation.
2. `Syntax.swift` and `AST.swift` define diagnostics and syntax-tree structures.
3. `Loader.swift` performs the currently implemented compile-time semantic checks and lowers the parsed program into the internal instruction representation. This is not yet a complete typed-IR resolver; some name/type checks remain in the runtime.
4. `Evaluator.swift` evaluates expressions, performs remaining runtime name/type checks, and accesses values.
5. `Machine.swift` simulates processes, virtual processors, scheduling, communication, breakpoints, and execution state.
6. `DebuggerIntrospection.swift` exposes read-only variable snapshots, non-consuming channel queue/receiver snapshots and safe watch-expression evaluation.
7. `Timing.swift` contains configurable operation costs used by the simulator.
8. `MultiPascalMac/` presents core and debugger state through the native macOS interface; `mpwin/` exposes the CLI options `--check`, `--json`, `--trace`, and `--stats` for automation and diagnostics.

## Error handling and limits

Runtime arithmetic and resource boundaries should produce diagnostics, not unchecked host-language traps or unbounded allocations. The current safety ceilings and implementation deviations are documented in `COMPATIBILITY.md`. `Machine` is a mutable deterministic simulator and must only be accessed by one execution context at a time; callers may move it between contexts only after the prior operation has completed. The type is not internally synchronized.

## Native UI verification

The editor and interface use AppKit and SwiftUI. The Linux test job can verify the cross-platform compiler core and CLI, but it cannot validate the active macOS UI. Before release, build and run on macOS and test editing, line-number scrolling, file operations, debugger stepping, breakpoints, variable/watch inspection, process selection, timeline navigation, all appearance/editor themes, and the Output pause banner. See `RELEASE_CHECKLIST.md` and `SCREENSHOT_GUIDE.md`.


### macOS keyboard shortcuts

The app keeps the MPWin-compatible shortcuts `⌘F9` (compile), `F9` (run), and `F7` (Step Into). To avoid requiring users to change macOS keyboard settings, the toolbar also exposes `⌘B` (compile), `⌘Return` (run), `⌘⇧Return` (Step Into), and `Esc` / `⌘.` (stop). Step Over is available from the toolbar and Debug/Run menu. On MacBook keyboards with default media-key behavior, use `Fn+F9` and `Fn+F7` for the unmodified function keys.
