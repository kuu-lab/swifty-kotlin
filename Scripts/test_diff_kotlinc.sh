#!/usr/bin/env bash
set -euo pipefail

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-diff-exit-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/stdlib" "$tmp/jar/META-INF" "$tmp/compile_fail" "$tmp/tools/bin" "$tmp/tools/lib"
: > "$tmp/stdlib/manifest.json"
# The Wasm lane requires a published target-compatible artifact. Mock only
# the structural payloads; this still does not test the actual compiler.
mkdir -p "$tmp/wasm-stdlib/inline-kir"
printf '%s\n' '{"formatVersion":2,"moduleName":"KSwiftKStdlib","libraryKind":"stdlib","target":"wasm32-unknown-wasi","stdlibManifestHash":"mock","objects":[],"metadata":"metadata.bin","inlineKIRDir":"inline-kir"}' > "$tmp/wasm-stdlib/manifest.json"
: > "$tmp/wasm-stdlib/metadata.bin"

: > "$tmp/tools/lib/kotlin-stdlib.jar"
: > "$tmp/tools/lib/kotlin-reflect.jar"
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$tmp/jar/META-INF/MANIFEST.MF"
(cd "$tmp/jar" && zip -q "$tmp/mock.jar" META-INF/MANIFEST.MF)
export MOCK_JAR="$tmp/mock.jar"

cat > "$tmp/tools/bin/kotlinc" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [[ -n "${MOCK_OVERLAP_DIR:-}" ]]; then
  : > "$MOCK_OVERLAP_DIR/reference"
  for ((i = 0; i < 100; i++)); do
    [[ -f "$MOCK_OVERLAP_DIR/candidate" ]] && break
    sleep 0.02
  done
  [[ -f "$MOCK_OVERLAP_DIR/candidate" ]] || exit 91
fi
if [[ "${MOCK_REF_COMPILE_EXIT:-0}" -ne 0 ]]; then exit "$MOCK_REF_COMPILE_EXIT"; fi
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
  shift
done
exit 2
MOCK
cat > "$tmp/tools/bin/kswiftc" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [[ -n "${MOCK_OVERLAP_DIR:-}" ]]; then
  : > "$MOCK_OVERLAP_DIR/candidate"
  for ((i = 0; i < 100; i++)); do
    [[ -f "$MOCK_OVERLAP_DIR/reference" ]] && break
    sleep 0.02
  done
  [[ -f "$MOCK_OVERLAP_DIR/reference" ]] || exit 92
fi
printf '%s' "${MOCK_CANDIDATE_COMPILE_STDERR:-}" >&2
if [[ "${MOCK_CANDIDATE_COMPILE_EXIT:-0}" -ne 0 ]]; then exit "$MOCK_CANDIDATE_COMPILE_EXIT"; fi
mode=native
while [[ $# -gt 0 ]]; do
  case "$1" in
    --emit) mode="$2"; shift ;;
    --target) mode=wasm; shift ;;
    -o)
      case "$mode" in
        jar) cp "$MOCK_JAR" "$2" ;;
        class) mkdir -p "$2" ;;
        wasm) : > "$2" ;;
        native)
          cat > "$2" <<'PROGRAM'
#!/usr/bin/env bash
printf '%s' "${MOCK_CANDIDATE_STDOUT:-}"
printf '%s' "${MOCK_CANDIDATE_STDERR:-}" >&2
exit "${MOCK_CANDIDATE_EXIT:-0}"
PROGRAM
          chmod +x "$2"
          ;;
      esac
      exit 0
      ;;
  esac
  shift
done
exit 2
MOCK
cat > "$tmp/java" <<'MOCK'
#!/usr/bin/env bash
set -eu
if [[ "$*" == *candidate* ]]; then
  printf '%s' "${MOCK_CANDIDATE_STDOUT:-}"
  printf '%s' "${MOCK_CANDIDATE_STDERR:-}" >&2
  exit "${MOCK_CANDIDATE_EXIT:-0}"
fi
printf '%s' "${MOCK_REF_STDOUT:-}"
printf '%s' "${MOCK_REF_STDERR:-}" >&2
exit "${MOCK_REF_EXIT:-0}"
MOCK
cat > "$tmp/node" <<'MOCK'
#!/usr/bin/env bash
if [[ -n "${MOCK_CANDIDATE_RUNTIME_TRACE:-}" ]]; then : > "$MOCK_CANDIDATE_RUNTIME_TRACE"; fi
printf '%s' "${MOCK_CANDIDATE_STDOUT:-}"
printf '%s' "${MOCK_CANDIDATE_STDERR:-}" >&2
exit "${MOCK_CANDIDATE_EXIT:-0}"
MOCK
chmod +x "$tmp/tools/bin/kotlinc" "$tmp/tools/bin/kswiftc" "$tmp/java" "$tmp/node"
export KOTLINC="$tmp/tools/bin/kotlinc" KSWIFTC="$tmp/tools/bin/kswiftc" JAVA_BIN="$tmp/java" NODE_BIN="$tmp/node" WASMTIME_BIN="$tmp/node"
export DIFF_BACKEND=native DIFF_ENGINE=node DIFF_STDLIB_LIBRARY="$tmp/stdlib" DIFF_WASM_STDLIB="$tmp/stdlib" DIFF_JVM_STDLIB_JAR="$tmp/mock.jar"
unset KOTLINC_CLASSPATH

check() {
  local title="$1" status="$2" needle="$3" fixture="$4" rc=0
  shift 4
  env "$@" bash "$scripts/diff_kotlinc.sh" "$fixture" > "$tmp/output" 2>&1 || rc=$?
  if [[ "$rc" != "$status" ]] || ! grep -Fq "$needle" "$tmp/output"; then
    printf 'FAIL %s (runner exit %s, wanted %s; expected output: %s)\n' "$title" "$rc" "$status" "$needle" >&2
    cat "$tmp/output" >&2
    exit 1
  fi
  printf 'PASS %s\n' "$title"
}

export DIFF_WASM_STDLIB="$tmp/wasm-stdlib"
touch "$tmp/success.kt" "$tmp/compile_fail/invalid.kt"
printf '// DIFF_EXPECT_EXIT: 23\n' > "$tmp/intentional.kt"
printf '// DIFF_EXPECT_EXIT: 124\n' > "$tmp/reserved.kt"
printf '// DIFF_EXPECT_EXIT: 23\n// DIFF_EXPECT_EXIT: 23\n' > "$tmp/duplicate.kt"
printf '// DIFF_EXPECT_EXIT:\n' > "$tmp/malformed.kt"
printf '// XFAIL: known stdout mismatch\n' > "$tmp/xfail.kt"
printf '// XFAIL: known stdout mismatch\n// DIFF_EXPECT_EXIT: 23\n' > "$tmp/invalid_xfail.kt"
printf '// DIFF_EXPECT_EXIT: 23\n' > "$tmp/compile_fail/invalid_status.kt"
printf '// DIFF_JVM\n' > "$tmp/jvm.kt"
printf '// DIFF_WASM\n' > "$tmp/wasm.kt"
printf '// DIFF_WASM\n// XFAIL: known stdout mismatch\n' > "$tmp/wasm_xfail.kt"
printf '// DIFF_WASM\n// DIFF_EXPECT_EXIT: 23\n' > "$tmp/wasm_intentional.kt"
printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: class\n' > "$tmp/jvm_parity.kt"
printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: class\n// DIFF_EXPECT_EXIT: 23\n' > "$tmp/invalid_jvm_parity.kt"

printf '// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/empty_stderr.kt"
printf '// DIFF_EXPECT_STDERR_EMPTY\n// DIFF_EXPECT_EXIT: 23\n' > "$tmp/empty_stderr_exit.kt"
printf '// DIFF_EXPECT_STDERR_EMPTY: true\n' > "$tmp/malformed_stderr.kt"
printf '// DIFF_EXPECT_STDERR_EMPTY\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/duplicate_stderr.kt"
printf '\n\n\n\n\n\n\n\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/late_stderr.kt"
printf '// XFAIL: known stdout mismatch\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/xfail_stderr.kt"
printf '// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/compile_fail/stderr.kt"
printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: class\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/strict_stderr.kt"
printf '// DIFF_JVM\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/jvm_stderr.kt"
printf '// DIFF_WASM\n// DIFF_EXPECT_STDERR_EMPTY\n' > "$tmp/wasm_stderr.kt"

check 'unmarked stderr remains outside stdout parity' 0 "PASS $tmp/success.kt" "$tmp/success.kt" MOCK_REF_STDERR=ref MOCK_CANDIDATE_STDERR=own
check 'marked matching empty stderr succeeds' 0 "PASS $tmp/empty_stderr.kt" "$tmp/empty_stderr.kt" MOCK_REF_STDOUT=ok MOCK_CANDIDATE_STDOUT=ok
check 'marked reference stderr fails' 1 'expected empty runtime stderr' "$tmp/empty_stderr.kt" MOCK_REF_STDERR=ref
check 'marked candidate stderr fails' 1 'expected empty runtime stderr' "$tmp/empty_stderr.kt" MOCK_CANDIDATE_STDERR=own
check 'matching nonempty stderr still fails' 1 'expected empty runtime stderr' "$tmp/empty_stderr.kt" MOCK_REF_STDERR=same MOCK_CANDIDATE_STDERR=same
check 'marked empty stderr still requires stdout' 1 "FAIL $tmp/empty_stderr.kt" "$tmp/empty_stderr.kt" MOCK_REF_STDOUT=old MOCK_CANDIDATE_STDOUT=new
check 'marked empty stderr still requires exit' 1 'run kotlinc=1 kswiftc=1 expected=0' "$tmp/empty_stderr.kt" MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'marked intentional exit with empty stderr succeeds' 0 "PASS $tmp/empty_stderr_exit.kt" "$tmp/empty_stderr_exit.kt" MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=23
check 'malformed stderr marker fails' 1 'expected one DIFF_EXPECT_STDERR_EMPTY' "$tmp/malformed_stderr.kt"
check 'duplicate stderr marker fails' 1 'expected one DIFF_EXPECT_STDERR_EMPTY' "$tmp/duplicate_stderr.kt"
check 'late stderr marker fails' 1 'expected one DIFF_EXPECT_STDERR_EMPTY' "$tmp/late_stderr.kt"
check 'stderr marker incompatible with XFAIL' 1 'DIFF_EXPECT_STDERR_EMPTY cannot be used' "$tmp/xfail_stderr.kt"
check 'stderr marker incompatible with compile_fail' 1 'DIFF_EXPECT_STDERR_EMPTY cannot be used' "$tmp/compile_fail/stderr.kt"
check 'stderr marker incompatible with strict JVM parity' 1 'DIFF_EXPECT_STDERR_EMPTY cannot be used' "$tmp/strict_stderr.kt" DIFF_BACKEND=jvm
check 'ordinary JVM marker accepts empty stderr' 0 "PASS $tmp/jvm_stderr.kt" "$tmp/jvm_stderr.kt" DIFF_BACKEND=jvm
check 'ordinary JVM marker rejects candidate stderr' 1 'expected empty runtime stderr' "$tmp/jvm_stderr.kt" DIFF_BACKEND=jvm MOCK_CANDIDATE_STDERR=own
check 'ordinary WASM marker accepts empty stderr' 0 "PASS $tmp/wasm_stderr.kt" "$tmp/wasm_stderr.kt" DIFF_BACKEND=wasm

# Candidate compiler diagnostics are separate from both programs' stderr.
# KSwiftK's actual text renderer prints a bare diagnostic code; JSON output
# places that same code in a dedicated field.
wasm_stub='warning KSWIFTK-WASM-0001: 1 runtime callee(s) have no wasm implementation yet and were stubbed to return 0: kk_missing'
wasm_stub_legacy='warning [KSWIFTK-WASM-0001] 1 runtime callee(s) have no wasm implementation yet and were stubbed to return 0: kk_missing'
wasm_stub_json=$'{\n  "severity": 2,\n  "severityLabel": "warning",\n  "code": "KSWIFTK-WASM-0001",\n  "source": "kswiftk"\n}'
benign_warning='warning KSWIFTK-WASM-0002: unrelated codegen note mentioning KSWIFTK-WASM-0001'
check 'ordinary WASM accepts benign compiler warning' 0 "PASS $tmp/wasm_stderr.kt" "$tmp/wasm_stderr.kt" DIFF_BACKEND=wasm MOCK_CANDIDATE_COMPILE_STDERR="$benign_warning"
check 'WASM matching stdout cannot hide a zero stub' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm.kt" DIFF_BACKEND=wasm MOCK_REF_STDOUT=ok MOCK_CANDIDATE_STDOUT=ok MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub" MOCK_CANDIDATE_RUNTIME_TRACE="$tmp/stub-ran"
[[ ! -e "$tmp/stub-ran" ]]
check 'WASM empty runtime stderr marker cannot hide a compiler stub' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm_stderr.kt" DIFF_BACKEND=wasm MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"
check 'WASM legacy diagnostic formatting cannot hide a stub' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm.kt" DIFF_BACKEND=wasm MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub_legacy"
check 'WASM JSON diagnostics cannot hide a stub' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm.kt" DIFF_BACKEND=wasm DIFF_KSWIFTC_FLAGS='-Xdiagnostics json' MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub_json"
check 'WASM stub rejection also applies to Wasmtime' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm.kt" DIFF_BACKEND=wasm DIFF_ENGINE=wasmtime MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"
check 'WASM Wasmtime supported case still passes' 0 "PASS $tmp/wasm.kt" "$tmp/wasm.kt" DIFF_BACKEND=wasm DIFF_ENGINE=wasmtime
check 'WASM XFAIL cannot excuse a zero stub' 1 'WASM emitted zero-return stub diagnostic' "$tmp/wasm_xfail.kt" DIFF_BACKEND=wasm MOCK_REF_STDOUT=old MOCK_CANDIDATE_STDOUT=new MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"
grep -F 'Summary: total=1 failed=1 passed=0 xfailed=0' "$tmp/output"
check 'WASM unrelated XFAIL remains stdout-only' 0 "XFAIL $tmp/wasm_xfail.kt" "$tmp/wasm_xfail.kt" DIFF_BACKEND=wasm MOCK_REF_STDOUT=old MOCK_CANDIDATE_STDOUT=new MOCK_CANDIDATE_COMPILE_STDERR="$benign_warning"
check 'WASM genuine compile failure retains compiler exit' 1 'compile kotlinc=0 kswiftc=3' "$tmp/wasm.kt" DIFF_BACKEND=wasm MOCK_CANDIDATE_COMPILE_EXIT=3 MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"
check 'native compiler warning policy remains unchanged' 0 "PASS $tmp/success.kt" "$tmp/success.kt" MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"
check 'JVM compiler warning policy remains unchanged' 0 "PASS $tmp/jvm.kt" "$tmp/jvm.kt" DIFF_BACKEND=jvm MOCK_CANDIDATE_COMPILE_STDERR="$wasm_stub"

# A diagnostic-log read failure is not proof that there was no warning.
mkdir "$tmp/grep-bin"
export REAL_GREP="$(command -v grep)"
cat > "$tmp/grep-bin/grep" <<'GREP'
#!/usr/bin/env bash
if [[ "$*" == *candidate-compile.err* && "$*" == *KSWIFTK-WASM-0001* ]]; then exit 2; fi
exec "$REAL_GREP" "$@"
GREP
chmod +x "$tmp/grep-bin/grep"
check 'WASM stub-log read failure fails closed' 1 'could not scan WASM compiler diagnostics' "$tmp/wasm.kt" DIFF_BACKEND=wasm PATH="$tmp/grep-bin:$PATH" MOCK_CANDIDATE_RUNTIME_TRACE="$tmp/read-failure-ran"
[[ ! -e "$tmp/read-failure-ran" ]]
check 'ordinary WASM marker rejects candidate stderr' 1 'expected empty runtime stderr' "$tmp/wasm_stderr.kt" DIFF_BACKEND=wasm MOCK_CANDIDATE_STDERR=own

check 'matching successful exit' 0 "PASS $tmp/success.kt" "$tmp/success.kt" MOCK_REF_STDOUT=ok MOCK_CANDIDATE_STDOUT=ok
check 'matching unsuccessful exit is not parity' 1 'run kotlinc=1 kswiftc=1 expected=0' "$tmp/success.kt" MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'intentional exit 23 with equal output' 0 "PASS $tmp/intentional.kt" "$tmp/intentional.kt" MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=23 MOCK_REF_STDOUT=23 MOCK_CANDIDATE_STDOUT=23
check 'different code is rejected' 1 'run kotlinc=23 kswiftc=24 expected=23' "$tmp/intentional.kt" MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=24
check 'declared exit does not excuse unequal stdout' 1 "FAIL $tmp/intentional.kt" "$tmp/intentional.kt" MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=23 MOCK_REF_STDOUT=23 MOCK_CANDIDATE_STDOUT=24
check 'timeout cannot be an expected status' 1 'expected one DIFF_EXPECT_EXIT' "$tmp/reserved.kt" MOCK_REF_EXIT=124 MOCK_CANDIDATE_EXIT=124
check 'duplicate marker rejected' 1 'expected one DIFF_EXPECT_EXIT' "$tmp/duplicate.kt"
check 'empty marker rejected' 1 'expected one DIFF_EXPECT_EXIT' "$tmp/malformed.kt"
check 'XFAIL keeps stdout-only semantics' 0 "XFAIL $tmp/xfail.kt" "$tmp/xfail.kt" MOCK_REF_STDOUT=old MOCK_CANDIDATE_STDOUT=new
check 'XFAIL does not accept two crashes' 1 "FAIL $tmp/xfail.kt" "$tmp/xfail.kt" MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'XFAIL passing output becomes XPASS' 1 "XPASS $tmp/xfail.kt" "$tmp/xfail.kt"
check 'XFAIL cannot also declare exit' 1 'DIFF_EXPECT_EXIT cannot be used' "$tmp/invalid_xfail.kt"
check 'compile_fail still accepts both rejections' 0 "PASS $tmp/compile_fail/invalid.kt" "$tmp/compile_fail/invalid.kt" MOCK_REF_COMPILE_EXIT=1 MOCK_CANDIDATE_COMPILE_EXIT=1
check 'compile_fail does not use a runtime status' 1 'DIFF_EXPECT_EXIT cannot be used' "$tmp/compile_fail/invalid_status.kt" MOCK_REF_COMPILE_EXIT=1 MOCK_CANDIDATE_COMPILE_EXIT=1
check 'JVM ordinary parity rejects equal crashes' 1 'run kotlinc=1 kswiftc=1 expected=0' "$tmp/jvm.kt" DIFF_BACKEND=jvm MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'WASM ordinary parity rejects equal traps' 1 'run kotlinc=1 kswiftc=1 expected=0' "$tmp/wasm.kt" DIFF_BACKEND=wasm MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'WASM can assert an intentional process exit' 0 "PASS $tmp/wasm_intentional.kt" "$tmp/wasm_intentional.kt" DIFF_BACKEND=wasm MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=23
check 'strict JVM parity still passes' 0 '(JVM runtime parity, class)' "$tmp/jvm_parity.kt" DIFF_BACKEND=jvm MOCK_REF_STDOUT=ok MOCK_CANDIDATE_STDOUT=ok
check 'strict JVM parity still rejects equal crashes' 1 'nonzero exit or unexpected stderr' "$tmp/jvm_parity.kt" DIFF_BACKEND=jvm MOCK_REF_EXIT=1 MOCK_CANDIDATE_EXIT=1
check 'strict JVM parity cannot declare a nonzero exit' 1 'DIFF_EXPECT_EXIT cannot be used' "$tmp/invalid_jvm_parity.kt" DIFF_BACKEND=jvm

# Unselected inputs must report the same empty lane without requiring a
# nonexistent artifact (or a full stdlib producer) for that backend.
printf '// DIFF_JVM\n// DIFF_SKIP_NATIVE\n' > "$tmp/jvm_only.kt"
check 'native empty selection skips artifact preparation' 1 'No cases selected for DIFF_BACKEND=native' "$tmp/jvm_only.kt" DIFF_STDLIB_LIBRARY="$tmp/nonexistent"
check 'wasm empty selection skips artifact preparation' 1 'No cases selected for DIFF_BACKEND=wasm' "$tmp/success.kt" DIFF_BACKEND=wasm DIFF_WASM_STDLIB="$tmp/nonexistent"
check 'jvm empty selection ignores invalid unused artifact' 1 'No cases selected for DIFF_BACKEND=jvm' "$tmp/success.kt" DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="$tmp/nonexistent"
check 'native empty selection never starts a producer' 1 'No cases selected for DIFF_BACKEND=native' "$tmp/jvm_only.kt" DIFF_STDLIB_LIBRARY= MOCK_CANDIDATE_COMPILE_EXIT=91
check 'wasm empty selection never starts a producer' 1 'No cases selected for DIFF_BACKEND=wasm' "$tmp/success.kt" DIFF_BACKEND=wasm DIFF_WASM_STDLIB= MOCK_CANDIDATE_COMPILE_EXIT=91

# Require both compiler processes to overlap; check exit/status preservation.
mkdir "$tmp/overlap"
check 'parallel Native compiles overlap' 0 "PASS $tmp/success.kt" "$tmp/success.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_OVERLAP_DIR="$tmp/overlap" MOCK_REF_STDOUT=ok MOCK_CANDIDATE_STDOUT=ok
check 'parallel Native reference compile failure' 1 'compile kotlinc=2 kswiftc=0' "$tmp/success.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_REF_COMPILE_EXIT=2
check 'parallel Native candidate compile failure' 1 'compile kotlinc=0 kswiftc=3' "$tmp/success.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_CANDIDATE_COMPILE_EXIT=3
check 'parallel Native intentional exit' 0 "PASS $tmp/intentional.kt" "$tmp/intentional.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_REF_EXIT=23 MOCK_CANDIDATE_EXIT=23
check 'parallel Native XFAIL remains stdout-only' 0 "XFAIL $tmp/xfail.kt" "$tmp/xfail.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_REF_STDOUT=old MOCK_CANDIDATE_STDOUT=new
check 'parallel option does not alter compile-fail rejection' 0 "PASS $tmp/compile_fail/invalid.kt" "$tmp/compile_fail/invalid.kt" DIFF_PARALLEL_NATIVE_COMPILE=1 MOCK_REF_COMPILE_EXIT=1 MOCK_CANDIDATE_COMPILE_EXIT=1
check 'invalid parallel compile setting rejected' 1 'Invalid DIFF_PARALLEL_NATIVE_COMPILE' "$tmp/success.kt" DIFF_PARALLEL_NATIVE_COMPILE=2
