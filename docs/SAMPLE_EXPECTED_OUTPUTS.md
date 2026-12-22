# Sample programs: expected output

**Maintainer:** Amirali Yazdani

These outputs were reproduced from the checked-in samples using the `mpwin` command-line runner. The examples show only the program's standard output. The CLI writes performance statistics to standard error only when `--stats` is supplied. Simulated timing values are model output and may change if the timing model or sample changes. Exact expected output, including significant whitespace, is stored in `Tests/Golden/` and checked by XCTest and CI.

Run commands from the repository root.

## HelloParallel

```sh
swift run mpwin Samples/HelloParallel.mpf
```

Expected program output:

```text
1 64
```

## ParallelMatrixMultiplication

```sh
swift run mpwin Samples/ParallelMatrixMultiplication.mpf
```

Expected program output:

```text
C[1,1]   = 196
C[8,8]   = -308
Checksum = 2688
```

## RankSortParallel

```sh
swift run mpwin Samples/RankSortParallel.mpf --input Samples/RankSortParallel.in
```

Expected program output:

```text
Enter 8 integers:
Sorted:
1 2 3 3 5 7 8 9
```

The final line is printed with a trailing space by the sample; it is omitted above for readability.

## Processor placement

```sh
swift run mpwin Samples/Processors.mpf
```

Expected program output:

```text
0 3
```

## Channels

```sh
swift run mpwin Samples/Channels.mpf
```

Expected program output:

```text
42
```

## READ / READLN

```sh
swift run mpwin Samples/ReadExample.mpf --input Samples/ReadExample.in
```

Expected program output:

```text
42
```

## Automated verification

The GitHub Actions CI and release workflows compare the complete stdout output of all six samples byte-for-byte against `Tests/Golden/`. The CLI integration script separately verifies JSON, trace, statistics, diagnostics and Windows-1252 decoding.
