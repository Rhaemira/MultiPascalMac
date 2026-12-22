# Interpreter micro-benchmarks

**Maintainer:** Amirali Yazdani

These benchmarks measure host wall-clock time for the `mpwin` interpreter on two deterministic MPWin programs. They are not the simulated `Sequential Execution Time`, `Parallel Execution Time`, or speedup metrics exposed by the MPWin timing model.

## Reproduce

Build the release CLI, then run:

```sh
swift build -c release --product mpwin
Scripts/benchmark.sh .build/release/mpwin 7
```

The script discards one warm-up run, checks each program's exact result, and reports the median of seven measured invocations. `--free` disables virtual operation charges so this measures interpreter work rather than simulated delays. The matrix benchmark multiplies two 24×24 integer matrices using `FORALL`; the second benchmark performs 200,000 loop iterations and accumulates a checksum.

## Recorded comparison (November 4, 2026)

Both revisions were built in Release mode with Swift 6.2.1 on the same Linux x86_64 runner (AMD EPYC 9V74). Each value is the median of seven measured runs after one warm-up run.

| Benchmark | Previous 1.1.0 ZIP | Updated source | Observed difference |
|---|---:|---:|---:|
| 24×24 matrix multiplication | 0.193372 s | 0.222169 s | 14.9% higher |
| 200,000-iteration loop | 1.476432 s | 1.361807 s | 7.8% lower |

The baseline is the previously supplied `MultiPascalMac-1.1.0-improved.zip`, built from source with the same toolchain. The updated CLI no longer appends a statistics block to stdout by default; the benchmark harness explicitly accepts the old CLI's known statistics trailer while still validating the exact program-output line. Each measurement includes source parsing, compilation and execution of one CLI invocation.

The results are mixed: the matrix workload was slower in this run, while the long-loop workload was faster. These measurements do not establish an overall speedup. Host scheduling, process startup and filesystem/cache state affect results, so rerun on a developer Mac and profile the matrix path before making a public performance claim. No claim is made that simulated parallel speedup reflects native CPU parallelism.
