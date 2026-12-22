#!/usr/bin/env bash
# Created by Amirali Yazdani on 11/04/26.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BINARY="${1:-$ROOT/.build/release/mpwin}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
cd "$ROOT"

# JSON is the sole stdout payload and includes structured metrics and traces.
"$BINARY" Samples/HelloParallel.mpf --json --trace > "$TMP/result.json" 2> "$TMP/json.stderr"
python3 - "$TMP/result.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    result = json.load(handle)
assert result["status"] == "success", result
assert result["outcome"] == "completed", result
assert result["output"] == "1 64\n", result
assert result["metrics"]["parallelTime"] >= 0, result
assert isinstance(result["trace"], list) and result["trace"], result
PY
test ! -s "$TMP/json.stderr"
echo "CLI JSON/trace passed"

# In text mode, only program output goes to stdout; stats and traces go to stderr.
"$BINARY" Samples/HelloParallel.mpf --stats --trace > "$TMP/program.out" 2> "$TMP/diagnostics.err"
printf '1 64\n' > "$TMP/program.expected"
cmp "$TMP/program.expected" "$TMP/program.out"
grep -q 'Performance Statistics' "$TMP/diagnostics.err"
grep -q 'P' "$TMP/diagnostics.err"
echo "CLI stdout/stderr separation passed"

# A semantic error must produce a non-zero exit status and machine-readable JSON.
cat > "$TMP/invalid.mpf" <<'PAS'
program Invalid;
begin
  missing := 1;
end.
PAS
set +e
"$BINARY" "$TMP/invalid.mpf" --json > "$TMP/invalid.json" 2> "$TMP/invalid.stderr"
status=$?
set -e
test "$status" -ne 0
python3 - "$TMP/invalid.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as handle:
    result = json.load(handle)
assert result["status"] == "failure", result
assert result["diagnostics"], result
assert result["diagnostics"][0]["kind"] == "semantic", result
PY
echo "CLI structured diagnostics passed"

# Verify the Windows-1252 fallback for both source and input files.
printf '%s\n' "program Encoding; begin writeln('café'); end." > "$TMP/source.utf8.mpf"
iconv -f UTF-8 -t CP1252 "$TMP/source.utf8.mpf" > "$TMP/source.cp1252.mpf"
"$BINARY" "$TMP/source.cp1252.mpf" > "$TMP/source.out"
printf 'caf\303\251\n' > "$TMP/source.expected"
cmp "$TMP/source.expected" "$TMP/source.out"

cat > "$TMP/read-char.mpf" <<'PAS'
program ReadChar;
var first, second, third, fourth: Char;
begin
  read(first, second, third, fourth);
  writeln(first, second, third, fourth);
end.
PAS
printf 'caf\303\251\n' > "$TMP/input.utf8"
iconv -f UTF-8 -t CP1252 "$TMP/input.utf8" > "$TMP/input.cp1252"
"$BINARY" "$TMP/read-char.mpf" --input "$TMP/input.cp1252" > "$TMP/input.out"
cmp "$TMP/source.expected" "$TMP/input.out"
echo "CLI Windows-1252 source/input fallback passed"
