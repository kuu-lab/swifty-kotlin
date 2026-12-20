#!/usr/bin/env bash
# Exercise the actual diff entry point without installing a Kotlin/Swift toolchain.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/cases/compile_fail" "$tmp/native" "$tmp/wasm" "$tmp/bin" "$tmp/lib"
touch "$tmp/native/manifest.json" "$tmp/jvm.jar" "$tmp/lib/kotlin-stdlib.jar" "$tmp/lib/kotlin-reflect.jar"
export CALLS="$tmp/calls" JVM_RUNS="$tmp/jvm-runs"
touch "$CALLS" "$JVM_RUNS"

cat >"$tmp/cases/shared.kt" <<'KT'
// DIFF_JVM
// DIFF_WASM
fun main() = println("shared")
KT
cat >"$tmp/cases/error.kt" <<'KT'
// DIFF_JVM
// DIFF_WASM
fun main() = error("intentional test outcome")
KT
printf '%s\n' 'not valid Kotlin' >"$tmp/cases/compile_fail/reject.kt"
cat >"$tmp/cases/jvm.kt" <<'KT'
// DIFF_JVM
// DIFF_SKIP_NATIVE
fun main() = println("jvm")
KT
for mode in class jar; do
  cat >"$tmp/cases/parity-$mode.kt" <<KT
// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: $mode
fun main() = println("parity")
KT
done

cat >"$tmp/bin/kotlinc" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
  case "$1" in
    *.kt) name="$(basename "$1" .kt)" ;;
    -d) shift; out="$1" ;;
  esac
  shift
done
echo "$name" >>"$CALLS"
if [[ "$name" == reject ]]; then echo 'expected compiler diagnostic' >&2; exit 1; fi
dir="${out}.work"
mkdir -p "$dir/META-INF"
printf 'Manifest-Version: 1.0\nMain-Class: X\n' >"$dir/META-INF/MANIFEST.MF"
printf '%s\n' "$name" >"$dir/test-case"
(cd "$dir" && zip -q -r "$out" .)
SH

cat >"$tmp/bin/java" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
while (($#)); do
  if [[ "$1" == -cp ]]; then
    artifact="${2%%:*}"
    if [[ -d "$artifact" ]]; then case_name="$(cat "$artifact/test-case")"
    else case_name="$(unzip -p "$artifact" test-case)"
    fi
    break
  fi
  shift
done
echo "$case_name"
if [[ "$case_name" == hello ]]; then echo "$case_name" >>"$JVM_RUNS"; fi
if [[ "$case_name" == error ]]; then
  echo 'expected program stderr' >&2
  exit 127
fi
SH

cat >"$tmp/bin/kswiftc" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
emit=""
while (($#)); do
  case "$1" in
    *.kt) name="$(basename "$1" .kt)" ;;
    -o) shift; out="$1" ;;
    --emit) shift; emit="$1" ;;
  esac
  shift
done
if [[ "$name" == reject ]]; then echo 'candidate diagnostic' >&2; exit 1; fi
if [[ -n "${BAD_STDOUT:-}" && "$name" == shared ]]; then name=not-shared; fi
if [[ "$emit" == class ]]; then
  mkdir -p "$out"
  printf '%s\n' "$name" >"$out/test-case"
  exit 0
fi
case "$out" in
  *.jar)
    dir="${out}.work"
    mkdir -p "$dir/META-INF"
    printf 'Manifest-Version: 1.0\nMain-Class: X\n' >"$dir/META-INF/MANIFEST.MF"
    printf '%s\n' "$name" >"$dir/test-case"
    (cd "$dir" && zip -q -r "$out" .)
    ;;
  *.wasm) printf '%s\n' "$name" >"$out" ;;
  *)
    printf '#!/usr/bin/env bash\necho %q\n' "$name" >"$out"
    if [[ "$name" == error ]]; then
      printf 'echo "candidate stderr" >&2\nexit 127\n' >>"$out"
    fi
    chmod +x "$out"
    ;;
esac
SH

cat >"$tmp/bin/wasm-engine" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
case_name="$(cat "$2")"
echo "$case_name"
if [[ "$case_name" == error ]]; then exit 127; fi
SH
chmod +x "$tmp/bin/"*
export KOTLINC="$tmp/bin/kotlinc" JAVA_BIN="$tmp/bin/java" KSWIFTC="$tmp/bin/kswiftc"
export NODE_BIN="$tmp/bin/wasm-engine" WASMTIME_BIN="$tmp/bin/wasm-engine"
export DIFF_STDLIB_LIBRARY="$tmp/native" DIFF_JVM_STDLIB_JAR="$tmp/jvm.jar" DIFF_WASM_STDLIB="$tmp/wasm"
unset DIFF_WRITE_ORACLE_DIR DIFF_READ_ORACLE_DIR KOTLINC_CLASSPATH
run() { bash "$script_dir/diff_kotlinc.sh" "$tmp/cases"; }
verdicts() { grep -E '^(PASS|FAIL|SKIP|XFAIL|XPASS|Summary:)' "$1"; }

KSWIFTC="$tmp/no-compiler" DIFF_WRITE_ORACLE_DIR="$tmp/oracle" run >"$tmp/write.log"
printf '%s\n' error jvm reject shared >"$tmp/expected"
sort "$CALLS" >"$tmp/actual"
diff -u "$tmp/expected" "$tmp/actual"
grep -q '^Shared kotlinc references recorded: 4$' "$tmp/write.log"

for lane in native:node jvm:node wasm:node wasm:wasmtime; do
  export DIFF_BACKEND="${lane%:*}" DIFF_ENGINE="${lane#*:}"
  run >"$tmp/ordinary.log"
  before="$(wc -l <"$CALLS")"
  if [[ "$DIFF_BACKEND" == jvm ]]; then
    before_runs="$(wc -l <"$JVM_RUNS")"
    DIFF_READ_ORACLE_DIR="$tmp/oracle" run >"$tmp/shared.log"
    [[ "$(wc -l <"$CALLS")" -eq "$((before + 2))" ]]
    [[ "$(wc -l <"$JVM_RUNS")" -eq "$((before_runs + 8))" ]]
  else
    KOTLINC="$tmp/no-kotlinc" DIFF_READ_ORACLE_DIR="$tmp/oracle" run >"$tmp/shared.log"
    [[ "$(wc -l <"$CALLS")" == "$before" ]]
  fi
  diff -u <(verdicts "$tmp/ordinary.log") <(verdicts "$tmp/shared.log")
  grep -q '^Summary: .* failed=0' "$tmp/shared.log"
done

export DIFF_BACKEND=native
if BAD_STDOUT=1 run >"$tmp/ordinary-mismatch.log"; then exit 1; fi
if BAD_STDOUT=1 KOTLINC="$tmp/no-kotlinc" DIFF_READ_ORACLE_DIR="$tmp/oracle" run >"$tmp/shared-mismatch.log"; then exit 1; fi
diff -u <(verdicts "$tmp/ordinary-mismatch.log") <(verdicts "$tmp/shared-mismatch.log")

printf '\n// edit after oracle generation\n' >>"$tmp/cases/shared.kt"
if DIFF_READ_ORACLE_DIR="$tmp/oracle" run >"$tmp/stale.log" 2>&1; then exit 1; fi
grep -q 'reference result is stale or mismatched' "$tmp/stale.log"

cp -R "$tmp/oracle" "$tmp/damaged"
for record in "$tmp/damaged/"*.json; do
  printf '%s' '{"result":{},"checksum":"bad"}' >"$record"
done
if DIFF_READ_ORACLE_DIR="$tmp/damaged" run >"$tmp/damaged.log" 2>&1; then exit 1; fi
grep -q 'reference result checksum mismatch' "$tmp/damaged.log"

mkdir "$tmp/empty"
if DIFF_READ_ORACLE_DIR="$tmp/empty" run >"$tmp/missing.log" 2>&1; then exit 1; fi
grep -q 'shared oracle invalid' "$tmp/missing.log"

echo "Shared kotlinc oracle regression checks passed"
