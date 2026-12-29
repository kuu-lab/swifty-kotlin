#!/usr/bin/env bash
# Fake only the compilers/reference launcher; execute real Wasm binaries in Node.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/jar/META-INF" "$repo/wasm.kklib/inline-kir"
cp "$scripts/diff_kotlinc.sh" "$scripts/wasi_node_runner.mjs" "$repo/Scripts/"
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$repo/jar/META-INF/MANIFEST.MF"
printf 'mock' > "$repo/jar/HelloKt.class" # Java execution is mocked below.
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF HelloKt.class)
cat > "$repo/wasm.kklib/manifest.json" <<'JSON'
{"formatVersion":2,"moduleName":"KSwiftKStdlib","libraryKind":"stdlib","target":"wasm32-unknown-wasi","objects":[],"metadata":"metadata.bin","inlineKIRDir":"inline-kir","bundledMemberIndex":"bundled-members.bin","stdlibManifestHash":"mock-source-hash"}
JSON
# Current empty compact metadata index and declaration-owned KKMI fixture.
printf 'kklib-metadata-v3\n\000\000\000\000\001\000\000\000\004\000\000\000\120\000\000\000\000\000\000\000' > "$repo/wasm.kklib/metadata.bin"
printf 'KKMI\002\000\000\000\000\000\000\000' > "$repo/wasm.kklib/bundled-members.bin"
python3 - "$repo" <<'PYTEST'
from pathlib import Path
import sys
root = Path(sys.argv[1])
def u(n): # all section counts and lengths are <128
    assert 0 <= n < 128
    return bytes([n])
def section(i, payload): return u(i) + u(len(payload)) + payload
def name(s): return u(len(s)) + s.encode()
def module(code, *, namespace="wasi_snapshot_preview1", start=True):
    header = bytes.fromhex("0061736d01000000")
    types = section(1, bytes.fromhex("0260017f00600000"))
    imports = section(2, b"\x01" + name(namespace) + name("proc_exit") + b"\x00\x00")
    functions = section(3, b"\x01\x01")
    memory = section(5, b"\x01\x00\x01")
    exports = section(7, u(2 if start else 1) + name("memory") + b"\x02\x00" +
                      (name("_start") + b"\x00\x01" if start else b""))
    body = b"\x00" + code + b"\x0b"
    return header + types + imports + functions + memory + exports + section(10, b"\x01" + u(len(body)) + body)
for status in (0, 1, 123):
    leb = u(status) if status < 64 else bytes([status | 128, 0])
    (root / f"exit{status}.wasm").write_bytes(module(b"\x41" + leb + b"\x10\x00"))
(root / "normal-return.wasm").write_bytes(module(b""))
(root / "trap.wasm").write_bytes(module(b"\x00"))
(root / "bad-import.wasm").write_bytes(module(b"\x41\x01\x10\x00", namespace="missing"))
(root / "no-start.wasm").write_bytes(module(b"\x41\x01\x10\x00", start=False))
(root / "corrupt.wasm").write_bytes(b"not a WebAssembly module")
PYTEST
export MOCK_JAR="$repo/mock.jar" TRACE="$repo/trace"
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -euo pipefail
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
        # A successful producer with no output file is another runner failure.
        if [[ "$WASM_MODULE" != */missing-file.wasm ]]; then cp "$WASM_MODULE" "$2"; fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
echo reference-run >> "$TRACE"
exit "$REFERENCE_EXIT"
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=wasm DIFF_ENGINE=node NODE_BIN="${NODE_BIN:-node}" DIFF_WASM_STDLIB="$repo/wasm.kklib"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH KOTLINC_COROUTINES_JAR DIFF_ORACLE_CACHE_DIR
for module in exit0 exit1 exit123 normal-return corrupt bad-import no-start trap missing-file; do
    export WASM_MODULE="$repo/$module.wasm"
    case "$module" in exit0|normal-return) export REFERENCE_EXIT=0;; exit123) export REFERENCE_EXIT=123;; *) export REFERENCE_EXIT=1;; esac
    if [[ "$REFERENCE_EXIT" == 0 ]]; then
        printf '// DIFF_WASM\nfun main() {}\n' >"$repo/probe.kt"
    else
        printf '// DIFF_WASM\n// DIFF_EXPECT_EXIT: %s\nfun main() {}\n' "$REFERENCE_EXIT" >"$repo/probe.kt"
    fi
    direct_rc=0
    "$NODE_BIN" "$repo/Scripts/wasi_node_runner.mjs" "$WASM_MODULE" > "$repo/direct.out" 2> "$repo/direct.err" || direct_rc=$?
    [[ ! -s "$repo/direct.out" ]]
    : > "$TRACE"
    runner_rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt" > "$repo/out" 2> "$repo/err" || runner_rc=$?
    case "$module" in
        exit0|exit1|exit123|normal-return)
            [[ "$direct_rc" == "$REFERENCE_EXIT" && "$runner_rc" == 0 ]]
            grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
            ;;
        *)
            [[ "$direct_rc" == 125 && "$runner_rc" == 1 ]]
            grep -qF "Error" "$repo/direct.err"
            grep -F 'run kotlinc=1 kswiftc=125 expected=1' "$repo/out"
            grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
            ;;
    esac
    [[ "$(cat "$TRACE")" == $'stock\nreference-run\ncandidate' ]]
done
usage_rc=0
"$NODE_BIN" "$repo/Scripts/wasi_node_runner.mjs" > "$repo/direct.out" 2> "$repo/direct.err" || usage_rc=$?
[[ "$usage_rc" == 2 && ! -s "$repo/direct.out" ]]
grep -F 'usage: node wasi_node_runner.mjs <module.wasm>' "$repo/direct.err"
echo 'PASS real WASI guest exit statuses are distinct from Node runner failures and traps'
