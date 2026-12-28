#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export MOCK_DIR="$tmp"
export KSWIFTC="$tmp/kswiftc" KOTLINC="$tmp/kotlinc" JAVA_BIN="$tmp/java"
export NODE_BIN="${NODE_BIN:-node}"
# A real standalone () -> i64 Wasm export named probe, returning -2.
python3 - "$tmp" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
header = bytes.fromhex("0061736d01000000")
sig = bytes.fromhex("0105016000017e")
func = bytes.fromhex("03020100")
export = bytes.fromhex("0709010570726f62650000")
body = bytes.fromhex("0a06010400427e0b")
(p / "valid.wasm").write_bytes(header + sig + func + export + body)
(p / "arity.wasm").write_bytes(header + bytes.fromhex("01060160017e017e") + func + export + body)
(p / "i32.wasm").write_bytes(header + bytes.fromhex("0105016000017f") + func + export + bytes.fromhex("0a06010400417e0b"))
# An imported function is itself exported, so this module is valid but not standalone.
(p / "import.wasm").write_bytes(header + sig + bytes.fromhex("020701016801660000") + export)
PY
cat > "$KSWIFTC" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$MOCK_DIR/compiler.log"
[[ "$1" == --target && "$2" == wasm32-js && "$3" == --no-stdlib ]]
[[ "$4" == -O0 || "$4" == -O2 ]]
[[ "$6" == -o && $# == 7 ]]
cp "$MOCK_DIR/${MOCK_MODULE:-valid}.wasm" "$7"
if [[ "${MOCK_STUB:-0}" == 1 ]]; then
  echo "warning KSWIFTK-WASM-0001: runtime callee was stubbed" >&2
fi
if [[ -n "${MOCK_COMPILE_STDOUT:-}" ]]; then printf '%s\n' "$MOCK_COMPILE_STDOUT"; fi
if [[ -n "${MOCK_COMPILE_STDERR:-}" ]]; then printf '%s\n' "$MOCK_COMPILE_STDERR" >&2; fi
MOCK
cat > "$KOTLINC" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$MOCK_DIR/stock.log"
[[ "$1" == -Xcontext-parameters && "$4" == -include-runtime && "$5" == -d ]]
grep -Eq 'fun main\(\) \{ val value: Long = [A-Za-z_][A-Za-z_0-9]*\(\); println\(value\) \}' "$3"
touch "$6"
MOCK
cat > "$JAVA_BIN" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == -jar ]]
printf '%s\n' "${MOCK_RESULT:--2}"
MOCK
chmod +x "$KSWIFTC" "$KOTLINC" "$JAVA_BIN"
fixture="$tmp/probe.kt"
printf '%s\n' '// DIFF_WASM_JS_EXPORT: probe' '// DIFF_SKIP_NATIVE' 'fun probe(): Long = -2L' > "$fixture"
run_js() { DIFF_BACKEND=wasm-js bash "$SCRIPT_DIR/diff_kotlinc.sh" "$@"; }
expect_fail() {
  local pattern="$1"; shift
  if "$@" >"$tmp/rejected.log" 2>&1; then
    cat "$tmp/rejected.log"; echo "unexpected success: $*" >&2; exit 1
  fi
  grep -Eq "$pattern" "$tmp/rejected.log" || { cat "$tmp/rejected.log"; exit 1; }
}
run_js "$fixture" >"$tmp/pass.log"
grep -q 'total=1 failed=0 passed=1' "$tmp/pass.log"
grep -q -- '--target wasm32-js --no-stdlib -O0' "$tmp/compiler.log"
grep -q -- '--target wasm32-js --no-stdlib -O2' "$tmp/compiler.log"
[[ "$(wc -l < "$tmp/compiler.log" | tr -d ' ')" == 2 ]]
[[ "$(wc -l < "$tmp/stock.log" | tr -d ' ')" == 1 ]]
echo "PASS standalone JS O0/O2 and stock-only wrapper"

# The actual text renderer gives the diagnostic its own code; a benign
# diagnostic mentioning another code in its message or path is not a stub.
for benign in \
  'warning KSWIFTK-WASM-0002: unrelated diagnostic mentions KSWIFTK-WASM-0001' \
  '/tmp/KSWIFTK-WASM-0001.kt:1:2: warning KSWIFTK-WASM-0002: unrelated diagnostic' \
  'warning KSWIFTK-WASM-00010: unrelated diagnostic' \
  $'{\n  "code": "KSWIFTK-WASM-0002",\n  "message": "quoted mention of KSWIFTK-WASM-0001"\n}'; do
    MOCK_COMPILE_STDERR="$benign" run_js "$fixture" > "$tmp/benign.log"
    grep -q 'total=1 failed=0 passed=1' "$tmp/benign.log"
done
MOCK_COMPILE_STDOUT='warning KSWIFTK-WASM-0002: mention KSWIFTK-WASM-0001' run_js "$fixture" > "$tmp/benign.log"
grep -q 'total=1 failed=0 passed=1' "$tmp/benign.log"
echo 'PASS benign compiler diagnostics remain ordinary JS parity'

MOCK_STUB=1 expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
MOCK_COMPILE_STDOUT='warning KSWIFTK-WASM-0001: actual stub' expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
MOCK_COMPILE_STDERR='/tmp/probe.kt:1:2: warning [KSWIFTK-WASM-0001] actual stub' expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
MOCK_COMPILE_STDERR=$'{\n  "severityLabel": "warning",\n  "code": "KSWIFTK-WASM-0001",\n  "source": "kswiftk"\n}' expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
MOCK_COMPILE_STDOUT=$'{\n  "severityLabel": "warning",\n  "code": "KSWIFTK-WASM-0001"\n}' expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
echo 'PASS exact text, path-qualified legacy, JSON and both-stream stub diagnostics'
# Marker-free compiler logs must not enter the diagnostic regex at all.
python3 -B - "$SCRIPT_DIR" <<'PYSTUBGATE'
from types import SimpleNamespace
from unittest.mock import patch
import sys
sys.path.insert(0, sys.argv[1])
import diff_wasm_js_exports as runner
class UnexpectedScan:
    def search(self, _):
        raise AssertionError("scanned a marker-free compiler log")
with patch.object(runner, "STUB_DIAGNOSTIC", UnexpectedScan()):
    runner.require_success(SimpleNamespace(returncode=0, stdout=b" " * 65536,
                                           stderr=b"unrelated warning"),
                           "marker-free compiler log", stub_check=True)
# A long indented line containing a benign mention still needs one precise
# scan; a genuine diagnostic at the same indentation is not hidden.
runner.require_success(SimpleNamespace(returncode=0,
                       stdout=b" " * 65536 + b"warning KSWIFTK-WASM-0002: KSWIFTK-WASM-0001",
                       stderr=b""),
                       "indented benign compiler log", stub_check=True)
assert runner.STUB_DIAGNOSTIC.search(b" " * 65536 + b"warning KSWIFTK-WASM-0001: stub")
PYSTUBGATE
MOCK_RESULT=7 expect_fail 'output differs' run_js "$fixture"
MOCK_MODULE=arity expect_fail 'take zero arguments' run_js "$fixture"
MOCK_MODULE=i32 expect_fail 'return an i64' run_js "$fixture"
MOCK_MODULE=import expect_fail 'no host imports' run_js "$fixture"
sed 's/EXPORT: probe/EXPORT: other/' "$fixture" > "$tmp/missing.kt"
expect_fail 'exactly one function export' run_js "$tmp/missing.kt"
echo "PASS reject stubs, output mismatch, arity, type, imports and missing export"

before="$(wc -l < "$tmp/compiler.log")"
DIFF_ENGINE=wasmtime expect_fail 'requires Node' run_js "$fixture"
DIFF_WASM_STDLIB=artifact expect_fail 'do not accept DIFF_WASM_STDLIB' run_js "$fixture"
DIFF_KSWIFTC_FLAGS=--stdlib-only expect_fail 'accepts only -O0 or -O2' run_js "$fixture"
printf '%s\n' '// DIFF_WASM_JS_EXPORT: probe' '// DIFF_SKIP_NATIVE' '// DIFF_EXPECT_EXIT: 1' >"$tmp/unsupported.kt"
expect_fail 'unsupported marker' run_js "$tmp/unsupported.kt"
printf '%s\n' '// DIFF_WASM_JS_EXPORT: probe' 'fun probe(): Long = -2L' > "$tmp/no-skip.kt"
expect_fail 'DIFF_SKIP_NATIVE header' run_js "$tmp/no-skip.kt"
[[ "$(wc -l < "$tmp/compiler.log")" == "$before" ]]
DIFF_BACKEND=native expect_fail 'No cases selected' bash "$SCRIPT_DIR/diff_kotlinc.sh" "$fixture"
DIFF_BACKEND=wasm expect_fail 'No cases selected' bash "$SCRIPT_DIR/diff_kotlinc.sh" "$fixture"
[[ "$(wc -l < "$tmp/compiler.log")" == "$before" ]]
echo "PASS fail-closed preflight and unchanged Native/WASI case selection"

# Directory discovery matches the other backends' find -type f: only
# regular .kt entries, never symlink targets or blocking special files.
cases="$tmp/discovered"
mkdir "$cases"
cp "$fixture" "$cases/z-real.kt"
ln -s "$fixture" "$cases/a-link.kt"
before_compiler="$(wc -l < "$tmp/compiler.log")"
before_stock="$(wc -l < "$tmp/stock.log")"
DIFF_KSWIFTC_FLAGS=-O0 run_js "$cases" > "$tmp/directory.log"
grep -q 'total=1 failed=0 passed=1' "$tmp/directory.log" || {
    cat "$tmp/directory.log"
    echo 'FAIL directory selected a non-regular fixture' >&2
    exit 1
}
[[ "$(wc -l < "$tmp/compiler.log")" -eq $((before_compiler + 1)) ]]
[[ "$(wc -l < "$tmp/stock.log")" -eq $((before_stock + 1)) ]]
# A broken link is not a source and the FIFO must never be opened, even
# when its name sorts before valid fixtures. Bound the whole witness.
ln -s "$tmp/missing-target.kt" "$cases/b-broken.kt"
mkfifo "$cases/0-fifo.kt"
cp "$fixture" "$cases/c-real.kt"
# Python is already required by this lane. Use an isolated process group
# so a regression can neither hang the test nor leave compiler children.
run_bounded_js() {
    DIFF_BACKEND=wasm-js python3 - "$SCRIPT_DIR/diff_kotlinc.sh" "$@" <<'PYTIMEOUT'
import os
import signal
import subprocess
import sys

process = subprocess.Popen(["bash", *sys.argv[1:]], start_new_session=True)
try:
    status = process.wait(timeout=15)
except BaseException as error:
    # Only this test's subprocess group, never unrelated processes.
    try:
        os.killpg(process.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    process.wait()
    if isinstance(error, subprocess.TimeoutExpired):
        print("FAIL bounded Wasm-JS fixture command timed out", file=sys.stderr)
        sys.exit(124)
    raise
sys.exit(status)
PYTIMEOUT
}
DIFF_KSWIFTC_FLAGS=-O0 run_bounded_js "$cases" > "$tmp/directory.log"
grep -q 'total=2 failed=0 passed=2' "$tmp/directory.log"
python3 - "$tmp/directory.log" "$cases" <<'PYDISC'
import sys
from pathlib import Path
log, cases = map(Path, sys.argv[1:])
lines = [line for line in log.read_text().splitlines() if line.startswith("PASS ")]
assert [line.split(" (JS export", 1)[0] for line in lines] == [
    f"PASS {cases.resolve() / 'c-real.kt'}", f"PASS {cases.resolve() / 'z-real.kt'}"
], lines
PYDISC
# Explicit file targets remain valid even when selected via a symlink.
DIFF_KSWIFTC_FLAGS=-O0 run_js "$cases/a-link.kt" > "$tmp/direct.log"
grep -q 'total=1 failed=0 passed=1' "$tmp/direct.log"
# An empty regular-file selection must fail before compilers.
mkdir "$tmp/special-only"
ln -s "$fixture" "$tmp/special-only/link.kt"
mkfifo "$tmp/special-only/fifo.kt"
before="$(wc -l < "$tmp/compiler.log")"
expect_fail 'No DIFF_WASM_JS_EXPORT cases selected' run_bounded_js "$tmp/special-only"
[[ "$(wc -l < "$tmp/compiler.log")" == "$before" ]]
# A stat failure for a discovered path is not a nonregular entry to skip.
python3 -B - "$SCRIPT_DIR" "$cases" <<'PYSTAT'
from pathlib import Path
from unittest.mock import patch
import sys
sys.path.insert(0, sys.argv[1])
from diff_wasm_js_exports import select_cases
target = Path(sys.argv[2])
real_lstat = Path.lstat
def failed_lstat(path):
    if path == target / "c-real.kt":
        raise OSError("injected fixture stat failure")
    return real_lstat(path)
with patch.object(Path, "lstat", failed_lstat):
    try:
        select_cases(target)
    except OSError as error:
        assert str(error) == "injected fixture stat failure"
    else:
        raise AssertionError("fixture stat failure was ignored")
PYSTAT
echo 'PASS directory regular-file selection, bounded FIFO, explicit file and stat error controls'
