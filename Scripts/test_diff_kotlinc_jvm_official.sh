#!/usr/bin/env bash
# Check official-only JVM parity routing without rebuilding a compiler or runtime.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"

trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/lib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
touch "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -eu
printf 'candidate %s\n' "$*" >> "$DIFF_TEST_ARGS"
for arg in "$@"; do
  if [[ "$arg" == --stdlib-only ]]; then exit 91; fi
  if [[ -n "${DIFF_TEST_OWN_EXIT:-}" && "$arg" == "$DIFF_JVM_STDLIB_JAR" ]]; then
    exit "$DIFF_TEST_OWN_EXIT"
  fi
done
if [[ "${DIFF_TEST_COMPILER_SLEEP:-0}" != 0 ]]; then sleep "$DIFF_TEST_COMPILER_SLEEP"; fi
exit "${DIFF_TEST_COMPILER_EXIT:-0}"
TOOL
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
printf 'reference %s\n' "$*" >> "$DIFF_TEST_ARGS"
exit "${DIFF_TEST_REFERENCE_EXIT:-0}"
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf 'java %s\n' "$*" >> "$DIFF_TEST_ARGS"
printf 'ok\n'
if [[ ${JAVA_TOOL_OPTIONS+x} ]]; then
  printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2
fi
if [[ "${DIFF_TEST_STDERR:-}" == duplicate ]]; then
  printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2
elif [[ "${DIFF_TEST_STDERR:-}" == program ]]; then
  printf 'actual program stderr\n' >&2
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR="" DIFF_KSWIFTC_FLAGS="" KOTLINC_CLASSPATH=""
export DIFF_TEST_ARGS="$repo/args" JAVA_TOOL_OPTIONS="-Ddiff.test=on"
runtime="$repo/lib/kotlin-stdlib.jar:$repo/lib/kotlin-reflect.jar"
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
write_case() {
  printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: %s\nfun main() {}\n' "$1" > "$repo/probe.kt"
  : > "$DIFF_TEST_ARGS"
}
for mode in class jar; do
  for profile in "official-$mode" "official-$mode-with-classpath"; do
    write_case "$profile"
    run
    grep -Fq -- "candidate --emit $mode -m JVMTest -jvm-target 1.8" "$DIFF_TEST_ARGS"
    case "$profile" in
      *-with-classpath) grep -Fq -- "--classpath $runtime" "$DIFF_TEST_ARGS" ;;
      *) if grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- '--classpath'; then exit 1; fi ;;
    esac
    grep '^reference -Xcontext-parameters ' "$DIFF_TEST_ARGS" | grep -Fq -- "-cp $runtime"
    test "$(grep '^java -Xverify:all -Dfile.encoding=UTF-8 ' "$DIFF_TEST_ARGS" | grep -Fc -- ":$runtime HelloKt")" -eq 2
    test "$(wc -l < "$DIFF_TEST_ARGS" | tr -d ' ')" -eq 4
  done
done
for stderr in duplicate program; do
  write_case official-class
  if output="$(DIFF_TEST_STDERR="$stderr" run 2>&1)"; then
    echo "expected rejection of $stderr stderr" >&2
    exit 1
  fi
  grep -Fq 'unexpected stderr' <<< "$output"
done
write_case official-class
{ printf '// XFAIL: disallowed\n'; cat "$repo/probe.kt"; } > "$repo/xfail.kt"
mv "$repo/xfail.kt" "$repo/probe.kt"
if output="$(run 2>&1)"; then echo "expected XFAIL rejection" >&2; exit 1; fi
grep -Fq 'strict JVM runtime parity cannot use XFAIL' <<< "$output"
echo 'PASS: official-only JVM differential parity'
# A strict four-way run must preserve all producer/runtime lanes and report the
# exact failed compile status, not the status of the inverted shell condition.
touch "$repo/own.jar"
unset JAVA_TOOL_OPTIONS
export DIFF_JVM_STDLIB_JAR="$repo/own.jar"
for mode in class jar; do
  write_case "$mode"
  run
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
  test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 4
  grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $runtime"
  grep '^candidate ' "$DIFF_TEST_ARGS" | grep -Fq -- "--classpath $repo/own.jar"
  for status in 1 42 137; do
    write_case "$mode"
    if output="$(DIFF_TEST_COMPILER_EXIT="$status" run 2>&1)"; then
      echo "expected candidate compile failure status $status" >&2
      exit 1
    fi
    grep -Fq "kswiftc producer, official runtime compilation; exit=$status" <<< "$output"
    if [[ "$status" -eq 137 ]]; then grep -Fq 'possible SIGKILL (137 status)' <<< "$output"; fi
    if grep -Fq 'timeout status' <<< "$output"; then exit 1; fi
    test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 1
  done
  write_case "$mode"
  if output="$(DIFF_TEST_OWN_EXIT=43 run 2>&1)"; then exit 1; fi
  grep -Fq 'kswiftc producer, own runtime compilation; exit=43' <<< "$output"
  test "$(grep -c '^candidate ' "$DIFF_TEST_ARGS")" -eq 2
  test "$(grep -c '^java ' "$DIFF_TEST_ARGS")" -eq 2
  write_case "$mode"
  if output="$(DIFF_TEST_REFERENCE_EXIT=19 run 2>&1)"; then exit 1; fi
  grep -Fq 'official producer compilation; exit=19' <<< "$output"
  if grep -q '^candidate ' "$DIFF_TEST_ARGS"; then exit 1; fi
done
if command -v timeout >/dev/null 2>&1 || command -v gtimeout >/dev/null 2>&1; then
  write_case class
  if output="$(DIFF_COMPILE_TIMEOUT=1 DIFF_TEST_COMPILER_SLEEP=2 run 2>&1)"; then exit 1; fi
  grep -Fq 'kswiftc producer, official runtime compilation; exit=124; timeout status (limit=1s)' <<< "$output"
fi
write_case official-class
if output="$(DIFF_TEST_COMPILER_EXIT=33 run 2>&1)"; then exit 1; fi
grep -Fq 'kswiftc official-runtime parity compilation; exit=33' <<< "$output"
write_case official-class
if output="$(DIFF_TEST_REFERENCE_EXIT=21 run 2>&1)"; then exit 1; fi
grep -Fq 'official producer compilation; exit=21' <<< "$output"
echo 'PASS: strict JVM compile failure diagnostics'
