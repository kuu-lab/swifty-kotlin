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

MOCK_STUB=1 expect_fail 'KSWIFTK-WASM-0001' run_js "$fixture"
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
