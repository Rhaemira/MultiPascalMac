#!/usr/bin/env python3
"""Measure MPWin CLI host execution time for the bundled microbenchmarks."""
from __future__ import annotations

import argparse
import pathlib
import statistics
import subprocess
import sys
import time

ROOT = pathlib.Path(__file__).resolve().parents[1]
CASES = (
    ("matrix-multiply", ROOT / "Scripts/benchmarks/MatrixMultiply.mpf", "662400\n"),
    ("long-loop", ROOT / "Scripts/benchmarks/LongLoop.mpf", "1199988\n"),
)


def measure(binary: pathlib.Path, source: pathlib.Path, expected: str, rounds: int) -> float:
    samples: list[float] = []
    for iteration in range(rounds + 1):
        start = time.perf_counter()
        result = subprocess.run(
            [str(binary), str(source), "--free"],
            cwd=ROOT,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            check=False,
        )
        elapsed = time.perf_counter() - start
        if result.returncode != 0:
            raise RuntimeError(f"{source.name} failed: {result.stderr.strip()}")
        # 1.1.0 appended statistics to stdout by default; the updated CLI writes
        # only program output. Accept only that exact known legacy trailer.
        lines = result.stdout.splitlines()
        expected_line = expected.rstrip("\n")
        valid_output = result.stdout == expected or (
            bool(lines) and lines[0] == expected_line
            and "Performance Statistics" in result.stdout[len(expected):]
        )
        if not valid_output:
            raise RuntimeError(
                f"{source.name} output mismatch: expected {expected!r}, got {result.stdout!r}"
            )
        if iteration > 0:  # discard one warm-up run
            samples.append(elapsed)
    return statistics.median(samples)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=pathlib.Path, help="path to a built mpwin executable")
    parser.add_argument("--rounds", type=int, default=7, help="measured runs per benchmark (default: 7)")
    args = parser.parse_args()
    binary = args.binary.resolve()
    if args.rounds < 3:
        parser.error("--rounds must be at least 3")
    if not binary.is_file():
        parser.error(f"CLI executable does not exist: {binary}")

    print("benchmark,median_seconds,rounds")
    for name, source, expected in CASES:
        median = measure(binary, source, expected, args.rounds)
        print(f"{name},{median:.6f},{args.rounds}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except RuntimeError as error:
        print(f"benchmark error: {error}", file=sys.stderr)
        raise SystemExit(1)
