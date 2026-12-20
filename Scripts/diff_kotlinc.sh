#!/usr/bin/env bash
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
KSWIFTC="${KSWIFTC:-$ROOT_DIR/.build/debug/kswiftc}"
KOTLINC="${KOTLINC:-kotlinc}"
JAVA_BIN="${JAVA_BIN:-java}"
DIFF_BACKEND="${DIFF_BACKEND:-native}"
COMPILE_TIMEOUT="${DIFF_COMPILE_TIMEOUT:-180}"
RUN_TIMEOUT="${DIFF_RUN_TIMEOUT:-30}"
DIFF_ENGINE="${DIFF_ENGINE:-node}"
DIFF_KSWIFTC_FLAGS="${DIFF_KSWIFTC_FLAGS:-}"
KOTLINC_CLASSPATH="${KOTLINC_CLASSPATH:-}"
BUILD_DIR="$ROOT_DIR/.build/diff-kotlinc"
ORACLE_WRITE="${DIFF_WRITE_ORACLE_DIR:-}"
ORACLE_READ="${DIFF_READ_ORACLE_DIR:-}"
ORACLE_TOOL="$SCRIPT_DIR/diff_kotlinc_oracle.py"
COROUTINES_VERSION="1.11.0"
COROUTINES_SHA256="d1d75aa01dffbb4d1c520e67e4c4e7f5f6174718e7cb4632412503f2f0e604fa"

usage() {
  cat <<'USAGE'
Usage: bash Scripts/diff_kotlinc.sh <file.kt|directory>

Compares compilation, process exit code, and stdout with kotlinc. Cases under
compile_fail/ pass when both compilers reject them.

Environment: KSWIFTC, KOTLINC, JAVA_BIN, DIFF_BACKEND (native|jvm|wasm),
DIFF_ENGINE (node|wasmtime), DIFF_STDLIB_LIBRARY, DIFF_JVM_STDLIB_JAR,
DIFF_WASM_STDLIB, DIFF_KSWIFTC_FLAGS, DIFF_STDLIB_COMPILE_TIMEOUT,
DIFF_COMPILE_TIMEOUT, DIFF_RUN_TIMEOUT, KOTLINC_CLASSPATH,
KOTLINC_COROUTINES_JAR, DIFF_WRITE_ORACLE_DIR, DIFF_READ_ORACLE_DIR.

Write mode records the union of ordinary reference cases, without running
kswiftc. Read mode requires matching data for every selected ordinary case.
Strict JVM runtime parity cases still run live in the JVM lane, because they
execute the official producer's bytecode against the candidate runtime.
Custom KOTLINC_CLASSPATH is supported by the ordinary (non-oracle) mode.
USAGE
}

if [[ $# -eq 1 && "$1" == "--help" ]]; then usage; exit 0; fi
if [[ $# -ne 1 ]]; then usage >&2; exit 1; fi
TARGET="$1"
if [[ ! -f "$TARGET" && ! -d "$TARGET" ]]; then echo "Target does not exist: $TARGET" >&2; exit 1; fi
case "$DIFF_BACKEND" in native|jvm|wasm) ;; *) echo "Invalid DIFF_BACKEND: $DIFF_BACKEND" >&2; exit 1 ;; esac

if [[ -n "$ORACLE_WRITE" && -n "$ORACLE_READ" ]]; then
  echo "DIFF_WRITE_ORACLE_DIR and DIFF_READ_ORACLE_DIR are mutually exclusive" >&2
  exit 1
fi
if [[ -n "$ORACLE_WRITE$ORACLE_READ" ]]; then
  [[ -z "$KOTLINC_CLASSPATH" ]] ||
    { echo "Custom KOTLINC_CLASSPATH is not supported by shared oracles" >&2; exit 1; }
  [[ "$COMPILE_TIMEOUT" =~ ^[0-9]+$ && "$RUN_TIMEOUT" =~ ^[0-9]+$ ]] ||
    { echo "Shared oracle timeouts must be integer seconds" >&2; exit 1; }
fi

require_tool() {
  local tool="$1"
  if [[ "$tool" == */* ]]; then
    [[ -x "$tool" ]] || { echo "Command not found: $tool" >&2; return 1; }
  else
    command -v "$tool" >/dev/null || { echo "Command not found: $tool" >&2; return 1; }
  fi
}

if [[ -z "$ORACLE_WRITE" ]]; then require_tool "$KSWIFTC"; fi
if [[ -z "$ORACLE_READ" ]]; then
  require_tool "$KOTLINC"
  require_tool "$JAVA_BIN"
elif [[ "$DIFF_BACKEND" == jvm ]]; then
  require_tool "$JAVA_BIN"
fi

TIMEOUT_BIN=""
if command -v timeout >/dev/null 2>&1; then TIMEOUT_BIN="$(command -v timeout)"
elif command -v gtimeout >/dev/null 2>&1; then TIMEOUT_BIN="$(command -v gtimeout)"; fi
run_with_timeout() {
  local seconds="$1"; shift
  if [[ -n "$TIMEOUT_BIN" ]]; then "$TIMEOUT_BIN" "$seconds" "$@"; else "$@"; fi
}

declare -a CASES=()
if [[ -f "$TARGET" ]]; then CASES=("$TARGET")
else while IFS= read -r file; do CASES+=("$file"); done < <(find "$TARGET" -type f -name '*.kt' | LC_ALL=C sort); fi
if [[ ${#CASES[@]} -eq 0 ]]; then echo "No .kt files found: $TARGET" >&2; exit 1; fi

backend_case() {
  local file="$1" backend="${2:-$DIFF_BACKEND}"
  if [[ "$file" == */compile_fail/*.kt && "$backend" != native ]]; then return 1; fi
  if [[ "$backend" == native ]]; then
    ! grep -Eq '^[[:space:]]*//[[:space:]]*DIFF_SKIP_NATIVE([[:space:]:]|$)' "$file"
  else
    local marker
    marker="$(printf '%s' "$backend" | tr '[:lower:]' '[:upper:]')"
    grep -Eq "^[[:space:]]*//[[:space:]]*DIFF_${marker}([[:space:]:]|$)" "$file"
  fi
}

strict_jvm_parity() {
  grep -Eq '^[[:space:]]*//[[:space:]]*DIFF_JVM_RUNTIME_PARITY:' "$1"
}

ordinary_reference_case() {
  local file="$1"
  backend_case "$file" native ||
    backend_case "$file" wasm ||
    { backend_case "$file" jvm && ! strict_jvm_parity "$file"; }
}

needs_coroutines() {
  grep -q 'kotlinx[.]coroutines' "$1"
}

# Use the pinned dependency only for cases referencing it. A lane-wide
# classpath would give common cases differing reference commands depending on
# whether a separate coroutine case was selected in that lane.
requires_coroutines=0
COROUTINES_JAR=""
if [[ -z "$ORACLE_READ" ]]; then
  for file in "${CASES[@]}"; do
    if [[ -n "$ORACLE_WRITE" ]]; then ordinary_reference_case "$file" || continue
    else backend_case "$file" || continue
    fi
    if needs_coroutines "$file"; then requires_coroutines=1; break; fi
  done
fi
if [[ $requires_coroutines -eq 1 && -z "$KOTLINC_CLASSPATH" ]]; then
  COROUTINES_JAR="${KOTLINC_COROUTINES_JAR:-$BUILD_DIR/kotlinx-coroutines-core-jvm-$COROUTINES_VERSION.jar}"
  if [[ ! -s "$COROUTINES_JAR" ]]; then
    mkdir -p "$(dirname "$COROUTINES_JAR")"
    curl -fSL --retry 3 --retry-delay 2 \
      "https://repo.maven.apache.org/maven2/org/jetbrains/kotlinx/kotlinx-coroutines-core-jvm/$COROUTINES_VERSION/kotlinx-coroutines-core-jvm-$COROUTINES_VERSION.jar" -o "$COROUTINES_JAR"
  fi
  if command -v shasum >/dev/null 2>&1; then actual_sha="$(shasum -a 256 "$COROUTINES_JAR" | awk '{print $1}')"
  else actual_sha="$(sha256sum "$COROUTINES_JAR" | awk '{print $1}')"; fi
  [[ "$actual_sha" == "$COROUTINES_SHA256" ]] || { echo "Coroutines jar checksum mismatch: $COROUTINES_JAR" >&2; exit 1; }
fi

if [[ -n "$ORACLE_WRITE" ]]; then
  mkdir -p "$ORACLE_WRITE"
  [[ -d "$ORACLE_WRITE" && ! -L "$ORACLE_WRITE" && -z "$(ls -A "$ORACLE_WRITE")" ]] ||
    { echo "Oracle output directory must be a new or empty real directory: $ORACLE_WRITE" >&2; exit 1; }
elif [[ -n "$ORACLE_READ" ]]; then
  [[ -d "$ORACLE_READ" && ! -L "$ORACLE_READ" ]] ||
    { echo "Oracle input directory not found: $ORACLE_READ" >&2; exit 1; }
fi

if [[ -z "$ORACLE_WRITE" ]]; then
mkdir -p "$BUILD_DIR"
case "$DIFF_BACKEND" in
  native)
    STDLIB="${DIFF_STDLIB_LIBRARY:-$BUILD_DIR/KSwiftKStdlib.kklib}"
    if [[ -z "${DIFF_STDLIB_LIBRARY:-}" ]]; then
      echo "Building native stdlib: $STDLIB"
      run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --stdlib-only --emit library -o "$STDLIB"
    fi
    [[ -f "$STDLIB/manifest.json" ]] || { echo "Invalid native stdlib artifact: $STDLIB" >&2; exit 1; }
    ;;
  jvm)
    JVM_STDLIB="${DIFF_JVM_STDLIB_JAR:-$BUILD_DIR/kswiftk-stdlib.jar}"
    if [[ -z "${DIFF_JVM_STDLIB_JAR:-}" ]]; then
      echo "Building JVM stdlib: $JVM_STDLIB"
      run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --stdlib-only --emit jar -o "$JVM_STDLIB"
    fi
    [[ -f "$JVM_STDLIB" ]] || { echo "JVM stdlib jar not found: $JVM_STDLIB" >&2; exit 1; }
    ;;
  wasm)
    WASM_STDLIB="${DIFF_WASM_STDLIB:-$BUILD_DIR/kswiftk-stdlib-wasm.kklib}"
    if [[ -z "${DIFF_WASM_STDLIB:-}" ]]; then
      echo "Building WASM stdlib: $WASM_STDLIB"
      run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --target wasm32-wasi --stdlib-only --emit library -o "$WASM_STDLIB"
    fi
    [[ -d "$WASM_STDLIB" ]] || { echo "WASM stdlib not found: $WASM_STDLIB" >&2; exit 1; }
    case "$DIFF_ENGINE" in
      node) command -v "${NODE_BIN:-node}" >/dev/null || { echo "Node is required for DIFF_ENGINE=node" >&2; exit 1; } ;;
      wasmtime) command -v "${WASMTIME_BIN:-wasmtime}" >/dev/null || { echo "wasmtime is required for DIFF_ENGINE=wasmtime" >&2; exit 1; } ;;
      *) echo "Invalid DIFF_ENGINE: $DIFF_ENGINE" >&2; exit 1 ;;
    esac
    ;;
esac
fi

declare -a CANDIDATE_FLAGS=()
if [[ -n "$DIFF_KSWIFTC_FLAGS" ]]; then read -r -a CANDIDATE_FLAGS <<< "$DIFF_KSWIFTC_FLAGS"; fi
TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-diff.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT

main_class() {
  unzip -p "$1" META-INF/MANIFEST.MF 2>/dev/null | tr -d '\r' | awk '
    /^Main-Class: / { value = substr($0, 13); reading = 1; next }
    reading && /^ / { value = value substr($0, 2); next }
    reading { print value; reading = 0 }
    END { if (reading) print value }
  ' | head -n 1
}

# Opt-in replacement for the four JVM producer/runtime combinations exercised
# by runRuntimeParity. Do not link the official runtime into the reference
# artifact: that would mask failures when this artifact consumes our stdlib.
run_jvm_runtime_parity() {
  local file="$1" dir="$2" mode="$3"
  local tool home official candidate reference pairing artifact runtime tag
  case "$mode" in class|jar) ;; *) echo "FAIL $file (invalid JVM runtime parity emit mode: $mode)"; return 1 ;; esac
  tool="$(command -v "$KOTLINC")" || return 1
  home="$(dirname "$(dirname "$(realpath "$tool")")")" || return 1
  if [[ -f "$home/libexec/lib/kotlin-reflect.jar" ]]; then home="$home/libexec"; fi
  if [[ ! -f "$home/lib/kotlin-stdlib.jar" || ! -f "$home/lib/kotlin-reflect.jar" ]]; then
    echo "FAIL $file (official kotlin-stdlib.jar or kotlin-reflect.jar missing under $home/lib)"
    return 1
  fi
  official="$home/lib/kotlin-stdlib.jar:$home/lib/kotlin-reflect.jar"
  reference="$dir/reference.jar"
  # The opt-in suites are single default-package sources with a single main,
  # exactly the source layout of the Swift parity harness.
  cp "$file" "$dir/hello.kt" || return 1
  if ! run_with_timeout "$COMPILE_TIMEOUT" "$KOTLINC" "$dir/hello.kt" -cp "$official" -d "$reference" \
      >"$dir/reference-compile.out" 2>"$dir/reference-compile.err"; then
    echo "FAIL $file (official producer compilation)"
    sed -n '1,80p' "$dir/reference-compile.err"
    return 1
  fi
  for pairing in official own; do
    if [[ "$pairing" == official ]]; then runtime="$official"; else runtime="$JVM_STDLIB"; fi
    candidate="$dir/candidate-$pairing"
    if [[ "$mode" == jar ]]; then candidate="$candidate.jar"; fi
    if ! run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --emit "$mode" --classpath "$runtime" \
        "${CANDIDATE_FLAGS[@]}" "$dir/hello.kt" -o "$candidate" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err"; then
      echo "FAIL $file (kswiftc producer, $pairing runtime compilation)"
      sed -n '1,80p' "$dir/candidate-compile.err"
      return 1
    fi
    for artifact in "$reference" "$candidate"; do
      tag="$(basename "$artifact")-$pairing"
      if ! run_with_timeout "$RUN_TIMEOUT" "$JAVA_BIN" -Xverify:all -cp "$artifact:$runtime" HelloKt \
           >"$dir/$tag.stdout" 2>"$dir/$tag.err" || [[ -s "$dir/$tag.err" ]]; then
        echo "FAIL $file ($tag nonzero exit or unexpected stderr)"
        sed -n '1,80p' "$dir/$tag.err"
        return 1
      fi
      if ! cmp -s "$dir/reference.jar-official.stdout" "$dir/$tag.stdout"; then
        echo "FAIL $file ($tag stdout differs)"
        diff -u "$dir/reference.jar-official.stdout" "$dir/$tag.stdout" || true
        return 1
      fi
    done
  done
  echo "PASS $file (JVM runtime parity, $mode)"
}

# Timing output is only captured by the producer. A reader preserves its own
# shorter reference timeout, even when the producer has a larger budget.
reference_command() {
  local timer="$1" out="$2" err="$3"; shift 3
  local TIMEFORMAT='%R'
  if [[ -n "$ORACLE_WRITE" ]]; then
    { time run_with_timeout "$@" >"$out" 2>"$err"; } 2>"$timer"
  else
    run_with_timeout "$@" >"$out" 2>"$err"
  fi
}

reference_profile() {
  if needs_coroutines "$1"; then printf 'coroutines:%s:%s\n' "$COROUTINES_VERSION" "$COROUTINES_SHA256"
  else printf 'stdlib\n'
  fi
}

run_reference() {
  local file="$1" dir="$2" ref_jar="$2/reference.jar"
  local cp_value="$KOTLINC_CLASSPATH" ref_main
  local cp_args=()
  if [[ -z "$cp_value" ]] && needs_coroutines "$file"; then cp_value="$COROUTINES_JAR"; fi
  [[ -z "$cp_value" ]] || cp_args=(-classpath "$cp_value")
  ref_compile=0 ref_run=0
  : >"$dir/reference.stdout"
  : >"$dir/reference.err"
  printf '0\n' >"$dir/reference.run.seconds"
  reference_command "$dir/reference.compile.seconds" "$dir/reference-compile.out" "$dir/reference-compile.err" \
    "$COMPILE_TIMEOUT" "$KOTLINC" -Xcontext-parameters "${cp_args[@]}" "$file" -include-runtime -d "$ref_jar" || ref_compile=$?
  if [[ "$file" != */compile_fail/*.kt && $ref_compile -eq 0 ]]; then
    ref_main="$(main_class "$ref_jar")" || return 1
    if [[ -z "$ref_main" ]]; then echo "FAIL $file (kotlinc jar has no Main-Class)"; return 1; fi
    reference_command "$dir/reference.run.seconds" "$dir/reference.stdout" "$dir/reference.err" \
      "$RUN_TIMEOUT" "$JAVA_BIN" -cp "$ref_jar${cp_value:+:$cp_value}" "$ref_main" || ref_run=$?
  fi
}

write_reference() {
  local file="$1" dir="$TEMP_DIR/$2" ref_compile ref_run
  mkdir -p "$dir" || return 1
  run_reference "$file" "$dir" || return 1
  python3 "$ORACLE_TOOL" write "$ORACLE_WRITE" "$file" "$dir" "$(reference_profile "$file")" \
    "$COMPILE_TIMEOUT" "$RUN_TIMEOUT" "$ref_compile" "$ref_run" || return 1
  echo "RECORDED $file"
}

run_case() {
  local file="$1" index="$2"
  local dir="$TEMP_DIR/$index"
  mkdir -p "$dir" || return 1
  local ref_compile=0 candidate_compile=0 ref_run=0 candidate_run=0
  local candidate_out="$dir/candidate"
  local xfail_reason
  xfail_reason="$(sed -n '1,8{s#^[[:space:]]*//[[:space:]]*XFAIL:[[:space:]]*##p;}' "$file" | head -n 1)"
  if [[ "$DIFF_BACKEND" == jvm ]] && strict_jvm_parity "$file"; then
    local parity_mode
    parity_mode="$(sed -n '1,8{s#^[[:space:]]*//[[:space:]]*DIFF_JVM_RUNTIME_PARITY:[[:space:]]*##p;}' "$file" | head -n 1)"
    if [[ -n "$xfail_reason" ]]; then echo "FAIL $file (strict JVM runtime parity cannot use XFAIL)"; return 1; fi
    run_jvm_runtime_parity "$file" "$dir" "$parity_mode"
    return $?
  fi
  if [[ -n "$ORACLE_READ" ]]; then
    local codes
    codes="$(python3 "$ORACLE_TOOL" read "$ORACLE_READ" "$file" "$dir" "$(reference_profile "$file")" \
      "$COMPILE_TIMEOUT" "$RUN_TIMEOUT")" || { echo "FAIL $file (shared oracle invalid)"; return 1; }
    read -r ref_compile ref_run <<<"$codes"
  else
    run_reference "$file" "$dir" || return 1
  fi

  if [[ "$file" == */compile_fail/*.kt ]]; then
    run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --no-stdlib --stdlib-library "$STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
      >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
    if [[ $ref_compile -ne 0 && $ref_compile -ne 124 && $candidate_compile -ne 0 && $candidate_compile -ne 124 ]]; then echo "PASS $file"; return 0; fi
    echo "FAIL $file (compile acceptance: kotlinc=$ref_compile kswiftc=$candidate_compile)"
    sed -n '1,80p' "$dir/reference-compile.err" "$dir/candidate-compile.err"
    return 1
  fi

  case "$DIFF_BACKEND" in
    native)
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --no-stdlib --stdlib-library "$STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      if [[ $candidate_compile -eq 0 ]]; then run_with_timeout "$RUN_TIMEOUT" "$candidate_out" >"$dir/candidate.stdout" 2>"$dir/candidate.err" || candidate_run=$?; fi
      ;;
    jvm)
      candidate_out="$dir/candidate.jar"
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --emit jar --classpath "$JVM_STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      if [[ $candidate_compile -eq 0 ]]; then
        local candidate_main
        candidate_main="$(main_class "$candidate_out")"
        if [[ -z "$candidate_main" ]]; then candidate_compile=1; echo "Candidate JVM jar has no Main-Class" >"$dir/candidate.err"
        else run_with_timeout "$RUN_TIMEOUT" "$JAVA_BIN" -Xverify:all -cp "$candidate_out:$JVM_STDLIB" "$candidate_main" >"$dir/candidate.stdout" 2>"$dir/candidate.err" || candidate_run=$?; fi
      fi
      ;;
    wasm)
      candidate_out="$dir/candidate.wasm"
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --target wasm32-wasi --no-stdlib --stdlib-library "$WASM_STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      if [[ $candidate_compile -eq 0 ]]; then
        if [[ "$DIFF_ENGINE" == node ]]; then run_with_timeout "$RUN_TIMEOUT" "${NODE_BIN:-node}" "$SCRIPT_DIR/wasi_node_runner.mjs" "$candidate_out" >"$dir/candidate.stdout" 2>"$dir/candidate.err" || candidate_run=$?
        else run_with_timeout "$RUN_TIMEOUT" "${WASMTIME_BIN:-wasmtime}" run "$candidate_out" >"$dir/candidate.stdout" 2>"$dir/candidate.err" || candidate_run=$?; fi
      fi
      ;;
  esac

  local stdout_diff=1
  if [[ $ref_compile -eq 0 && $candidate_compile -eq 0 ]]; then
    tr -d '\r' <"$dir/reference.stdout" >"$dir/reference.normalized"
    tr -d '\r' <"$dir/candidate.stdout" >"$dir/candidate.normalized"
    stdout_diff=0
    diff -u "$dir/reference.normalized" "$dir/candidate.normalized" >"$dir/stdout.diff" || stdout_diff=$?
  fi
  if [[ $ref_compile -eq 0 && $candidate_compile -eq 0 && $ref_run -eq $candidate_run && $ref_run -ne 124 && $candidate_run -ne 124 ]] \
    && [[ $stdout_diff -eq 0 ]]; then
    if [[ -n "$xfail_reason" ]]; then echo "XPASS $file ($xfail_reason)"; return 1; fi
    echo "PASS $file"; return 0
  fi

  if [[ -n "$xfail_reason" && $ref_compile -eq 0 && $candidate_compile -eq 0 \
    && $ref_run -eq 0 && $candidate_run -eq 0 && $stdout_diff -eq 1 ]]; then
    echo "XFAIL $file ($xfail_reason)"
    cat "$dir/stdout.diff"
    xfailed=$((xfailed + 1))
    return 0
  fi

  echo "FAIL $file (compile kotlinc=$ref_compile kswiftc=$candidate_compile; run kotlinc=$ref_run kswiftc=$candidate_run)"
  if [[ $ref_compile -ne 0 ]]; then sed -n '1,80p' "$dir/reference-compile.err"; fi
  if [[ $candidate_compile -ne 0 ]]; then sed -n '1,80p' "$dir/candidate-compile.err"; fi
  if [[ $ref_compile -eq 0 && $candidate_compile -eq 0 ]]; then
    cat "$dir/stdout.diff" 2>/dev/null || true
    if [[ $ref_run -ne 0 ]]; then sed -n '1,80p' "$dir/reference.err"; fi
    if [[ $candidate_run -ne 0 ]]; then sed -n '1,80p' "$dir/candidate.err"; fi
  fi
  return 1
}

if [[ -n "$ORACLE_WRITE" ]]; then
  written=0
  for file in "${CASES[@]}"; do
    if ordinary_reference_case "$file"; then
      written=$((written + 1))
      write_reference "$file" "$written" || exit 1
    fi
  done
  if [[ $written -eq 0 ]]; then echo "No shareable reference cases found: $TARGET" >&2; exit 1; fi
  echo "Shared kotlinc references recorded: $written"
  exit 0
fi

total=0 failed=0 skipped=0 xfailed=0
for file in "${CASES[@]}"; do
  if ! backend_case "$file"; then echo "SKIP $file (DIFF_BACKEND=$DIFF_BACKEND)"; skipped=$((skipped + 1)); continue; fi
  total=$((total + 1))
  run_case "$file" "$total" || failed=$((failed + 1))
done

echo "Summary: total=$total failed=$failed passed=$((total - failed - xfailed)) xfailed=$xfailed skipped=$skipped"
if [[ $total -eq 0 ]]; then echo "No cases selected for DIFF_BACKEND=$DIFF_BACKEND" >&2; exit 1; fi
[[ $failed -eq 0 ]]
