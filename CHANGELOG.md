# Changelog

**Maintainer:** Amirali Yazdani

Notable project changes are recorded here. The 1.1.0 section describes the current development/release-candidate source state; it does not claim that a GitHub release has already been published.

## UI refinement — November 5, 2026

### Activity graphs

- The Activity screen now defaults to the complete processor view; debugger process selection no longer silently reduces the graph to one process.
- All configured processor lanes are retained, including idle processors. A focused-process filter is now an explicit user choice.
- The workload bars use the simulator's per-processor busy-cost counters. When all configured costs are zero, the graph falls back to actual instruction counts instead of labeling every processor idle.
- Selected-process workload excludes `Duration` and channel-delivery waiting intervals; the timeline displays those delays separately from instruction work and context-switch overhead. Recent-event rows use the same distinct delay color and description.
- Graph percentages are explicitly relative to the busiest simulated processor, not native CPU utilization. Timeline placement now consistently uses each processor's virtual clock (including waits); the common numeric axis is not a globally synchronized wall-clock axis.
- When the 50,000-event trace cap is reached, the selected-process graph explicitly warns that its event-derived counts and totals may be partial.

### Appearance and editor controls

- Removed manually applied Liquid Glass button styles from the macOS 26 toolbar. The system toolbar now supplies its native treatment; the app no longer layers custom glass effects onto controls or dense content cards.
- Replaced the custom translucent header treatment with a clean title/toolbar surface and kept editor, output, metrics and inspector content opaque for legibility.
- Made the selected in-app accent palette the source for the primary UI accent instead of `Color.accentColor` / the macOS-wide accent preference.
- Added persistent editor font family and size settings, plus ⌘+ / ⌘− shortcuts and ⌘0 to reset the font size.
- Added a processor-distribution regression test covering the full per-processor statistic arrays.

## 1.1.0 — Development

### Interface and preferences

- Added persistent System / Light / Dark application appearance, independent of the editor theme.
- Added Xcode Dark, Xcode Light, Monokai, and Solarized Dark editor themes, plus Blue, Purple, Emerald, and Graphite accent colors.
- Uses a unified native SwiftUI toolbar on macOS 26; the system supplies the Liquid Glass treatment to its controls. macOS 14–25 uses a compact native-control fallback.
- Kept editor and console content surfaces opaque for readable source code and output.
- Split the former monolithic `Views.swift` into `ContentViews.swift`, `ExecutionViews.swift`, and `AuxiliaryViews.swift`.

### Debugging and simulation

- Added process-aware pause identity and a visible pause banner with source line, process, and processor context.
- Added breakpoint hit counters, process-specific variable snapshots, saved watch expressions, and non-consuming channel queue/receiver snapshots in the watch inspector.
- Made watch evaluation read-only and disabled routine calls and channel reads to avoid changing execution state during inspection.
- Added Step Over while retaining Step Into, and fixed continuation after stepping over a routine call.
- Connected process selection to debugger variables and Activity filtering; timeline-event selection follows the process and source line.
- Added a jump-to-current-execution action in the Output pane.

### Core correctness and hardening

- Fixed debugger Continue after breakpoints on source statements lowered into multiple VM instructions: resuming skips the remainder of the paused source line and can still re-hit it after control leaves and returns.
- Fixed parallel breakpoints on FORALL/FORK headers: synthetic `spawnEnd` instructions retain source mapping for traces but no longer trigger a breakpoint once per child process.
- Added regression coverage for generated FOR-loop instructions, repeated loop-line breakpoints, multiple breakpoint lines, Step-then-Continue, Step Over, watch-expression safety, and FORALL/FORK child completion markers.
- Continue is enabled only for resumable debugger pauses or a completed Step; after completion, deadlock, runtime error, or time-limit termination, users are directed to run again instead of reusing a terminal machine.
- Added safeguards for arithmetic overflow, pathological memory declarations, pointer indexes, and excessive process creation.

### Packaging and project presentation

- Added a tag-triggered GitHub Actions release workflow that tests, builds, verifies exact sample outputs and CLI modes, packages a DMG, calculates SHA-256, and creates a GitHub Release.
- Expanded CI across macOS 15 and macOS 26 and added expected outputs for every bundled sample.
- Added `CITATION.cff`, an architecture diagram, screenshot capture guidance, and updated distribution/release instructions.
- Updated DMG naming and app bundle metadata to use semantic version `1.1.0` by default.

## Earlier 1.1 development work

- Added a native source editor with a shared scroll view and line-number ruler.
- Improved syntax diagnostics, statement/declaration separator validation, and final program-period checks.
- Expanded support and regression tests for ordinal values, FORALL grouping, channels, processor placement, and simulated activity traces.
- Added processor activity history with instruction and context-switch events.
- Added a custom application icon and DMG packaging scripts.
- Clarified the distinction between simulated parallel elapsed time and native CPU performance.
- Fixed READ/READLN input handling across lines, EOF after the last line, and CRLF input.
- Fixed uninitialized procedure locals, VAR parameters bound to a caller's local variable, and NEW on a non-nil pointer.
- Parameterless functions can now be called without parentheses.
- Stop now interrupts endless loops inside functions and works after Continue from a breakpoint.
- Step runs off the main thread, so a step into a non-returning function no longer freezes the app.
- A function that blocks (for example on a channel read) is no longer called a second time when its statement resumes; channel values already read by that statement are not read again, and WRITE no longer repeats output.

## 1.1.0 — Core, CLI and repository maintenance (November 4, 2026)

### Regression coverage and runtime fixes

- Added regression tests for `%SEQOFF` stepping, `Duration` elapsed time, function-body metrics/activity, Step/Run metric parity, topology hop costs, channel receiver ownership and queue overflow, shortest-job-first scheduling, compile-time semantic errors, one-time `CASE` subject evaluation, and CRLF source locations.
- Fixed the `%SEQOFF` scheduler path so a process is not lost when a single-step budget expires. `finish()` now diagnoses a live runnable process that is neither queued nor current instead of incorrectly reporting completion.
- Made repeated Step use the same scheduler-selected process until its slice expires or it blocks, and removed redundant slice decrementing on a normal run/requeue path.
- Added `Duration` wait intervals to processor virtual clocks and parallel elapsed-time reporting. `CLOCK` reads the calling processor's virtual clock.
- Added deterministic hop-distance link delays and receiver-side delayed availability for channel messages.
- Enforced a single channel receiver, rejected reads by unassigned processes, and report `CHANNEL BUFFER OVERFLOW` when the queue is full.
- Implemented deterministic shortest-job-first selection using the documented static remaining-bytecode estimate.
- Added compile-time semantic validation for the covered name, declaration, assignment, expression, call and Boolean-condition cases. This is an incremental checker, not the full typed-IR resolver in the roadmap.
- Lowered `CASE` through a dispatch operation so the subject is evaluated once; a no-match case without `ELSE` reports `UNDEFINED CASE`.
- Corrected `NEW` to initialize scalar, array and record pointer storage from the declared pointee type, removed the dead `Statement.halt` path, the unused parallel timing-cost helper, the stale Loader executable-line side channel, the evaluator's unreachable identifier case and type-alias-as-integer fallback, and unused call counters.
- Added a 256-character maximum `WRITE` field width and 32-decimal precision clamp. `READ` accepts real exponent notation; integer `READ` of a real token produces a clear invalid-integer diagnostic.

### CLI, tests and build tooling

- Added `mpwin --check`, `--json`, `--trace`, and `--stats`. Program output remains on stdout; statistics, trace and diagnostics go to stderr in text mode.
- Added UTF-8 decoding with Windows-1252 and Latin-1 fallbacks for source and input files.
- Added exact golden output files for all six bundled samples, a core XCTest golden runner, and `Scripts/check-golden.sh`, used by both CI and the release workflow.
- Added `Scripts/check-cli.sh` for JSON/trace output, stdout/stderr separation, structured diagnostics and CP1252 decoding. Added reproducible matrix-multiply and long-loop timing scripts plus a measured comparison in `docs/BENCHMARKS.md`.
- Split the original core test file into focused parser/lexer, semantic, parallel execution, timing/scheduling, channel, debugger, safety and input suites.
- Made the embedded Info.plist linker path absolute from `Package.swift` and changed `BuildMacApp.command` to copy the canonical `Sources/MultiPascalMac/Info.plist`, then update only the version keys.
- Added `docs/TIMING_MODEL.md`; updated compatibility, sample-output, development and README documentation to describe what the current code actually does.
- Merged the historical debugger Continue and UI audit records into this changelog and removed the standalone `BREAKPOINT_CONTINUE_FIX.md` and `UI_AUDIT_REPORT.md` files.

### Debugger Continue history (consolidated from the former fix note)

A source statement may lower into several internal instructions sharing one source line. Continue now suppresses duplicate breakpoint checks while the process remains on the paused source line, then allows that breakpoint to trigger again after control leaves and returns. Synthetic `spawnEnd` instructions keep their source mapping for traces but do not create repeated FORALL/FORK header stops. `RunOutcome.canResumeExecution` keeps Continue disabled for terminal outcomes. The corresponding regressions cover generated FOR instructions, loop-line re-entry, child completion, multiple breakpoint lines, and Step followed by Continue.

Manual macOS validation remains: pause on a multi-opcode FOR line, Continue, verify the loop completes once, then repeat for a FORALL header and verify that child termination does not retrigger the header breakpoint.

### UI implementation inventory (consolidated from the former audit report)

- `Views.swift` was separated into `ContentViews.swift`, `ExecutionViews.swift`, and `AuxiliaryViews.swift`.
- The UI includes persisted System/Light/Dark appearance, editor themes and accent choices, a macOS 26 native toolbar path with a material fallback, and opaque editor/output content surfaces.
- Debugger UI connects pause identity, variables, watches, breakpoint counts, process selection, Activity filtering and current-line navigation.
- These are source-level implementation notes, not proof of a completed GUI audit. Linux cannot type-check the active AppKit/SwiftUI branches against the macOS SDK, launch the app, or verify actual Liquid Glass rendering. Use `docs/RELEASE_CHECKLIST.md` and `docs/SCREENSHOT_GUIDE.md` on a Mac.

### Remaining roadmap work

- Complete typed IR and resolver replacement; remaining runtime name lookup/type inspection still exists.
- Move function bodies invoked inside expressions into the scheduler so they are preemptible and debugger-steppable.
- Replace interactive input replay/checkpoints with a blocking `BlockReason.input` and `Machine.provideInput(_:)` API.
- Model a visible `SPINNING` process state for contended locks and complete the requested per-process/channel inspection API details.
- Finish document-based app architecture, encoding/line-ending preservation, breakpoint shifting, editor diagnostics/completion, and the Phase 6 topology/activity visualizations and macOS 26 Liquid Glass design.
- Repeat host-time profiling on a developer Mac before making a public performance claim; the Linux comparison is mixed and is not evidence of an overall speedup.
