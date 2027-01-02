#!/usr/bin/env bash
set -eo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
KSWIFTC="${KSWIFTC:-$ROOT_DIR/.build/debug/kswiftc}"
KOTLINC="${KOTLINC:-kotlinc}"
JAVA_BIN="${JAVA_BIN:-java}"
DIFF_BACKEND="${DIFF_BACKEND:-native}"
DIFF_NATIVE_STDLIB_MODE="${DIFF_NATIVE_STDLIB_MODE:-artifact}"
COMPILE_TIMEOUT="${DIFF_COMPILE_TIMEOUT:-180}"
RUN_TIMEOUT="${DIFF_RUN_TIMEOUT:-30}"
DIFF_ENGINE="${DIFF_ENGINE:-node}"
DIFF_KSWIFTC_FLAGS="${DIFF_KSWIFTC_FLAGS:-}"
DIFF_PARALLEL_NATIVE_COMPILE="${DIFF_PARALLEL_NATIVE_COMPILE:-0}"
DIFF_ORACLE_CACHE_DIR="${DIFF_ORACLE_CACHE_DIR:-}"
KOTLINC_CLASSPATH="${KOTLINC_CLASSPATH:-}"
REQUESTED_KOTLINC_CLASSPATH="$KOTLINC_CLASSPATH"
BUILD_DIR="$ROOT_DIR/.build/diff-kotlinc"
COROUTINES_VERSION="1.11.0"
COROUTINES_SHA256="d1d75aa01dffbb4d1c520e67e4c4e7f5f6174718e7cb4632412503f2f0e604fa"

usage() {
  cat <<'USAGE'
Usage: bash Scripts/diff_kotlinc.sh <file.kt|directory>

Compares compilation and stdout with kotlinc. Runtime cases must exit 0
unless marked DIFF_EXPECT_EXIT. DIFF_EXPECT_STDERR_EMPTY additionally
requires both runtime stderr streams to be empty. Wasm cases that trap in an
unimplemented runtime callee fail, even for XFAIL cases. Cases under compile_fail/ pass
when both compilers reject them.

Environment: KSWIFTC, KOTLINC, JAVA_BIN, DIFF_BACKEND (native|jvm|wasm|wasm-js),
DIFF_ENGINE (node|wasmtime), DIFF_NATIVE_STDLIB_MODE (artifact|source),
DIFF_STDLIB_LIBRARY, DIFF_NATIVE_EXPECT_STDOUT (single Native file, raw bytes,
empty stderr and exit 0), DIFF_JVM_STDLIB_JAR, DIFF_JVM_OPTIMIZATION (O0|O2),
DIFF_WASM_STDLIB, DIFF_KSWIFTC_FLAGS, DIFF_STDLIB_COMPILE_TIMEOUT,
DIFF_COMPILE_TIMEOUT, DIFF_RUN_TIMEOUT, DIFF_PARALLEL_NATIVE_COMPILE (0|1),
KOTLINC_CLASSPATH,
KOTLINC_COROUTINES_JAR, DIFF_ORACLE_CACHE_DIR (optional private reference cache).
Cache only deterministic cases explicitly marked DIFF_CACHE_REFERENCE; compile_fail,
XFAIL, external classpath, strict JVM parity and wasm-js never use it. Candidate
compilation and execution always run. Use a private local directory (mode 0700).
DIFF_JVM_OPTIMIZATION selects only four-way class and jar parity profiles.
It cannot be combined with compiler flags or classpath overrides.
wasm-js is an opt-in no-stdlib, zero-argument Long export lane (Node only);
use DIFF_WASM_JS_EXPORT: <function> and DIFF_SKIP_NATIVE. O0/O2 by default.
USAGE
}

if [[ $# -eq 1 && "$1" == "--help" ]]; then usage; exit 0; fi
if [[ $# -ne 1 ]]; then usage >&2; exit 1; fi
if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" ]] &&
   [[ "$DIFF_BACKEND" != native || ! -f "$1" || ! -f "$DIFF_NATIVE_EXPECT_STDOUT" ]]; then
  echo "DIFF_NATIVE_EXPECT_STDOUT requires a single Native input and an expected stdout file" >&2
  exit 1
fi
declare -a JVM_OPTIMIZATION_FLAGS=()
if [[ ${DIFF_JVM_OPTIMIZATION+x} ]]; then
  if [[ "$DIFF_BACKEND" != jvm ]]; then
    echo "DIFF_JVM_OPTIMIZATION requires DIFF_BACKEND=jvm" >&2
    exit 1
  fi
  case "$DIFF_JVM_OPTIMIZATION" in
    O0|O2) JVM_OPTIMIZATION_FLAGS=("-$DIFF_JVM_OPTIMIZATION") ;;
    *) echo "Invalid DIFF_JVM_OPTIMIZATION (expected O0 or O2)" >&2; exit 1 ;;
  esac
  if [[ -n "$DIFF_KSWIFTC_FLAGS" || -n "$KOTLINC_CLASSPATH" ||
        -n "$JAVA_OPTS" || -n "$JDK_JAVA_OPTIONS" || -n "$JAVA_TOOL_OPTIONS" ||
        -n "$_JAVA_OPTIONS" || -n "$JDK_AOT_VM_OPTIONS" ]]; then
    echo "DIFF_JVM_OPTIMIZATION uses fixed compiler options and classpaths" >&2
    exit 1
  fi
fi
if [[ "$DIFF_BACKEND" == wasm-js ]]; then
  exec python3 "$SCRIPT_DIR/diff_wasm_js_exports.py" "$1"
fi
TARGET="$1"
if [[ ! -f "$TARGET" && ! -d "$TARGET" ]]; then echo "Target does not exist: $TARGET" >&2; exit 1; fi
case "$DIFF_BACKEND" in native|jvm|wasm) ;; *) echo "Invalid DIFF_BACKEND: $DIFF_BACKEND" >&2; exit 1 ;; esac
case "$DIFF_PARALLEL_NATIVE_COMPILE" in 0|1) ;; *) echo "Invalid DIFF_PARALLEL_NATIVE_COMPILE: $DIFF_PARALLEL_NATIVE_COMPILE" >&2; exit 1 ;; esac

case "$DIFF_NATIVE_STDLIB_MODE" in artifact|source) ;; *) echo "Invalid DIFF_NATIVE_STDLIB_MODE: $DIFF_NATIVE_STDLIB_MODE" >&2; exit 1 ;; esac
declare -a CANDIDATE_FLAGS=()
if [[ -n "$DIFF_KSWIFTC_FLAGS" ]]; then read -r -a CANDIDATE_FLAGS <<< "$DIFF_KSWIFTC_FLAGS"; fi
if [[ "$DIFF_BACKEND" == jvm ]]; then
  for flag in "${CANDIDATE_FLAGS[@]}"; do
    if [[ "$flag" == -O* ]]; then
      echo "Use DIFF_JVM_OPTIMIZATION instead of optimization flags in DIFF_KSWIFTC_FLAGS" >&2
      exit 1
    fi
  done
fi
if [[ "$DIFF_NATIVE_STDLIB_MODE" == source ]]; then
  if [[ "$DIFF_BACKEND" != native || -n "${DIFF_STDLIB_LIBRARY:-}" ]]; then
    echo "DIFF_NATIVE_STDLIB_MODE=source requires the native backend without DIFF_STDLIB_LIBRARY" >&2
    exit 1
  fi
  for flag in "${CANDIDATE_FLAGS[@]}"; do
    case "$flag" in
      --stdlib|--no-stdlib|--stdlib-from-source|--stdlib-only|--stdlib-library|--stdlib-library=*)
        echo "Conflicting stdlib option in DIFF_KSWIFTC_FLAGS for source mode: $flag" >&2
        exit 1 ;;
    esac
  done
elif [[ "$DIFF_BACKEND" == native ]]; then
  for flag in "${CANDIDATE_FLAGS[@]}"; do
    if [[ "$flag" == --stdlib-from-source ]]; then
      echo "Use DIFF_NATIVE_STDLIB_MODE=source instead of --stdlib-from-source in DIFF_KSWIFTC_FLAGS" >&2
      exit 1
    fi
  done
fi

for tool in "$KSWIFTC" "$KOTLINC" "$JAVA_BIN"; do
  if [[ "$tool" == */* ]]; then
    [[ -x "$tool" ]] || { echo "Command not found: $tool" >&2; exit 1; }
  else
    command -v "$tool" >/dev/null || { echo "Command not found: $tool" >&2; exit 1; }
  fi
done

TIMEOUT_BIN=""
if command -v timeout >/dev/null 2>&1; then TIMEOUT_BIN="$(command -v timeout)"
elif command -v gtimeout >/dev/null 2>&1; then TIMEOUT_BIN="$(command -v gtimeout)"; fi
run_with_timeout() {
  local seconds="$1"; shift
  # GNU timeout/gtimeout must escalate if the child ignores the initial TERM.
  # Preserve the existing direct invocation when no timeout tool is present.
  if [[ -n "$TIMEOUT_BIN" ]]; then "$TIMEOUT_BIN" --kill-after=1s "$seconds" "$@"; else "$@"; fi
}

declare -a CASES=()
if [[ -f "$TARGET" ]]; then
  CASES=("$TARGET")
else
  # Preserve literal path records, including embedded newlines. The empty
  # NUL record is emitted only after the complete pipe succeeds; no path can
  # be empty. A partial find/sort result or interrupted read must not run.
  discovery_complete=0
  while IFS= read -r -d '' file; do
    if [[ -z "$file" ]]; then
      discovery_complete=1
      break
    fi
    CASES+=("$file")
  done < <(find "$TARGET" -type f -name '*.kt' -print0 | LC_ALL=C sort -z && printf '\0')
  if [[ $discovery_complete -ne 1 ]]; then
    echo "Failed to discover .kt cases: $TARGET" >&2
    exit 1
  fi
fi
if [[ ${#CASES[@]} -eq 0 ]]; then echo "No .kt files found: $TARGET" >&2; exit 1; fi

backend_case() {
  local file="$1"
  if [[ "$file" == */compile_fail/*.kt && "$DIFF_BACKEND" != native ]]; then return 1; fi
  local status=0 marker
  if [[ "$DIFF_BACKEND" == native ]]; then
    grep -Eq '^[[:space:]]*//[[:space:]]*DIFF_SKIP_NATIVE([[:space:]:]|$)' "$file" || status=$?
  else
    # The backend was validated above; avoid spawning a case conversion
    # pipeline in both passes over every JVM/Wasm fixture.
    case "$DIFF_BACKEND" in
      jvm) marker=JVM ;;
      wasm) marker=WASM ;;
    esac
    grep -Eq "^[[:space:]]*//[[:space:]]*DIFF_${marker}([[:space:]:]|$)" "$file" || status=$?
  fi
  if (( status > 1 )); then
    echo "FAIL $file (could not scan backend case marker)" >&2
    return 2
  fi
  if [[ "$DIFF_BACKEND" == native ]]; then
    [[ "$status" == 1 ]]
  elif [[ "$status" == 0 && -n "${DIFF_JVM_OPTIMIZATION:-}" ]]; then
    # Reject broken headers even when their profile would otherwise be skipped.
    validate_jvm_runtime_parity_marker "$file" || return 2
    local mode
    mode="$(jvm_runtime_parity_mode "$file")" || return 2
    jvm_optimization_profile "$mode"
  else
    [[ "$status" == 0 ]]
  fi
}

is_source_domain() {
  local file="$1"
  [[ "$file" == */* ]] || file="./$file"
  [[ "${file%/*}" -ef "$SCRIPT_DIR/diff_source_cases" ]]
}

jvm_optimization_profile() {
  [[ "$1" == class || "$1" == jar ]]
}

jvm_runtime_parity_mode() {
  sed -n '1,8{s#^[[:space:]]*//[[:space:]]*DIFF_JVM_RUNTIME_PARITY:[[:space:]]*##p;}' "$1" | head -n 1
}

jvm_uses_only_official_runtime() {
  case "$1" in
    standalone-class|official-class|official-jar|official-class-with-classpath|official-jar-with-classpath|official-class-with-stdlib|official-class-stdlib-runtime|official-class-with-embedded-reference) return 0 ;;
    *) return 1 ;;
  esac
}

# Every strict profile shares the same header contract. Reject malformed
# metadata before resolving dependencies or building an unused stdlib.
validate_jvm_runtime_parity_marker() {
  local file="$1" count mode status=0
  count="$(grep -Ec '^[[:space:]]*//[[:space:]]*DIFF_JVM_RUNTIME_PARITY:' "$file")" || status=$?
  if (( status > 1 )); then
    echo "FAIL $file (could not read JVM runtime parity marker)" >&2
    return 1
  fi
  [[ "$count" != 0 ]] || return 0
  if ! mode="$(jvm_runtime_parity_mode "$file")"; then
    echo "FAIL $file (could not read JVM runtime parity marker)" >&2
    return 1
  fi
  if [[ "$count" != 1 || -z "$mode" ]]; then
    echo "FAIL $file (expected one nonempty DIFF_JVM_RUNTIME_PARITY marker in the first eight lines)" >&2
    return 1
  fi
  if ! jvm_uses_only_official_runtime "$mode"; then
    case "$mode" in
      class|jar|own-class-with-official-reference|m22-own-class|m22-blank-class-dual-runtime) ;;
      *) echo "FAIL $file (invalid JVM runtime parity emit mode: $mode)" >&2; return 1 ;;
    esac
  fi
  status=0
  grep -Eq '^[[:space:]]*//[[:space:]]*XFAIL:' "$file" || status=$?
  if (( status > 1 )); then
    echo "FAIL $file (could not read XFAIL marker)" >&2
    return 1
  elif (( status == 0 )); then
    echo "FAIL $file (strict JVM runtime parity cannot use XFAIL)" >&2
    return 1
  fi
}

# The WASI lane consumes a kklib, not a linked Wasm stdlib executable.
# Check the publication manifest and required paths before invoking tools.
# The compiler still owns binary metadata / inline-body parsing and exact
# bundled-source hash compatibility. Keep this preflight structural.
validate_wasm_stdlib() {
  local artifact="$1"
  if ! command -v python3 >/dev/null; then
    echo "python3 is required to validate WASM stdlib artifacts" >&2
    return 1
  fi
  python3 - "$artifact" <<'PY_WASM_STDLIB'
import json
import os
from pathlib import Path
import stat
import struct
import sys

artifact = sys.argv[1]

def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_object(pairs):
    result = {}
    for name, value in pairs:
        require(name not in result, "duplicate JSON object name in WASM manifest")
        result[name] = value
    return result

try:
    root = Path(artifact).resolve(strict=True)
    require(root.is_dir(), "artifact is not a directory")

    def contained(field, path, directory=False):
        require(isinstance(path, str) and bool(path), f"missing {field}")
        candidate = (root / path).resolve(strict=True)
        try:
            candidate.relative_to(root)
        except ValueError:
            raise ValueError(f"{field} escapes the artifact") from None
        require(candidate.is_dir() if directory else candidate.is_file(),
                f"{field} is not a {'directory' if directory else 'regular file'}")
        return candidate

    def fixed_header(path, size):
        # Recheck the already-resolved file on the descriptor; bounded and
        # nonblocking so a raced path cannot turn preflight into a FIFO read.
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            info = os.fstat(fd)
            require(stat.S_ISREG(info.st_mode), f"{path.name} is not a regular file")
            header = bytearray()
            while len(header) < size:
                chunk = os.read(fd, size - len(header))
                if not chunk:
                    break
                header.extend(chunk)
            return bytes(header), info.st_size
        finally:
            os.close(fd)

    # Defer the explicit non-JSON token check until normal parsing/validation
    # completes, preserving syntax, duplicate-name and existing schema errors.
    nonstandard_constants = set()
    with contained("manifest.json", "manifest.json").open("rb") as stream:
        manifest = json.load(stream, object_pairs_hook=unique_object,
                             parse_constant=nonstandard_constants.add)

    require(isinstance(manifest, dict), "manifest.json is not an object")
    # Current stdlib artifacts use manifest 2 and a declaration-owned index.
    # The CLI maps wasm32-wasi to the canonical wasm32-unknown-wasi target.
    require(type(manifest.get("formatVersion")) is int and
            manifest["formatVersion"] == 2, "unsupported formatVersion; rebuild stdlib artifact")
    require(manifest.get("target") == "wasm32-unknown-wasi",
            "expected target wasm32-unknown-wasi")
    require(manifest.get("libraryKind") == "stdlib", "expected libraryKind stdlib")
    for field in ("moduleName", "stdlibManifestHash"):
        require(isinstance(manifest.get(field), str) and bool(manifest[field]),
                f"missing {field}")
    # The importer intentionally tolerates missing metadata and defaults to
    # metadata.bin. Preserve that contract, as well as empty or absent
    # objects for Wasm. A current bundled member index is required.
    metadata = manifest.get("metadata")
    if not isinstance(metadata, str) or not metadata:
        metadata = "metadata.bin"
    metadata_path = contained("metadata", metadata)
    contained("inlineKIRDir", manifest.get("inlineKIRDir"), directory=True)
    index = manifest.get("bundledMemberIndex")
    if isinstance(index, str) and index:
        member_index_path = contained("bundledMemberIndex", index)
    else:
        require(manifest.get("precomputedSyntheticStubs") is not True,
                "precomputedSyntheticStubs requires bundledMemberIndex")
        require(False, "missing bundledMemberIndex; rebuild stdlib artifact")
    objects = manifest.get("objects")
    if isinstance(objects, list) and all(isinstance(path, str) for path in objects):
        for path in objects:
            contained("objects entry", path)
    require(not nonstandard_constants, "non-standard JSON constant in WASM manifest")

    # Cheap outer-wire admission only. The compiler validates every actual
    # index entry and body lazily; reject obsolete/truncated files before
    # dependency provisioning and stock compiler work.
    magic = b"kklib-metadata-v3\n"
    header, file_size = fixed_header(metadata_path, len(magic) + 16)
    require(len(header) == len(magic) + 16 and header.startswith(magic),
            "malformed or obsolete compact metadata; rebuild stdlib artifact")
    records, strings, string_bytes, entry_width = struct.unpack("<IIII", header[len(magic):])
    require(entry_width == 80 and strings >= 1 and string_bytes >= strings * 4
            and file_size >= len(header) + string_bytes + records * entry_width,
            "malformed or obsolete compact metadata; rebuild stdlib artifact")
    header, file_size = fixed_header(member_index_path, 12)
    require(len(header) == 12 and header[:4] == b"KKMI",
            "malformed or obsolete bundled member index; rebuild stdlib artifact")
    version, entries = struct.unpack("<II", header[4:])
    require(version == 2 and entries <= 2_000_000 and file_size >= 12 + entries * 12
            and (entries != 0 or file_size == 12),
            "malformed or obsolete bundled member index; rebuild stdlib artifact")
    # Match current project-library admission after structural readiness, so
    # existing malformed-artifact diagnostics retain their precedence.
    require(manifest.get("sourceVarargStorageABI") == "array-v1",
            "unsupported sourceVarargStorageABI; rebuild stdlib artifact")
except (OSError, ValueError, RuntimeError) as error:
    print(f"Invalid WASM stdlib artifact: {artifact}: {error}", file=sys.stderr)
    sys.exit(1)
PY_WASM_STDLIB
}

# Resolve selected inputs and their prerequisites before any dependency download
# or stdlib producer. An excluded single-file target needs neither.
selected=0
requires_coroutines=0
requires_jvm_stdlib=0
for file in "${CASES[@]}"; do
  if backend_case "$file"; then :; else
    [[ $? -eq 1 ]] || exit 1
    continue
  fi
  selected=$((selected + 1))
  if is_source_domain "$file"; then
    if [[ "$DIFF_NATIVE_STDLIB_MODE" != source ]]; then
      echo "FAIL $file (requires DIFF_NATIVE_STDLIB_MODE=source)" >&2
      exit 1
    fi
    if [[ ! -f "${file%.kt}.out" ]]; then
      echo "FAIL $file (missing fixed Native source stdout: ${file%.kt}.out)" >&2
      exit 1
    fi
  fi
  if [[ "$DIFF_BACKEND" == jvm ]]; then
    if [[ -z "${DIFF_JVM_OPTIMIZATION:-}" ]]; then
      validate_jvm_runtime_parity_marker "$file" || exit 1
    fi
    mode="$(jvm_runtime_parity_mode "$file")"
    if ! jvm_uses_only_official_runtime "$mode"; then requires_jvm_stdlib=1; fi
    # These fixed classpaths never include a separate coroutine dependency.
    if [[ "$mode" == own-class-with-official-reference || -n "${DIFF_JVM_OPTIMIZATION:-}" ]]; then continue; fi
  fi
  if [[ $requires_coroutines -eq 0 ]]; then
    coroutine_status=0
    grep -Eq '^[[:space:]]*import[[:space:]]+kotlinx\.coroutines' "$file" || coroutine_status=$?
    case "$coroutine_status" in
      0) requires_coroutines=1 ;;
      1) ;;
      *) echo "FAIL $file (could not scan coroutine dependency marker)" >&2; exit 1 ;;
    esac
  fi
done
if [[ $selected -eq 0 ]]; then
  for file in "${CASES[@]}"; do echo "SKIP $file (DIFF_BACKEND=$DIFF_BACKEND)"; done
  echo "Summary: total=0 failed=0 passed=0 xfailed=0 skipped=${#CASES[@]}"
  echo "No cases selected for DIFF_BACKEND=$DIFF_BACKEND${DIFF_JVM_OPTIMIZATION:+ (DIFF_JVM_OPTIMIZATION requires four-way class or jar parity)}" >&2
  exit 1
fi
# An invalid explicit Wasm artifact should never trigger dependency fetches
# or a replacement stdlib build. An unselected lane already exited above.
if [[ "$DIFF_BACKEND" == wasm && -n "${DIFF_WASM_STDLIB:-}" ]]; then
  validate_wasm_stdlib "$DIFF_WASM_STDLIB" || exit 1
fi
if [[ $requires_coroutines -eq 1 && -z "$KOTLINC_CLASSPATH" ]]; then
  COROUTINES_JAR="${KOTLINC_COROUTINES_JAR:-$BUILD_DIR/kotlinx-coroutines-core-jvm-$COROUTINES_VERSION.jar}"
  if [[ ! -s "$COROUTINES_JAR" ]]; then
    mkdir -p "$(dirname "$COROUTINES_JAR")"
    for attempt in 1 2 3 4 5 6; do
      curl -fSL --retry 3 --connect-timeout 30 --max-time 120 \
        "https://repo.maven.apache.org/maven2/org/jetbrains/kotlinx/kotlinx-coroutines-core-jvm/$COROUTINES_VERSION/kotlinx-coroutines-core-jvm-$COROUTINES_VERSION.jar" -o "$COROUTINES_JAR" && break
      rm -f "$COROUTINES_JAR"
      [[ $attempt -lt 6 ]] || { echo "Could not download the coroutines jar after $attempt attempts" >&2; exit 1; }
      echo "Coroutines jar download attempt $attempt failed; retrying in $((attempt * 20))s" >&2
      sleep $((attempt * 20))
    done
  fi
  if command -v shasum >/dev/null 2>&1; then actual_sha="$(shasum -a 256 < "$COROUTINES_JAR" | awk '{print $1}')"
  else actual_sha="$(sha256sum < "$COROUTINES_JAR" | awk '{print $1}')"; fi
  [[ "$actual_sha" == "$COROUTINES_SHA256" ]] || { echo "Coroutines jar checksum mismatch: $COROUTINES_JAR" >&2; exit 1; }
  KOTLINC_CLASSPATH="$COROUTINES_JAR"
fi

mkdir -p "$BUILD_DIR"
case "$DIFF_BACKEND" in
  native)
    if [[ "$DIFF_NATIVE_STDLIB_MODE" == source ]]; then
      echo "Using source-backed native stdlib (no artifact producer or default library)"
      NATIVE_STDLIB_ARGS=(--stdlib-from-source)
    else
      STDLIB="${DIFF_STDLIB_LIBRARY:-$BUILD_DIR/KSwiftKStdlib.kklib}"
      if [[ -z "${DIFF_STDLIB_LIBRARY:-}" ]]; then
        echo "Building native stdlib: $STDLIB"
        run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --stdlib-only --emit library -o "$STDLIB"
      fi
      [[ -f "$STDLIB/manifest.json" ]] || { echo "Invalid native stdlib artifact: $STDLIB" >&2; exit 1; }
      NATIVE_STDLIB_ARGS=(--no-stdlib --stdlib-library "$STDLIB")
    fi
    ;;
  jvm)
    JVM_STDLIB=""
    if [[ $requires_jvm_stdlib -eq 1 ]]; then
      JVM_STDLIB="${DIFF_JVM_STDLIB_JAR:-$BUILD_DIR/kswiftk-stdlib.jar}"
      if [[ -z "${DIFF_JVM_STDLIB_JAR:-}" ]]; then
        echo "Building JVM stdlib: $JVM_STDLIB"
        run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --stdlib-only --emit jar -o "$JVM_STDLIB"
      fi
      [[ -f "$JVM_STDLIB" ]] || { echo "JVM stdlib jar not found: $JVM_STDLIB" >&2; exit 1; }
    fi
    ;;
  wasm)
    WASM_STDLIB="${DIFF_WASM_STDLIB:-$BUILD_DIR/kswiftk-stdlib-wasm.kklib}"
    if [[ -z "${DIFF_WASM_STDLIB:-}" ]]; then
      echo "Building WASM stdlib: $WASM_STDLIB"
      run_with_timeout "${DIFF_STDLIB_COMPILE_TIMEOUT:-600}" "$KSWIFTC" --target wasm32-wasi --stdlib-only --emit library -o "$WASM_STDLIB"
      validate_wasm_stdlib "$WASM_STDLIB" || exit 1
    fi
    case "$DIFF_ENGINE" in
      node) command -v "${NODE_BIN:-node}" >/dev/null || { echo "Node is required for DIFF_ENGINE=node" >&2; exit 1; } ;;
      wasmtime) command -v "${WASMTIME_BIN:-wasmtime}" >/dev/null || { echo "wasmtime is required for DIFF_ENGINE=wasmtime" >&2; exit 1; } ;;
      *) echo "Invalid DIFF_ENGINE: $DIFF_ENGINE" >&2; exit 1 ;;
    esac
    ;;
esac

TEMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-diff.XXXXXX")"
trap 'rm -rf "$TEMP_DIR"' EXIT

# OpenJDK selects source-file mode for an existing case-insensitive .java path once it
# has reached a non-option class argument. Do not execute that path
# instead of the class in the selected archive.
main_class_selects_source_file() {
  [[ "$1" != -* && "$1" != @* && "$1" == *.[jJ][aA][vV][aA] && -e "$1" ]]
}

manifest_member_unique() {
  local matches
  # Java can recognize differently cased manifest members as the same
  # identity. The fixed ASCII bracket pattern matches only that path.
  if ! matches="$(UNZIP= UNZIPOPT= ZIPINFO= ZIPINFOOPT= unzip -Z1 "$1" \
      '[Mm][Ee][Tt][Aa]-[Ii][Nn][Ff]/[Mm][Aa][Nn][Ii][Ff][Ee][Ss][Tt].[Mm][Ff]' 2>/dev/null)"; then
    return 1
  fi
  [[ "$matches" == META-INF/MANIFEST.MF ]]
}

main_class() {
  # Only the main manifest section names the application launcher. Keep
  # consuming later sections so CRC/read errors still reach pipefail.
  unzip -p "$1" META-INF/MANIFEST.MF 2>/dev/null | tr -d '\r' | awk '
    past_main { next }
    /^$/ { reading = 0; past_main = 1; next }
    /^[Mm][Aa][Ii][Nn]-[Cc][Ll][Aa][Ss][Ss]: / { main_count++ }
    /^Main-Class: / { value = substr($0, 13); reading = 1; found = 1; next }
    reading && /^ / { value = value substr($0, 2); next }
    reading { reading = 0 }
    END {
      # Attribute names are case-insensitive and must be unique in the
      # main section. Defer output until the complete stream is consumed.
      if (main_count > 1) exit 1
      if (found) print value
    }
  '
}

# Each ordinary produced JAR must contain its own declared launcher.
# The Java classpath would otherwise find a matching name in the runtime,
# or return a startup status that can look like the expected guest exit.
jar_main_entry() {
  local entry="${2//.//}.class" matches
  # Info-ZIP matches archive member patterns, not just literal names.
  # Escape every wildcard and a leading dash before passing it to unzip.
  entry="${entry//\\/\\\\}"
  entry="${entry//\[/\\[}"
  entry="${entry//\*/\\*}"
  entry="${entry//\?/\\?}"
  [[ "$entry" != -* ]] || entry="\\$entry"
  if ! matches="$(UNZIP= UNZIPOPT= ZIPINFO= ZIPINFOOPT= unzip -Z1 "$1" "$entry" 2>/dev/null)"; then
    return 1
  fi
  # The producer emits a unique member; reject a missing or ambiguous one.
  [[ -n "$matches" && "$matches" != *$'\n'* ]] &&
    UNZIP= UNZIPOPT= ZIPINFO= ZIPINFOOPT= unzip -tqq "$1" "$entry" >/dev/null 2>&1
}

official_jvm_runtime() {
  local file="$1" preference="${2:-lib}" tool home
  tool="$(command -v "$KOTLINC")" || return 1
  home="$(dirname "$(dirname "$(realpath "$tool")")")" || return 1
  # runM11 prefers lib; the existing four-way profile keeps its libexec preference.
  if [[ -f "$home/libexec/lib/kotlin-reflect.jar" ]] &&
      [[ "$preference" == libexec || ! -f "$home/lib/kotlin-reflect.jar" ]]; then
    home="$home/libexec"
  fi
  if [[ ! -f "$home/lib/kotlin-stdlib.jar" || ! -f "$home/lib/kotlin-reflect.jar" ]]; then
    echo "FAIL $file (official kotlin-stdlib.jar or kotlin-reflect.jar missing under $home/lib)" >&2
    return 1
  fi
  printf '%s\n' "$home/lib/kotlin-stdlib.jar:$home/lib/kotlin-reflect.jar"
}

# Keep any program stderr, including a repeated or later launcher-like line.
only_jvm_launcher_notes() {
  local stderr name prefix note consumed
  local notes=()
  # The sentinel preserves trailing newlines; do not let it mask a failed
  # read and turn an unreadable stderr stream into an empty one.
  if ! stderr="$(cat "$1" && printf '.')"; then
    echo "error: could not read JVM runtime stderr: $1" >&2
    return 1
  fi
  stderr="${stderr%.}"
  # Shell command substitution cannot preserve NUL bytes. Do not classify
  # a lossy capture as empty or only launcher notes.
  if ! cmp -s "$1" <(printf '%s' "$stderr"); then
    return 1
  fi
  for name in JDK_JAVA_OPTIONS JAVA_TOOL_OPTIONS _JAVA_OPTIONS JDK_AOT_VM_OPTIONS; do
    if [[ ${!name+x} ]]; then
      prefix=""
      if [[ "$name" == JDK_JAVA_OPTIONS ]]; then prefix="NOTE: "; fi
      notes+=("${prefix}Picked up $name: ${!name}"$'\n')
    fi
  done
  for ((consumed = 0; consumed < ${#notes[@]}; consumed++)); do
    for note in "${!notes[@]}"; do
      if [[ -n "${notes[note]}" && "$stderr" == "${notes[note]}"* ]]; then
        stderr="${stderr#"${notes[note]}"}"
        notes[note]=""
        break
      fi
    done
  done
  [[ -z "$stderr" ]]
}

# Retain the compiler/timeout status before reporting a failed strict parity leg.
# GNU timeout reports 124 for its deadline; a child can also return 124 itself.
report_jvm_compile_failure() {
  local file="$1" stage="$2" status="$3" stderr="$4"
  local detail="exit=$status"
  if [[ "$status" -eq 124 && -n "$TIMEOUT_BIN" ]]; then
    detail="$detail; timeout status (limit=${COMPILE_TIMEOUT}s)"
  elif [[ "$status" -eq 137 ]]; then
    detail="$detail; possible SIGKILL (137 status)"
  fi
  echo "FAIL $file ($stage; $detail)"
  sed -n '1,80p' "$stderr"
}

# Shared mechanics for strict JVM parity legs. Callers still own their
# producer order, arguments, stderr policy, comparison timing and labels.
jvm_compile_leg() {
  local file="$1" stage="$2" log_prefix="$3"; shift 3
  if run_with_timeout "$COMPILE_TIMEOUT" "$@" >"$log_prefix.out" 2>"$log_prefix.err"; then return 0; fi
  echo "FAIL $file ($stage)"
  sed -n '1,80p' "$log_prefix.err"
  return 1
}

jvm_no_stderr() { [[ ! -s "$1" ]]; }

jvm_run_leg() {
  local file="$1" label="$2" log_prefix="$3" stderr_ok="$4"; shift 4
  if run_with_timeout "$RUN_TIMEOUT" "$@" >"$log_prefix.stdout" 2>"$log_prefix.err" && "$stderr_ok" "$log_prefix.err"; then return 0; fi
  echo "FAIL $file ($label nonzero exit or unexpected stderr)"
  sed -n '1,80p' "$log_prefix.err"
  return 1
}

jvm_same_stdout() {
  if cmp -s "$3" "$4"; then return 0; fi
  echo "FAIL $1 ($2)"
  diff -u "$3" "$4" || true
  return 1
}

# The Swift runM11 contract: both producers run against official Kotlin jars;
# only explicitly opted-in candidates compile with that classpath.
run_jvm_official_runtime_parity() {
  local file="$1" dir="$2" profile="$3" mode official candidate reference artifact tag runtime_cp
  local candidate_classpath=() reference_flags=(-Xcontext-parameters)
  mode="${profile#official-}"
  mode="${mode#standalone-}"
  mode="${mode%-with-classpath}"
  mode="${mode%-with-stdlib}"
  mode="${mode%-stdlib-runtime}"
  if [[ "$profile" == standalone-class && ( -n "$DIFF_KSWIFTC_FLAGS" || -n "$KOTLINC_CLASSPATH" ) ]]; then
    echo "FAIL $file (standalone-class uses fixed compiler options and classpaths)"
    return 1
  fi
  official="$(official_jvm_runtime "$file")" || return 1
  # Each official JAR path shares the same home; a second delimiter
  # therefore means a literal path would be split into other classpath entries.
  if [[ "$official" == *:*:* ]]; then
    echo "FAIL $file (ambiguous official JVM runtime classpath)"
    return 1
  fi
  # Historical stdlib-only probes deliberately omit kotlin-reflect at both
  # compilation and execution and use stock kotlinc without context flags.
  if [[ "$profile" == official-class-with-stdlib || "$profile" == official-class-stdlib-runtime ]]; then
    official="${official%%:*}"
    reference_flags=()
  fi
  if [[ "$profile" == *-with-classpath || "$profile" == official-class-with-stdlib ]]; then
    candidate_classpath=(--classpath "$official")
  fi
  candidate="$dir/candidate"
  if [[ "$mode" == jar ]]; then candidate="$candidate.jar"; fi
  reference="$dir/reference.jar"
  cp "$file" "$dir/hello.kt" || return 1
  run_with_timeout "$COMPILE_TIMEOUT" "$KOTLINC" "${reference_flags[@]}" "$dir/hello.kt" -cp "$official" -d "$reference" \
      >"$dir/reference-compile.out" 2>"$dir/reference-compile.err" || {
    report_jvm_compile_failure "$file" "official producer compilation" "$?" "$dir/reference-compile.err"
    return 1
  }
  run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --emit "$mode" -m JVMTest -jvm-target 1.8 \
      "${CANDIDATE_FLAGS[@]}" "${candidate_classpath[@]}" "$dir/hello.kt" -o "$candidate" \
      >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || {
    report_jvm_compile_failure "$file" "kswiftc official-runtime parity compilation" "$?" "$dir/candidate-compile.err"
    return 1
  }
  for artifact in "$reference" "$candidate"; do
    tag="$(basename "$artifact")"
    runtime_cp="$artifact:$official"
    if [[ "$profile" == standalone-class && "$artifact" == "$candidate" ]]; then runtime_cp="$artifact"; fi
    jvm_run_leg "$file" "$tag" "$dir/$tag" only_jvm_launcher_notes \
        "$JAVA_BIN" -Xverify:all -Dfile.encoding=UTF-8 -cp "$runtime_cp" HelloKt || return 1
  done
  jvm_same_stdout "$file" "official-runtime parity stdout differs" "$dir/reference.jar.stdout" "$dir/$(basename "$candidate").stdout" || return 1
  echo "PASS $file (JVM official-runtime parity, $profile)"
}

# The Swift runM10 class contract. Never put reference user code on the
# candidate classpath: only the Kotlin classes bundled by kotlinc are shared.
run_jvm_embedded_reference_parity() (
  local file="$1" dir="$2" variant compiler stock java
  if [[ -n "$DIFF_KSWIFTC_FLAGS" || -n "$KOTLINC_CLASSPATH" || "$dir" == *:* ]]; then
    echo "FAIL $file (embedded-reference parity uses fixed compiler options and classpaths)"
    return 1
  fi
  # Preserve caller-relative tool paths when stock kotlinc runs inside the case.
  compiler="$(command -v "$KSWIFTC")" || return 1
  stock="$(command -v "$KOTLINC")" || return 1
  java="$(command -v "$JAVA_BIN")" || return 1
  [[ "$compiler" == /* ]] || compiler="$PWD/$compiler"
  [[ "$stock" == /* ]] || stock="$PWD/$stock"
  [[ "$java" == /* ]] || java="$PWD/$java"
  cp "$file" "$dir/hello.kt" || return 1
  cd "$dir" || return 1
  dir="$(pwd -P)" || return 1
  jvm_compile_leg "$file" "kswiftc embedded-reference parity compilation" "candidate-compile" \
      "$compiler" --emit class -m JVMTest -jvm-target 1.8 \
      "$dir/hello.kt" -o "$dir/classes" || return 1
  jvm_compile_leg "$file" "embedded reference producer compilation" "reference-compile" \
      "$stock" hello.kt -include-runtime -d reference.jar || return 1
  if ! UNZIP= UNZIPOPT= unzip -qq reference.jar 'kotlin/*.class' -d official-runtime >/dev/null 2>extract.err; then
    echo "FAIL $file (extracting Kotlin classes from embedded reference)"
    sed -n '1,80p' extract.err
    return 1
  fi
  for variant in candidate reference; do
    local launch=()
    if [[ "$variant" == candidate ]]; then
      launch=(-cp "$dir/classes:$dir/official-runtime" HelloKt)
    else
      launch=(-jar "$dir/reference.jar")
    fi
    jvm_run_leg "$file" "$variant" "$variant" only_jvm_launcher_notes \
        "$java" -Xverify:all -Dfile.encoding=UTF-8 "${launch[@]}" || return 1
  done
  jvm_same_stdout "$file" "embedded-reference parity stdout differs" reference.stdout candidate.stdout || return 1
  echo "PASS $file (JVM official-runtime parity, official-class-with-embedded-reference)"
)

# The M22 class fixture compiles once without a classpath. Its identical
# classes must run against both runtimes; recompiling for either runtime
# would skip the no-compile-classpath contract.
run_jvm_m22_blank_class_dual_runtime() {
  local file="$1" dir="$2" official tag classpath
  if [[ -n "$DIFF_KSWIFTC_FLAGS" || -n "$KOTLINC_CLASSPATH" ]]; then
    echo "FAIL $file (M22 dual-runtime parity uses fixed compiler options and classpaths)"
    return 1
  fi
  official="$(official_jvm_runtime "$file")" || return 1
  if [[ "$dir" == *:* || "$JVM_STDLIB" == *:* || "$official" != *.jar:*.jar || "${official#*:}" == *:* ]]; then
    echo "FAIL $file (ambiguous JVM dual-runtime classpath)"
    return 1
  fi
  if [[ "$JVM_STDLIB" -ef "${official%%:*}" || "$JVM_STDLIB" -ef "${official#*:}" ]]; then
    echo "FAIL $file (M22 dual-runtime parity requires distinct own and official runtimes)"
    return 1
  fi
  cp "$file" "$dir/main.kt" || return 1
  jvm_compile_leg "$file" "M22 dual-runtime candidate compilation" "$dir/candidate-compile" \
      "$KSWIFTC" --emit class -m M22 -jvm-target 1.8 \
      "$dir/main.kt" -o "$dir/classes" || return 1
  jvm_compile_leg "$file" "M22 dual-runtime reference compilation" "$dir/reference-compile" \
      "$KOTLINC" "$dir/main.kt" -d "$dir/reference.jar" || return 1
  for tag in reference candidate-own candidate-official; do
    case "$tag" in
      reference) classpath="$dir/reference.jar:$official" ;;
      candidate-own) classpath="$dir/classes:$JVM_STDLIB" ;;
      candidate-official) classpath="$dir/classes:$official" ;;
    esac
    jvm_run_leg "$file" "$tag" "$dir/$tag" only_jvm_launcher_notes \
        "$JAVA_BIN" -Xverify:all -Dfile.encoding=UTF-8 -cp "$classpath" MainKt || return 1
    if [[ "$tag" != reference ]]; then
      jvm_same_stdout "$file" "$tag stdout differs" "$dir/reference.stdout" "$dir/$tag.stdout" || return 1
    fi
  done
  echo "PASS $file (JVM runtime parity, m22-blank-class-dual-runtime)"
}

# Preserve the two producers in the parameterized M22 repository-stdlib tests.
# This lane consumes existing adjacent .out fixtures; never manufactures one or
# silently promotes either compiler's output into the fixed oracle.
run_jvm_m22_own_runtime() {
  local file="$1" dir="$2" expected official package facade artifact tag
  expected="${file%.kt}.out"
  if [[ -n "$DIFF_KSWIFTC_FLAGS" || -n "$KOTLINC_CLASSPATH" ]]; then
    echo "FAIL $file (M22 parity uses the original fixed compiler options and classpaths)"
    return 1
  fi
  if [[ ! -f "$expected" ]]; then
    echo "FAIL $file (missing fixed M22 oracle: $expected)"
    return 1
  fi
  if [[ -z "$JVM_STDLIB" || ! -f "$JVM_STDLIB" ]]; then
    echo "FAIL $file (missing M22 self-hosted runtime)"
    return 1
  fi
  official="$(official_jvm_runtime "$file")" || return 1
  if [[ "$JVM_STDLIB" -ef "${official%%:*}" || "$JVM_STDLIB" -ef "${official#*:}" ]]; then
    echo "FAIL $file (M22 parity requires distinct own and official runtimes)"
    return 1
  fi
  # Original fixture loader writes the logical source as hello.kt, even when
  # the fixture path has a descriptive name. Match the original package rule.
  package="$(sed -n 's/^package //p' "$file" | head -n 1 | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  if [[ -n "$package" && ! "$package" =~ ^[A-Za-z_][A-Za-z0-9_]*(\.[A-Za-z_][A-Za-z0-9_]*)*$ ]]; then
    echo "FAIL $file (unsupported M22 package declaration: $package)"
    return 1
  fi
  facade="${package:+$package.}HelloKt"
  # This argument must identify exactly one runtime JAR, not be split
  # into unrelated Java classpath entries.
  if [[ "$JVM_STDLIB" == *:* ]]; then
    echo "FAIL $file (ambiguous M22 self-hosted runtime classpath)"
    return 1
  fi
  cp "$file" "$dir/hello.kt" || return 1
  jvm_compile_leg "$file" "M22 official producer compilation" "$dir/reference-compile" \
      "$KOTLINC" "$dir/hello.kt" -cp "$official" -d "$dir/consumer.jar" || return 1
  jvm_compile_leg "$file" "M22 candidate class compilation" "$dir/candidate-compile" \
      "$KSWIFTC" --emit class -m M22 -jvm-target 1.8 \
      --classpath "$JVM_STDLIB" "$dir/hello.kt" -o "$dir/classes" || return 1
  for artifact in "$dir/consumer.jar" "$dir/classes"; do
    tag="$(basename "$artifact")"
    jvm_run_leg "$file" "M22 $tag" "$dir/$tag" only_jvm_launcher_notes \
        "$JAVA_BIN" -Xverify:all -Dfile.encoding=UTF-8 \
        -cp "$artifact:$JVM_STDLIB" "$facade" || return 1
    jvm_same_stdout "$file" "M22 $tag differs from fixed stdout" "$expected" "$dir/$tag.stdout" || return 1
  done
  echo "PASS $file (JVM M22 self-hosted runtime parity, m22-own-class)"
}

# Preserve a self-hosted runtime test without claiming that either artifact
# can run against the other compiler's stdlib.
run_jvm_own_class_with_official_reference() {
  local file="$1" dir="$2" profile=own-class-with-official-reference
  local official own candidate="$dir/candidate" reference="$dir/reference.jar"
  if [[ -n "$DIFF_KSWIFTC_FLAGS" || -n "$REQUESTED_KOTLINC_CLASSPATH" ||
        -n "$JAVA_OPTS" || -n "$JDK_JAVA_OPTIONS" || -n "$JAVA_TOOL_OPTIONS" ||
        -n "$_JAVA_OPTIONS" || -n "$JDK_AOT_VM_OPTIONS" ]]; then
    echo "FAIL $file ($profile uses fixed compiler and JVM options and classpaths)"
    return 1
  fi
  own="$JVM_STDLIB"
  official="$(official_jvm_runtime "$file" libexec)" || return 1
  if [[ "$own" == *:* || "$dir" == *:* ||
        "${official#*:}" == *:* ||
        "$own" -ef "${official%%:*}" || "$own" -ef "${official#*:}" ]]; then
    echo "FAIL $file ($profile requires distinct, unambiguous runtime classpaths)"
    return 1
  fi
  cp "$file" "$dir/hello.kt" || return 1
  jvm_compile_leg "$file" "official reference compilation" "$dir/reference-compile" \
      "$KOTLINC" "$dir/hello.kt" -cp "$official" -d "$reference" || return 1
  jvm_compile_leg "$file" "kswiftc self-hosted-runtime compilation" "$dir/candidate-compile" \
      "$KSWIFTC" --emit class -m JVMTest -jvm-target 1.8 \
      --classpath "$own" "$dir/hello.kt" -o "$candidate" || return 1
  local pairing runtime artifact
  for pairing in reference candidate; do
    if [[ "$pairing" == reference ]]; then artifact="$reference"; runtime="$official"
    else artifact="$candidate"; runtime="$own"; fi
    jvm_run_leg "$file" "$pairing" "$dir/$pairing" jvm_no_stderr \
        "$JAVA_BIN" -Xverify:all -cp "$artifact:$runtime" HelloKt || return 1
  done
  jvm_same_stdout "$file" "$profile stdout differs" "$dir/reference.stdout" "$dir/candidate.stdout" || return 1
  echo "PASS $file (JVM runtime parity, $profile)"
}

# Opt-in replacement for the four JVM producer/runtime combinations exercised
# by runRuntimeParity. Do not link the official runtime into the reference
# artifact: that would mask failures when this artifact consumes our stdlib.
run_jvm_runtime_parity() {
  local file="$1" dir="$2" mode="$3"
  case "$mode" in
    own-class-with-official-reference)
      run_jvm_own_class_with_official_reference "$file" "$dir"
      return $?
      ;;
    m22-own-class)
      run_jvm_m22_own_runtime "$file" "$dir"
      return $?
      ;;
    m22-blank-class-dual-runtime)
      run_jvm_m22_blank_class_dual_runtime "$file" "$dir"
      return $?
      ;;
  esac
  local official candidate reference pairing artifact runtime tag
  case "$mode" in class|jar) ;; *) echo "FAIL $file (invalid JVM runtime parity emit mode: $mode)"; return 1 ;; esac
  if [[ -n "${DIFF_JVM_OPTIMIZATION:-}" && "$dir" == *:* ]]; then
    echo "FAIL $file (ambiguous JVM optimization output classpath)"
    return 1
  fi
  official="$(official_jvm_runtime "$file" libexec)" || return 1
  # Each official JAR path shares the same home; a second delimiter
  # therefore means a literal path would be split into other classpath entries.
  if [[ "$official" == *:*:* ]]; then
    echo "FAIL $file (ambiguous official JVM runtime classpath)"
    return 1
  fi
  reference="$dir/reference.jar"
  # The four-way contract requires an independent own runtime, not another
  # path name for either selected official runtime file.
  if [[ "$JVM_STDLIB" -ef "${official%%:*}" || "$JVM_STDLIB" -ef "${official#*:}" ]]; then
    echo "FAIL $file (JVM four-way parity requires distinct own and official runtimes)"
    return 1
  fi
  # The opt-in suites are single default-package sources with a single main,
  # exactly the source layout of the Swift parity harness.
  # Java would split a literal colon in the named own runtime into
  # unrelated classpath entries, regardless of the actual file contents.
  if [[ "$JVM_STDLIB" == *:* ]]; then
    echo "FAIL $file (ambiguous JVM four-way own runtime classpath)"
    return 1
  fi
  cp "$file" "$dir/hello.kt" || return 1
  run_with_timeout "$COMPILE_TIMEOUT" "$KOTLINC" "$dir/hello.kt" -cp "$official" -d "$reference" \
      >"$dir/reference-compile.out" 2>"$dir/reference-compile.err" || {
    report_jvm_compile_failure "$file" "official producer compilation" "$?" "$dir/reference-compile.err"
    return 1
  }
  for pairing in official own; do
    if [[ "$pairing" == official ]]; then runtime="$official"; else runtime="$JVM_STDLIB"; fi
    candidate="$dir/candidate-$pairing"
    if [[ "$mode" == jar ]]; then candidate="$candidate.jar"; fi
    run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --emit "$mode" --classpath "$runtime" \
        "${CANDIDATE_FLAGS[@]}" "${JVM_OPTIMIZATION_FLAGS[@]}" "$dir/hello.kt" -o "$candidate" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || {
      report_jvm_compile_failure "$file" "kswiftc producer, $pairing runtime compilation" "$?" "$dir/candidate-compile.err"
      return 1
    }
    for artifact in "$reference" "$candidate"; do
      tag="$(basename "$artifact")-$pairing"
      jvm_run_leg "$file" "$tag" "$dir/$tag" jvm_no_stderr \
          "$JAVA_BIN" -Xverify:all -cp "$artifact:$runtime" HelloKt || return 1
      jvm_same_stdout "$file" "$tag stdout differs" "$dir/reference.jar-official.stdout" "$dir/$tag.stdout" || return 1
    done
  done
  echo "PASS $file (JVM runtime parity, $mode${DIFF_JVM_OPTIMIZATION:+, $DIFF_JVM_OPTIMIZATION})"
}

# A runtime expectation is incompatible with compile-fail, XFAIL, or
# strict JVM parity. Preserve the first two short circuits and distinguish
# an actual no-match from a failed parity marker read.
validate_runtime_expectation_compatibility() {
  local file="$1" xfail_reason="$2" incompatibility="$3" status=0
  if [[ "$file" != */compile_fail/*.kt && -z "$xfail_reason" ]]; then
    grep -Eq '^[[:space:]]*//[[:space:]]*DIFF_JVM_RUNTIME_PARITY:' "$file" || status=$?
  fi
  case "$status" in
    0) echo "FAIL $file ($incompatibility)"; return 1 ;;
    1) return 0 ;;
    *) echo "FAIL $file (could not read JVM runtime parity marker)"; return 1 ;;
  esac
}

# Return the reason, or a case diagnostic with nonzero status.
read_xfail_reason() {
  local file="$1" xfail_header xfail_status=0
  xfail_header="$(grep -nE '^[[:space:]]*//[[:space:]]*XFAIL:' "$file")" || xfail_status=$?
  if (( xfail_status > 1 )); then
    echo "FAIL $file (could not read XFAIL marker)"
    return 1
  fi
  [[ -n "$xfail_header" ]] || return 0
  local xfail_pattern='^[1-8]:[[:space:]]*//[[:space:]]*XFAIL:[[:space:]]*(.*)$'
  if [[ "$xfail_header" != *$'\n'* && "$xfail_header" =~ $xfail_pattern ]] && [[ -n "${BASH_REMATCH[1]}" ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
  else
    echo "FAIL $file (expected one XFAIL header with a nonempty reason in the first eight lines)"
    return 1
  fi
}

run_case() {
  local file="$1" index="$2"
  local dir="$TEMP_DIR/$index"
  if ! mkdir -p "$dir"; then
    echo "FAIL $file (could not create case work directory)"
    return 1
  fi
  local ref_compile=0 candidate_compile=0 ref_run=0 candidate_run=0
  local ref_jar="$dir/reference.jar" candidate_out="$dir/candidate"
  local classpath_args=()
  local xfail_reason
  if ! xfail_reason="$(read_xfail_reason "$file")"; then
    printf '%s\n' "$xfail_reason"
    return 1
  fi
  local expected_exit=0 exit_header exit_status=0
  local exit_header_pattern='^[1-8]:[[:space:]]*//[[:space:]]*DIFF_EXPECT_EXIT:[[:space:]]*([1-9][0-9]{0,2})[[:space:]]*$'
  # Find all marker claims, then validate their location and cardinality.
  # Scanning only the header could silently ignore a late expectation.
  exit_header="$(grep -nE '^[[:space:]]*//[[:space:]]*DIFF_EXPECT_EXIT([[:space:]:]|$)' "$file")" || exit_status=$?
  if (( exit_status > 1 )); then
    echo "FAIL $file (could not read DIFF_EXPECT_EXIT marker)"
    return 1
  fi
  if [[ -n "$exit_header" ]]; then
    if [[ "$exit_header" =~ $exit_header_pattern ]] && [[ ${BASH_REMATCH[1]} -le 123 ]]; then
      expected_exit="${BASH_REMATCH[1]}"
    else
      echo "FAIL $file (expected one DIFF_EXPECT_EXIT header with status 1–123 in the first eight lines)"
      return 1
    fi
    validate_runtime_expectation_compatibility "$file" "$xfail_reason" \
      "DIFF_EXPECT_EXIT cannot be used with compile_fail, XFAIL, or JVM runtime parity" || return 1
  fi
  local source_oracle="" output
  if [[ "$DIFF_NATIVE_STDLIB_MODE" == source ]] && is_source_domain "$file"; then
    if [[ -n "$xfail_reason" || $expected_exit -ne 0 ]]; then
      echo "FAIL $file (Native source domains require zero exit and cannot use XFAIL)"
      return 1
    fi
    source_oracle="${file%.kt}.out"
  fi
  local expect_stderr_empty=0 stderr_header stderr_status=0
  stderr_header="$(grep -nE '^[[:space:]]*//[[:space:]]*DIFF_EXPECT_STDERR_EMPTY([[:space:]:]|$)' "$file")" || stderr_status=$?
  if (( stderr_status > 1 )); then
    echo "FAIL $file (could not read DIFF_EXPECT_STDERR_EMPTY marker)"
    return 1
  fi
  if [[ -n "$stderr_header" ]]; then
    if [[ ! "$stderr_header" =~ ^[1-8]:[[:space:]]*//[[:space:]]*DIFF_EXPECT_STDERR_EMPTY[[:space:]]*$ ]]; then
      echo "FAIL $file (expected one DIFF_EXPECT_STDERR_EMPTY header in the first eight lines)"
      return 1
    fi
    validate_runtime_expectation_compatibility "$file" "$xfail_reason" \
      "DIFF_EXPECT_STDERR_EMPTY cannot be used with compile_fail, XFAIL, or strict JVM runtime parity" || return 1
    expect_stderr_empty=1
  fi
  if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" ]]; then
    if [[ $expected_exit -ne 0 ]]; then
      echo "FAIL $file (DIFF_NATIVE_EXPECT_STDOUT requires exit 0)"
      return 1
    fi
    validate_runtime_expectation_compatibility "$file" "$xfail_reason" \
      "DIFF_NATIVE_EXPECT_STDOUT requires a passing Native runtime case" || return 1
    expect_stderr_empty=1
  fi
  local parity_mode=""
  if [[ "$DIFF_BACKEND" == jvm ]] && ! parity_mode="$(jvm_runtime_parity_mode "$file")"; then
    echo "FAIL $file (could not read JVM runtime parity marker)"
    return 1
  fi
  if [[ -n "${DIFF_JVM_OPTIMIZATION:-}" ]] && ! jvm_optimization_profile "$parity_mode"; then
    echo "FAIL $file (DIFF_JVM_OPTIMIZATION requires four-way class or jar parity)"
    return 1
  fi
  if [[ -n "$parity_mode" ]]; then
    if [[ "$parity_mode" == official-class-with-embedded-reference ]]; then
      run_jvm_embedded_reference_parity "$file" "$dir"
    elif jvm_uses_only_official_runtime "$parity_mode"; then
      run_jvm_official_runtime_parity "$file" "$dir" "$parity_mode"
    else
      run_jvm_runtime_parity "$file" "$dir" "$parity_mode"
    fi
    return $?
  fi
  # Ordinary cases always execute the Java reference JAR via -cp, even
  # when the candidate is Native or Wasm. A literal colon splits that
  # generated path into unrelated classpath entries. Compile-fail cases
  # never launch either program.
  if [[ "$file" != */compile_fail/*.kt && "$dir" == *:* ]]; then
    echo "FAIL $file (ordinary JVM classpath output path contains a colon)"
    return 1
  fi
  [[ -z "$KOTLINC_CLASSPATH" ]] || classpath_args=(-classpath "$KOTLINC_CLASSPATH")

  local reference_cached=0 oracle_key=""
  local oracle_helper="$SCRIPT_DIR/diff_oracle_cache.py"
  local oracle_key_args=("$ROOT_DIR" "$file" "$KOTLINC" "$JAVA_BIN" "$TIMEOUT_BIN" "$COMPILE_TIMEOUT" "$RUN_TIMEOUT")
  if [[ -n "$DIFF_ORACLE_CACHE_DIR" && -z "$KOTLINC_CLASSPATH" && -z "$xfail_reason" &&
        $expected_exit -eq 0 && "$file" != */compile_fail/*.kt ]] && command -v python3 >/dev/null; then
    oracle_key="$(python3 "$oracle_helper" key "${oracle_key_args[@]}")" || oracle_key=""
    if [[ -n "$oracle_key" ]] && python3 "$oracle_helper" get "$DIFF_ORACLE_CACHE_DIR" "$oracle_key" "$dir"; then
      reference_cached=1
    fi
  fi

  local native_precompiled=0
  if [[ $reference_cached -eq 1 ]]; then
    # The reference status is known successful; only its four validated logs
    # are restored. Always compile and execute the actual candidate below.
    :
  elif [[ "$DIFF_PARALLEL_NATIVE_COMPILE" == 1 && "$DIFF_BACKEND" == native && "$file" != */compile_fail/*.kt ]]; then
    # These independent compiles write separate outputs. Wait for both before
    # running either program, preserving each compiler's timeout/status.
    run_with_timeout "$COMPILE_TIMEOUT" "$KOTLINC" -Xcontext-parameters "${classpath_args[@]}" "$file" -include-runtime -d "$ref_jar" \
      >"$dir/reference-compile.out" 2>"$dir/reference-compile.err" &
    local ref_pid=$!
    run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" "${NATIVE_STDLIB_ARGS[@]}" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
      >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
    wait "$ref_pid" || ref_compile=$?
    native_precompiled=1
  else
    # Capture the compiler status inside the redirected group, not the
    # status of opening its logs. A redirection error is not a rejection.
    if {
      run_with_timeout "$COMPILE_TIMEOUT" "$KOTLINC" -Xcontext-parameters "${classpath_args[@]}" "$file" -include-runtime -d "$ref_jar" || ref_compile=$?
    } >"$dir/reference-compile.out" 2>"$dir/reference-compile.err"; then
      :
    else
      echo "FAIL $file (could not open reference compile logs)"
      return 1
    fi
  fi

  if [[ "$file" == */compile_fail/*.kt ]]; then
    if {
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" "${NATIVE_STDLIB_ARGS[@]}" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" || candidate_compile=$?
    } >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err"; then
      :
    else
      echo "FAIL $file (could not open candidate compile logs)"
      return 1
    fi
    # kotlinc COMPILATION_ERROR and kswiftc's diagnostic failure both use 1.
    # A timeout, missing executable, internal-error exit or signal termination
    # is not evidence that an invalid source was rejected by either compiler.
    if [[ $ref_compile -eq 1 && $candidate_compile -eq 1 ]]; then echo "PASS $file"; return 0; fi
    echo "FAIL $file (compile acceptance: kotlinc=$ref_compile kswiftc=$candidate_compile)"
    sed -n '1,80p' "$dir/reference-compile.err" "$dir/candidate-compile.err"
    return 1
  fi

  if [[ $reference_cached -eq 0 && $ref_compile -eq 0 ]]; then
    local ref_main
    if ! manifest_member_unique "$ref_jar" || ! ref_main="$(main_class "$ref_jar")"; then
      echo "FAIL $file (could not read kotlinc jar manifest)"
      return 1
    fi
    if main_class_selects_source_file "$ref_main"; then
      echo "FAIL $file (kotlinc jar Main-Class selects an existing Java source-file path)"
      return 1
    fi
    if [[ -z "$ref_main" ]]; then echo "FAIL $file (kotlinc jar has no Main-Class)"; return 1; fi
    # A Java launcher option or @argument-file is not a class invocation.
    if [[ "$ref_main" == -* || "$ref_main" == @* ]]; then
      echo "FAIL $file (kotlinc jar Main-Class is a Java launcher option or argument file)"
      return 1
    fi
    if ! jar_main_entry "$ref_jar" "$ref_main"; then
      echo "FAIL $file (kotlinc jar lacks one readable Main-Class entry)"
      return 1
    fi
    if {
      run_with_timeout "$RUN_TIMEOUT" "$JAVA_BIN" -cp "$ref_jar${KOTLINC_CLASSPATH:+:$KOTLINC_CLASSPATH}" "$ref_main" || ref_run=$?
    } >"$dir/reference.stdout" 2>"$dir/reference.err"; then
      :
    else
      echo "FAIL $file (could not open reference runtime logs)"
      return 1
    fi
    if [[ -n "$oracle_key" && $ref_run -eq 0 ]] &&
       { [[ $expect_stderr_empty -eq 0 ]] || [[ ! -s "$dir/reference.err" ]]; }; then
      # Recheck exact source/toolchain identity after a cold run. Do not
      # publish a reference if an input changed or a cache operation failed.
      local verified_key=""
      verified_key="$(python3 "$oracle_helper" key "${oracle_key_args[@]}")" || verified_key=""
      if [[ "$verified_key" == "$oracle_key" ]]; then
        python3 "$oracle_helper" put "$DIFF_ORACLE_CACHE_DIR" "$oracle_key" "$dir" || true
      fi
    fi
  fi

  case "$DIFF_BACKEND" in
    native)
      if [[ $native_precompiled -eq 0 ]]; then
        run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" "${NATIVE_STDLIB_ARGS[@]}" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
          >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      fi
      if [[ $candidate_compile -eq 0 ]]; then
        if { run_with_timeout "$RUN_TIMEOUT" "$candidate_out" || candidate_run=$?; } \
          >"$dir/candidate.stdout" 2>"$dir/candidate.err"; then
          :
        else
          echo "FAIL $file (could not open candidate runtime logs)"
          return 1
        fi
      fi
      ;;
    jvm)
      candidate_out="$dir/candidate.jar"
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --emit jar --classpath "$JVM_STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      if [[ $candidate_compile -eq 0 ]]; then
        local candidate_main
        if ! manifest_member_unique "$candidate_out" || ! candidate_main="$(main_class "$candidate_out")"; then
          echo "FAIL $file (could not read candidate JVM jar manifest)"
          return 1
        fi
        if [[ "$candidate_main" == -* || "$candidate_main" == @* ]]; then
          echo "FAIL $file (candidate JVM jar Main-Class is a Java launcher option or argument file)"
          return 1
        fi
        if [[ -z "$candidate_main" ]]; then candidate_compile=1; echo "Candidate JVM jar has no Main-Class" >"$dir/candidate.err"
        elif ! jar_main_entry "$candidate_out" "$candidate_main"; then
          echo "FAIL $file (candidate JVM jar lacks one readable Main-Class entry)"
          return 1
        else
          if main_class_selects_source_file "$candidate_main"; then
            echo "FAIL $file (candidate JVM jar Main-Class selects an existing Java source-file path)"
            return 1
          fi
          if { run_with_timeout "$RUN_TIMEOUT" "$JAVA_BIN" -Xverify:all -cp "$candidate_out:$JVM_STDLIB" "$candidate_main" || candidate_run=$?; } \
            >"$dir/candidate.stdout" 2>"$dir/candidate.err"; then
            :
          else
            echo "FAIL $file (could not open candidate runtime logs)"
            return 1
          fi
        fi
      fi
      ;;
    wasm)
      candidate_out="$dir/candidate.wasm"
      run_with_timeout "$COMPILE_TIMEOUT" "$KSWIFTC" --target wasm32-wasi --no-stdlib --stdlib-library "$WASM_STDLIB" "${CANDIDATE_FLAGS[@]}" "$file" -o "$candidate_out" \
        >"$dir/candidate-compile.out" 2>"$dir/candidate-compile.err" || candidate_compile=$?
      if [[ $candidate_compile -eq 0 ]]; then
        if {
          if [[ "$DIFF_ENGINE" == node ]]; then
            run_with_timeout "$RUN_TIMEOUT" "${NODE_BIN:-node}" "$SCRIPT_DIR/wasi_node_runner.mjs" "$candidate_out" || candidate_run=$?
          else
            run_with_timeout "$RUN_TIMEOUT" "${WASMTIME_BIN:-wasmtime}" run "$candidate_out" || candidate_run=$?
          fi
        } >"$dir/candidate.stdout" 2>"$dir/candidate.err"; then
          :
        else
          echo "FAIL $file (could not open candidate runtime logs)"
          return 1
        fi
        if LC_ALL=C grep -F 'Unimplemented wasm runtime callee:' "$dir/candidate.err"; then
          echo "FAIL $file (WASM trapped in an unimplemented runtime callee)"
          return 1
        fi
      fi
      ;;
  esac

  if [[ $expect_stderr_empty -eq 1 && $ref_compile -eq 0 && $candidate_compile -eq 0 ]] &&
     [[ -s "$dir/reference.err" || -s "$dir/candidate.err" ]]; then
    echo "FAIL $file (expected empty runtime stderr from both implementations)"
    sed -n '1,80p' "$dir/reference.err" "$dir/candidate.err"
    return 1
  fi

  local stdout_diff=1
  if [[ $ref_compile -eq 0 && $candidate_compile -eq 0 ]]; then
    if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" && $ref_run -eq 0 && $candidate_run -eq 0 ]]; then
      local actual
      for actual in reference candidate; do
        if ! cmp -s "$DIFF_NATIVE_EXPECT_STDOUT" "$dir/$actual.stdout"; then
          echo "FAIL $file ($actual raw stdout differs from $DIFF_NATIVE_EXPECT_STDOUT)"
          diff -u "$DIFF_NATIVE_EXPECT_STDOUT" "$dir/$actual.stdout" || true
          return 1
        fi
      done
    fi
    # run_case is used in a conditional, so errexit cannot protect these
    # transformations. A failed normalization is not an output comparison.
    if ! tr -d '\r' <"$dir/reference.stdout" >"$dir/reference.normalized" ||
       ! tr -d '\r' <"$dir/candidate.stdout" >"$dir/candidate.normalized"; then
      echo "FAIL $file (could not normalize runtime stdout)"
      return 1
    fi
    stdout_diff=0
    if {
      diff -u "$dir/reference.normalized" "$dir/candidate.normalized" || stdout_diff=$?
    } >"$dir/stdout.diff"; then
      :
    else
      echo "FAIL $file (could not open runtime stdout diff log)"
      return 1
    fi
  fi
  if [[ $stdout_diff -eq 0 && $ref_run -eq $expected_exit && $candidate_run -eq $expected_exit ]]; then
    if [[ -n "$xfail_reason" ]]; then echo "XPASS $file ($xfail_reason)"; return 1; fi
    if [[ -n "$source_oracle" ]]; then
      for output in "$dir/reference.stdout" "$dir/candidate.stdout"; do
        if ! diff -u -- "$source_oracle" "$output"; then
          echo "FAIL $file (differs from fixed Native source stdout)"
          return 1
        fi
      done
    fi
    echo "PASS $file"; return 0
  fi

  if [[ -n "$xfail_reason" && $ref_compile -eq 0 && $candidate_compile -eq 0 \
    && $ref_run -eq 0 && $candidate_run -eq 0 && $stdout_diff -eq 1 ]]; then
    echo "XFAIL $file ($xfail_reason)"
    cat "$dir/stdout.diff"
    xfailed=$((xfailed + 1))
    return 0
  fi

  echo "FAIL $file (compile kotlinc=$ref_compile kswiftc=$candidate_compile; run kotlinc=$ref_run kswiftc=$candidate_run expected=$expected_exit)"
  if [[ $ref_compile -ne 0 ]]; then sed -n '1,80p' "$dir/reference-compile.err"; fi
  if [[ $candidate_compile -ne 0 ]]; then sed -n '1,80p' "$dir/candidate-compile.err"; fi
  if [[ $ref_compile -eq 0 && $candidate_compile -eq 0 ]]; then
    cat "$dir/stdout.diff" 2>/dev/null || true
    if [[ $ref_run -ne 0 ]]; then sed -n '1,80p' "$dir/reference.err"; fi
    if [[ $candidate_run -ne 0 ]]; then sed -n '1,80p' "$dir/candidate.err"; fi
  fi
  return 1
}

total=0 failed=0 skipped=0 xfailed=0
for file in "${CASES[@]}"; do
  if backend_case "$file"; then :; else
    [[ $? -eq 1 ]] || exit 1
    echo "SKIP $file (DIFF_BACKEND=$DIFF_BACKEND)"
    skipped=$((skipped + 1))
    continue
  fi
  total=$((total + 1))
  run_case "$file" "$total" || failed=$((failed + 1))
done

echo "Summary: total=$total failed=$failed passed=$((total - failed - xfailed)) xfailed=$xfailed skipped=$skipped"
if [[ $total -eq 0 ]]; then echo "No cases selected for DIFF_BACKEND=$DIFF_BACKEND" >&2; exit 1; fi
[[ $failed -eq 0 ]]
