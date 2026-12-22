#!/usr/bin/env bash
# Created by Amirali Yazdani on 11/04/26.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY="${1:-$ROOT/.build/release/mpwin}"
cd "$ROOT"

run_and_compare() {
  local name="$1"
  local input="$2"
  local actual
  actual="$(mktemp)"
  trap 'rm -f "$actual"' RETURN

  if [[ -n "$input" ]]; then
    "$BINARY" "Samples/$name.mpf" --input "Samples/$input" --check
    "$BINARY" "Samples/$name.mpf" --input "Samples/$input" > "$actual"
  else
    "$BINARY" "Samples/$name.mpf" --check
    "$BINARY" "Samples/$name.mpf" > "$actual"
  fi

  if ! cmp -s "Tests/Golden/$name.txt" "$actual"; then
    echo "Golden output mismatch: $name" >&2
    diff -u "Tests/Golden/$name.txt" "$actual" || true
    exit 1
  fi
  rm -f "$actual"
  trap - RETURN
  echo "Golden output passed: $name"
}

run_and_compare BitonicSortParallel ""
run_and_compare Channels ""
run_and_compare HelloParallel ""
run_and_compare MergeSortParallel ""
run_and_compare OddEvenSortParallel ""
run_and_compare ParallelMatrixMultiplication ""
run_and_compare PipelineChannels ""
run_and_compare Processors ""
run_and_compare QuickSortParallel ""
run_and_compare RankSortParallel RankSortParallel.in
run_and_compare ReadExample ReadExample.in
run_and_compare ShearSortParallel ""
run_and_compare WorkerPoolChannels ""
run_and_compare WorkerPoolDynamic ""
