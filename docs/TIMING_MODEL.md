# Simulator timing model

**Maintainer:** Amirali Yazdani

The timing model is a deterministic estimate for teaching and comparison. Its values are virtual cost units, not nanoseconds, native CPU cycles, or measurements of operating-system threads. The simulator executes on one host thread at a time.

## Configurable defaults

| Parameter | Default | Applied when |
|---|---:|---|
| Process creation | 5 | `FORK` / `FORALL` process creation |
| Context-switch limit | 50 | Maximum instructions in a scheduler slice |
| Context-switch time | 5 | Scheduler switches between processes |
| Channel read/write | 3 | A value is successfully received or sent |
| Link delay | 10 | Each hop in a multicomputer topology |
| Packet size | 3 values | Default channel queue capacity in this implementation |
| Spinlock operation | 3 | `UNLOCK` |
| Spinlock poll | 1 | A failed `LOCK` attempt |
| Lock acquire | 1 | An uncontended `LOCK` |
| Synchronization | 1 | `JOIN`, `%SEQOFF`, and `%SEQON` |
| Port setup | 2 | Port connection setup |
| Conditional | 1 | Conditional branch / `CASE` dispatch |
| Statement | 1 | Base instruction statement charge |
| Call | 2 | Routine call, excluding parameter transfer |
| Parameter | 1 | Per-parameter transfer |
| Copy | 1 | Assignment copy charge |
| READ | 5 | `READ` / `READLN` |
| WRITE | 5 | `WRITE` / `WRITELN` |
| DURATION statement | 0 | The wait itself advances the virtual clock rather than being charged as work |
| NEW | 5 | Pointer allocation |
| DISPOSE | 2 | Pointer deallocation |
| Profile sample step | 20 | Sampling interval for performance profile data |
| Activity sample step | 10 | Sampling interval for process activity |

`TimingModel.free` sets operation costs to zero (except for deterministic scheduler mechanics) and is used by tests that are not testing timing behavior.

## Clocks and metrics

- `Machine.time` is the deterministic event-loop clock used to order waits and delayed deliveries.
- `processorBusyTime[p]` is accumulated charged work on processor `p`.
- `processorClocks[p]` is the virtual clock for processor `p`. Charged work advances the active processor clock. A sleeping or communication-delayed process advances its processor's clock to its wake-up time when the wait expires.
- `parallelTime` is the maximum processor clock, not the sum of processor workloads.
- `sequentialTime` accumulates the configured sequential cost of executed operations, except while a process is in `%SEQOFF` mode.
- `processorLoad[p]` counts executed instructions attributed to processor `p`; it is not a percentage of host CPU use.
- `CLOCK` currently returns the calling process's processor clock. The recovered spec describes `Clock` as estimated parallel elapsed time; using the process-local processor clock is the current implementation interpretation required by the debugger/timing work.
- Activity trace event positions use the relevant processor's `processorClocks[p]`, so `Duration` and delivery waits occupy visible intervals. The processor workload chart instead uses `processorBusyTime[p]`; it does not count those delayed intervals as busy work. Instruction counts come from `processorLoad[p]`.
- Activity lanes retain every processor in the configured topology, including processors with no work. The horizontal timeline scale is a common numeric scale over processor-local clocks, but the clocks are not a globally synchronized wall-clock timeline; cross-processor horizontal positions must not be interpreted as exact global event ordering.
- Speedup is `sequentialTime / parallelTime` when parallel time is non-zero. It is a simulator estimate and should not be described as native parallel speedup.

## Communication hops

For a channel send between processor `a` and processor `b`, the implementation computes a deterministic hop count and sets receiver availability to the send event's virtual time plus `linkDelay × hops`. The sender pays the channel operation cost; delayed delivery is represented on the receiver side.

| Topology | Hop distance used |
|---|---|
| Shared | 0 |
| Line | `abs(a - b)` |
| Ring | `min(abs(a-b), n-abs(a-b))` |
| Mesh2 | Manhattan distance on the `n × n` grid |
| Torus | Wrapped Manhattan distance on the `n × n` grid |
| Mesh3 | Manhattan distance on the `n × n × n` grid |
| Hypercube | Hamming distance between processor-index bit patterns |
| Star | Distance through processor 0 as the hub |
| Bus | 1 hop between distinct processors |
| Fullconnect | 1 hop between distinct processors |

The hop rules for bus and star are deterministic simplifications because the source material does not specify physical arbitration or link-level topology detail. `Shared` has no interprocessor channel-link delay.

## Scheduling estimate

Round-robin and seeded random scheduling use the runnable queue. `shortestJobFirst` estimates the remaining work in the active frame by summing one base unit plus each instruction's configured sequential cost until the end of the current routine frame (or a spawned-body terminator). A loop body is counted once, not multiplied by its future iteration count. This is a static bytecode-size estimate, not a dynamic execution-time predictor.

## Delays, channels, and spinlocks

`DURATION n` records a wake time `n` virtual units after the process-local start clock and contributes to parallel elapsed time. A delayed channel value is not readable until its delivery time. The receiver, rather than the sender, waits for link delay. At present, topology link delay is applied to channel sends only; the additional process-creation, remote `var` write and process-termination delay events listed in the language notes are not yet modeled.

A `Port` designates the created process as a channel receiver. Only that process may read the channel. Channels without an explicit port are claimed by the first reader. The default queue capacity is interpreted as three values, matching the documented packet-size default; the source spec does not spell out every queue-capacity detail. A further send while full reports `CHANNEL BUFFER OVERFLOW`.

A contended `LOCK` charges a poll cost, blocks the process on the lock, and wakes it when `UNLOCK` occurs. This models polling cost but does not yet expose a true `SPINNING` process state or continuously scheduled spin intervals as described by the spec.

## Intentionally not modeled

- Native threads, actual processor parallelism, instruction-level hardware execution, cache coherence, physical memory contention, and operating-system scheduling.
- Per-link congestion and packet contention beyond the configured fixed hop delay.
- Variation / processor-speed randomness and calibrated measurements against the original Windows MPWin executable.
- A dynamic shortest-job runtime predictor.
- A full scheduler-driven call stack for functions invoked inside expressions. Those bodies are counted in metrics/activity but are still evaluated inline.

Changes to these assumptions must update this document, the compatibility notes, and relevant regression tests.
