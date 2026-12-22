# Implementation report — specification-driven update

**Maintainer:** Amirali Yazdani  
**Date:** November 4, 2026  
**Package version line:** 1.1.0 development

This report records the work completed from the phased task. It distinguishes implemented behavior from work that remains; passing the Linux core suite does not mean that all six phases or the macOS UI acceptance criteria have passed.

## Phase status

| Phase | Status | Result |
|---|---|---|
| 1. Failing regression tests | Complete for the listed regression cases | Added the 11 focused regressions; each now passes. |
| 2. Static semantics | Partial | Compile-time validation for the requested common error classes, one-time `CASE` subject evaluation, pointer defaults, input and output-format hardening. Full typed IR/resolver is not implemented. |
| 3. Machine/debugger fidelity | Partial | Scheduler stepping, Duration metrics, processor clocks, channel receiver/capacity handling, topology hop cost, SJF estimate, and debugger snapshots improved. Function bodies remain inline; input replay and blocked lock waiting remain. |
| 4. CLI, tests and repository hygiene | Mostly complete | CLI modes, exact golden outputs, split tests, docs, timing notes, build-script cleanup and CI workflows added. macOS CI has been configured but not executed in this environment. |
| 5. App architecture and correctness | Not started | The app remains based on the current `MPWinAppModel` and custom file handling; it is not converted to `DocumentGroup` / `FileDocument`. |
| 6. Liquid Glass design | Not started | The Phase 6 precondition (Phases 1–5 complete) is not met. The requested redesign is therefore deliberately deferred. |

## Phase 1 — regression tests

The regression suite covers `%SEQOFF` single-step scheduling, `Duration` elapsed time, function-body metrics/activity, Step-vs-Run output and metric parity, topology hop costs, single channel receiver, queue overflow, shortest-job-first selection, compile-time semantic failures, one-time `CASE` subject evaluation, and CRLF diagnostics. All 11 pass in the final suite.

Additional tests cover real `READ` exponent notation, integer `READ` of a real token, Boolean conditions, unmatched `CASE`, output field limits, typed `NEW` storage for records/arrays, and non-consuming debugger channel snapshots.

## Phase 2 — implemented subset and remaining work

Implemented: incremental compile-time checks for unresolved names, duplicate declarations, invalid assignments, constant/loop-index writes, strict numeric assignment, operator and Boolean-condition types, call shape/arity/argument types, builtin arguments and channel usage; `CASE` subject dispatch executes once; `NEW` allocates flattened typed default storage; `WRITE` width/precision are capped; `READ` accepts exponent notation for reals and diagnoses integer input such as `3.5` clearly. Removed the specifically listed dead paths where they were present.

Not implemented: a complete binding resolver and typed IR with slot/global/routine indices; parse-time identifier normalization; elimination of runtime name lookup and `staticType`; a complete pass over every nested scope and statement; and performance-sensitive frame/scheduler data-structure refactoring. The code remains a hybrid AST/bytecode interpreter. See `COMPATIBILITY.md`.

### Benchmark result

The measurement is end-to-end CLI wall time (parse + compile + execute) with `--free`, not simulated timing and not native parallel speedup. The baseline is the previously supplied `MultiPascalMac-1.1.0-improved.zip`; both revisions were Release-built with Swift 6.2.1 on the same Linux x86_64 AMD EPYC 9V74 runner. Each row is a seven-run median after one warm-up:

| Benchmark | Previous ZIP | Updated source | Observed change |
|---|---:|---:|---:|
| 24×24 matrix multiplication (`FORALL`) | 0.193372 s | 0.222169 s | 14.9% higher |
| 200,000-iteration loop | 1.476432 s | 1.361807 s | 7.8% lower |

The result is mixed, not an overall speedup. These measurements are sensitive to shared-host scheduling and should be rerun on a developer Mac before making performance claims. Reproduce with `Scripts/benchmark.sh`.

## Phase 3 — implemented subset and remaining work

Implemented: `%SEQOFF` requeue correctness; live unscheduled processes are diagnosed rather than reported completed; Step follows the run queue without extra context switches; `Duration` contributes to processor clocks and `parallelTime`; deterministic per-processor clocks; topology hop distance delays receiver-side channel availability; channel receiver ownership and bounded queues; static remaining-bytecode SJF estimate; selected-process globals/locals and safe watch values; channel queue length/capacity/receiver snapshots. The Machine threading contract is documented and inspection occurs only after execution has returned.

Not implemented: function bodies invoked in expressions are still inline (they are timed/countable but not preemptible or breakpoint-steppable); input still uses replay/checkpoints rather than `BlockReason.input` / `provideInput(_:)`; spinlock contention blocks/wakes rather than exposing a true `SPINNING` interval; topology delay is not yet applied to process creation, remote `var` writes or process termination; congestion and processor variation are not modeled; hot-path and indexed-wait-list optimizations remain.

## Phase 4 — CLI, tests, docs and tooling

`mpwin` supports `--check`, `--json`, `--trace`, `--stats`, input files/stdin, scheduler policy, seed, free timing and time limits. Program text output stays on stdout; diagnostics, trace and optional text statistics go to stderr. Source and input decoding fall back from UTF-8 to Windows-1252 and Latin-1.

All six bundled samples have exact `Tests/Golden` files exercised through XCTest and `Scripts/check-golden.sh`. `Scripts/check-cli.sh` tests JSON/trace, stdout/stderr separation, semantic diagnostics and Windows-1252 handling. The former large test file is split by feature. The macOS app build copies the canonical `Info.plist`; the manifest derives the linker section path from `Package.swift`. `TIMING_MODEL.md`, `BENCHMARKS.md`, compatibility notes, architecture and repository documentation are updated.

CI is configured for `macos-15`, `macos-26` arm64 and `macos-26-intel`, with app-product build steps and an arm64 DMG package job. GitHub retired its hosted `macos-14` runner on November 2, 2026, so the deployment target (macOS 14) is not currently exercised on a hosted macOS 14 runner. See `DISTRIBUTION.md`.

## Test-count comparison

The previously supplied 1.1.0 ZIP had **88 XCTest cases** before this specification-driven pass. The final package discovers and passes **107 tests**: 95 in `MPWinCoreTests`, 11 in `PhaseRegressionTests`, and 1 in `GoldenProgramTests`. The final run has zero failures.

## Verification performed in this environment

- `swift test`: **107 tests passed, 0 failures** on Linux, Swift 6.2.1.
- `swift build -c release`: passed on Linux for package products and CLI.
- `Scripts/check-golden.sh .build/release/mpwin`: all six sample outputs matched exactly.
- `Scripts/check-cli.sh .build/release/mpwin`: JSON/trace, stdout/stderr separation, structured diagnostics and Windows-1252 source/input fallback passed.
- `Scripts/benchmark.sh .build/release/mpwin 7`: both benchmark programs completed with expected output.
- Bash scripts passed `bash -n`; benchmark Python passed `py_compile`; both workflow YAML files parsed.

Linux does not have the macOS SDK, SwiftUI or AppKit. Therefore the active macOS application code was not type-checked against the macOS SDK, launched, or visually tested. The CI configuration is intended to perform those checks after push, but no GitHub Actions run was available from this archive-only workspace.

## Decisions where the recovered specification leaves details open

- The default PacketSize is three values; the implementation uses this as channel queue capacity. This is explicit and test-covered, but the recovered spec does not define queue-capacity semantics in full.
- SJF uses a static remaining-bytecode estimate; loops are counted once, not predicted by runtime iteration count.
- Bus and star distances use deterministic simplified hop models. Shared memory has zero channel-link hops; line/ring/mesh/torus/hypercube use their geometric distances.
- `CLOCK` reads the calling process's processor-local virtual clock as required by the specific Phase 3 task, while the MPWin notes describe it more generally as estimated parallel elapsed time. This interpretation is documented in `TIMING_MODEL.md`.
- A channel without `Port` is assigned to its first reader because the recovered source does not define a separate implicit receiver rule. A `Port` receiver is the created child process.
- An unmatched `CASE` without `ELSE` raises `UNDEFINED CASE`, consistent with the recovered runtime diagnostic list.

## Work deliberately not done

- Phases 5 and 6 were not started because the Phase 2 and Phase 3 requirements are not complete. In particular, there is no `DocumentGroup`, `FileDocument`, app-model Observation split, editor feature overhaul, new shared activity axis, topology visualization, command palette, onboarding template picker, or explicit Liquid Glass API redesign.
- No screenshots were fabricated. The macOS screenshot guide remains the capture checklist.
- No phase commits could be made: the supplied ZIP has no `.git` directory or commit history. The final archive is a source snapshot, not a Git branch or a published GitHub release.
- No macOS app bundle, DMG, signing, notarization or Gatekeeper test was produced in this Linux environment.
