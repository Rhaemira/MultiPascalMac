# Compatibility and validation notes

**Maintainer:** Amirali Yazdani

## What this application is

The application parses MPWin/Multi-Pascal source into an AST, performs compile-time validation for a defined subset of names, declarations, expressions, calls, assignments and conditions, lowers statements to its internal instruction representation, and executes those instructions in `Machine`. This is not yet a complete resolver/type-checker pass: expressions still retain source-level names, and the evaluator performs runtime scope lookup and some runtime type inspection. It is a compiler front-end plus bytecode-like interpreter and simulator; it does not emit native executable code.

## Implemented and tested areas

| Area | Scope represented in this implementation |
|---|---|
| Declarations | Program header, constants, named types, globals, procedures/functions, local declarations and recursion; required declaration semicolons are diagnosed |
| Primitive types | Integer, real, boolean, char; plus pointer, channel, spinlock, arrays and records |
| Expressions | Arithmetic, comparisons, boolean/bitwise operators, precedence, built-ins and mixed integer/real arithmetic |
| Statements | Assignment, blocks, `IF`, `CASE`, `WHILE`, `REPEAT`, `FOR`, `FORALL`, `FORK`, `JOIN`, read/write and memory operations |
| Parallel-language model | `FORALL` creation and synchronization, grouping, processor placement, ports, channels, spinlocks and processor/topology accounting |
| Syntax validation | Statement sequences require semicolon separators; declaration entries require their semicolons; `END.` requires the final period. Valid trailing semicolons and intentional empty statements are preserved. |
| Debugging/inspection | Step/continue/stop, breakpoints, source-line diagnostics, process state, read-only variable/watch snapshots, channel queue/receiver snapshots, bounded processor-local operation/context-switch trace, and estimated timing metrics |
| Safety | Invalid topology sizes, arithmetic overflow, non-finite real literals, oversized type/global declarations, pathological `FORALL` fan-out and excess process creation become diagnostics rather than unchecked host arithmetic or unbounded allocation |

This table describes the intended implemented scope and the parts represented in tests; it is not a claim of formal conformance or exhaustive validation of all source combinations.

## Known language and fidelity limits

- The recovered MPWin language specification explicitly lists enumerated types, subrange types, sets, packed arrays, variant records, files, and string variables as unsupported. String literals and output are supported by this implementation.
- Exact timing costs were recovered from documentation where available, but not every timing detail has been recalibrated against the original MPWin Windows program. Virtual speedup is pedagogical model output; do not compare it to native CPU speedup.
- Compile-time validation is an incremental semantic checker in `Loader`, not the fully typed IR/resolver described in the development roadmap. Runtime name lookup and `staticType` remain in `Evaluator` and `Machine`. Some statement forms and nested-scope combinations may still diagnose dynamically.
- `CASE` lowers to a dedicated dispatch operation, so the subject is evaluated once. A case with no matching arm and no `ELSE` reports `UNDEFINED CASE` at runtime.
- `NEW(p)` initializes pointer storage from the declared pointee type. Scalars receive their type default; arrays and records are initialized in the same flattened word layout used by ordinary variables, including per-field defaults.
- A `Port` prefix assigns the created child process as a channel's receiver, as described in `MPWinSpec.md`. A channel without an explicit `Port` is assigned to its first reader. This first-reader rule is an implementation fallback, not a recovered historical rule.
- The simulator uses the documented packet-size default of three as the default channel queue capacity. The recovered spec identifies a packet size of three values and lists `CHANNEL BUFFER OVERFLOW`, but does not fully specify queue-capacity semantics; using three queued values is an explicit implementation interpretation.
- Topology hop delay currently applies to channel sends. The spec also lists process creation, remote `var` writes and process termination as communication-delay events; those additional event types are not yet modeled.
- Link delay is multiplied by topology hop distance. Shared memory has zero hops; line uses linear distance; ring uses the shorter circular distance; mesh and torus use coordinate Manhattan distance (wrapped for torus); hypercube uses Hamming distance; star uses processor 0 as its hub; bus and full-connect use one hop between distinct processors. The exact physical link model for bus/star was not fully specified, so these distances are deterministic approximations.
- `shortestJobFirst` uses a static remaining-bytecode estimate in the active frame. Each emitted instruction contributes a base unit plus its configured sequential cost; a loop body is counted once, not multiplied by its runtime iteration count. This is deterministic but not a dynamic prediction of job completion time.
- `Duration` advances virtual processor time and contributes to reported parallel elapsed time. `CLOCK` reads the calling process's virtual processor clock. This is the current simulator convention; historical documentation describes `Clock` more generally as estimated parallel elapsed time.
- Function bodies are still executed inline when called from expressions. Their statement, timing and activity metrics are now recorded, but they are not independently schedulable, preemptible or breakpoint-steppable as required for full debugger fidelity.
- Interactive input still uses the existing replay/checkpoint mechanism. `BlockReason.input` and `Machine.provideInput(_:)` have not yet replaced replay.
- Spinlock contention charges a polling cost and blocks/wakes waiters on unlock; the process is not yet exposed as a true `SPINNING` state in the process table/timeline.
- The Activity tab's operation timeline is built from actual simulator events and uses each processor's accumulated simulated cost units. It includes scheduler context-switch overhead and source-line/instruction events, but it is not a shared wall-clock trace or a measurement of host CPU utilization. The trace is capped at 50,000 events to bound memory usage.
- Processor concurrency is modeled by a deterministic single-threaded event loop and per-processor workload accounting. The application does not execute the simulated processes simultaneously on OS threads.
- Simulated storage declarations are capped at **1,000,000 words per program**, and the runtime caps active/created simulated processes at **10,000**. `FORALL` range and grouping arithmetic is checked before spawning children. These are implementation safety limits to prevent host-memory exhaustion and integer overflow, not assertions about historical MPWin limits.
- Parser coverage and tests are substantial but finite. Unusual syntax combinations, edge cases in historic dialect behavior, and differences from undocumented original behavior may remain.
- The core test suite can be run on Linux with SwiftPM; the native SwiftUI/AppKit interface must be built and exercised on macOS. A successful Linux core test run does not establish that the AppKit branch has passed a full macOS type-check, GUI test or manual scrolling test.

## Reproducible checks

From this package directory:

```sh
swift test
swift build -c release
.build/release/mpwin Samples/HelloParallel.mpf
Scripts/check-golden.sh .build/release/mpwin
Scripts/check-cli.sh .build/release/mpwin
Scripts/benchmark.sh .build/release/mpwin
```

Expected sample checks:

- `Tests/Golden/*.txt` stores the exact expected output for each bundled sample, including significant whitespace.
- `GoldenProgramTests` executes every sample through `MPWinCore` and compares the complete output.
- `Scripts/check-golden.sh` repeats the same comparisons through the release `mpwin` executable and is called by both CI and the release workflow.
- `Scripts/check-cli.sh` exercises JSON/trace output, stdout/stderr separation, structured diagnostics and Windows-1252 decoding.
- `Scripts/benchmark.sh` reports host wall-time medians for matrix multiplication and a long loop; see `BENCHMARKS.md` for the measured comparison and limitations.

The timing numbers may change when implementation or timing parameters change; correctness should be verified against program output separately from performance metrics.
