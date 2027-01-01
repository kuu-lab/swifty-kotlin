#!/usr/bin/env bash
# Exercise actual runner control flow with fake tools; real Native parity is separate.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixture="$scripts/../Tests/SharedFixtures/Kotlin/bug_214_pair_double.kt"
test -f "$fixture"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-diff-source-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/repo/Scripts" "$tmp/bin" "$tmp/jar/META-INF" "$tmp/artifact" "$tmp/compile_fail"
cp "$scripts/diff_kotlinc.sh" "$tmp/repo/Scripts/"
runner="$tmp/repo/Scripts/diff_kotlinc.sh"
source "$scripts/lib/test_diff_mock_jar.sh" "$tmp"
: > "$tmp/artifact/manifest.json"
printf 'fun main() { unknownFunction() }\n' > "$tmp/compile_fail/bad.kt"
printf '// DIFF_SKIP_NATIVE\nfun main() {}\n' > "$tmp/excluded.kt"
cat > "$tmp/bin/kotlinc" <<'MOCK'
#!/usr/bin/env bash
echo "stock $*" >> "$TRACE"
[[ "$*" != *compile_fail* ]] || exit 1
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
  shift
done
exit 2
MOCK
cat > "$tmp/bin/kswiftc" <<'MOCK'
#!/usr/bin/env bash
if [[ " $* " == *" --stdlib-only "* ]]; then
  echo "producer $*" >> "$TRACE"
  while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then mkdir -p "$2"; : > "$2/manifest.json"; exit 0; fi
    shift
  done
  exit 2
fi
echo "candidate $*" >> "$TRACE"
if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" ]]; then
  echo "artifact=${DIFF_STDLIB_LIBRARY-unset} expected=$DIFF_NATIVE_EXPECT_STDOUT" >> "$TRACE"
  echo "limits $DIFF_NATIVE_STDLIB_MODE $DIFF_COMPILE_TIMEOUT $DIFF_RUN_TIMEOUT" >> "$TRACE"
  if [[ "${MOCK_FAILURE:-}" == source-timeout && "$DIFF_NATIVE_STDLIB_MODE" == source ]]; then exit 124; fi
fi
[[ "$*" != *compile_fail* ]] || exit 1
while [[ $# -gt 0 ]]; do
  if [[ "$1" == -o ]]; then
    cat > "$2" <<'PROGRAM'
#!/usr/bin/env bash
if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" ]]; then
  cat "$DIFF_NATIVE_EXPECT_STDOUT"
  case "${MOCK_FAILURE:-}" in
    raw) printf '\r' ;;
    stderr) echo unexpected >&2 ;;
    timeout) exit 124 ;;
  esac
  exit 0
fi
printf '1.0\n1.0\n1.0\n[1, s, 1.0]\n'
printf '%s' "${MOCK_EXTRA_OUTPUT:-}"
exit "${MOCK_EXIT:-0}"
PROGRAM
    chmod +x "$2"; exit 0
  fi
  shift
done
exit 2
MOCK
cat > "$tmp/bin/java" <<'MOCK'
#!/usr/bin/env bash
echo "reference-run $*" >> "$TRACE"
if [[ -n "${DIFF_NATIVE_EXPECT_STDOUT:-}" ]]; then
  cat "$DIFF_NATIVE_EXPECT_STDOUT"
  if [[ "${MOCK_FAILURE:-}" == reference ]]; then printf '\r'; fi
  exit 0
fi
printf '1.0\n1.0\n1.0\n[1, s, 1.0]\n'
MOCK
cat > "$tmp/bin/curl" <<'MOCK'
#!/usr/bin/env bash
echo "curl $*" >> "$TRACE"
exit 89
MOCK
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH" KSWIFTC="$tmp/bin/kswiftc" KOTLINC="$tmp/bin/kotlinc" JAVA_BIN="$tmp/bin/java"
export TRACE="$tmp/trace" MOCK_JAR="$tmp/mock.jar"
unset DIFF_NATIVE_STDLIB_MODE DIFF_NATIVE_EXPECT_STDOUT DIFF_KSWIFTC_FLAGS DIFF_STDLIB_LIBRARY DIFF_PARALLEL_NATIVE_COMPILE KOTLINC_CLASSPATH
unset DIFF_COMPILE_TIMEOUT DIFF_RUN_TIMEOUT
export DIFF_BACKEND=native

run() {
  local title="$1" want="$2" needle="$3" file="$4" status=0
  shift 4
  : > "$TRACE"
  env "$@" bash "$runner" "$file" > "$tmp/output" 2>&1 || status=$?
  if [[ "$status" != "$want" ]] || ! grep -Fq -- "$needle" "$tmp/output"; then
    echo "FAIL $title: wanted $want and $needle, got $status" >&2
    cat "$tmp/output" "$TRACE" >&2
    exit 1
  fi
}
trace_line() {
  if ! grep -Fq -- "$1" "$TRACE"; then
    echo "FAIL missing trace: $1" >&2; cat "$TRACE" >&2; exit 1
  fi
}
no_trace() {
  if grep -Fq -- "$1" "$TRACE"; then
    echo "FAIL unexpected trace: $1" >&2; cat "$TRACE" >&2; exit 1
  fi
}
for opt in O0 O2; do
  run "source $opt" 0 'Summary: total=1 failed=0 passed=1' "$fixture" \
    DIFF_NATIVE_STDLIB_MODE=source DIFF_KSWIFTC_FLAGS="-$opt -m Bug214PairTripleDoubleABI"
  trace_line "candidate --stdlib-from-source -$opt -m Bug214PairTripleDoubleABI $fixture"
  no_trace 'producer '; no_trace ' --stdlib-library '; no_trace ' --no-stdlib '; no_trace 'curl '
  echo "PASS explicit source $opt exact BUG-214 fixture and module, no producer"
done
domain="$tmp/repo/Scripts/diff_source_cases"
mkdir "$domain"
cp "$fixture" "$domain/probe.kt"
run 'domain without source' 1 'requires DIFF_NATIVE_STDLIB_MODE=source' "$domain/probe.kt"
test ! -s "$TRACE"
run 'missing domain oracle' 1 'missing fixed Native source stdout' "$domain/probe.kt" DIFF_NATIVE_STDLIB_MODE=source
test ! -s "$TRACE"
printf 'wrong\n' > "$domain/probe.out"
run 'both producers disagree with domain oracle' 1 'differs from fixed Native source stdout' "$domain/probe.kt" \
  DIFF_NATIVE_STDLIB_MODE=source
printf '1.0\n1.0\n1.0\n[1, s, 1.0]\n' > "$domain/probe.out"
cp "$domain/probe.kt" "$domain/second.kt"
cp "$domain/probe.out" "$domain/second.out"
for opt in O0 O2; do
  run "domain $opt" 0 'Summary: total=2 failed=0 passed=2' "$domain" \
    DIFF_NATIVE_STDLIB_MODE=source DIFF_KSWIFTC_FLAGS="-$opt --no-incremental"
  trace_line "candidate --stdlib-from-source -$opt --no-incremental $domain/probe.kt"
  trace_line "candidate --stdlib-from-source -$opt --no-incremental $domain/second.kt"
  no_trace 'producer '; no_trace ' --stdlib-library '; no_trace ' --no-stdlib '
done
run 'candidate adds a carriage return' 1 'differs from fixed Native source stdout' "$domain/probe.kt" \
  DIFF_NATIVE_STDLIB_MODE=source MOCK_EXTRA_OUTPUT=$'\r'
run 'candidate exits nonzero' 1 'kswiftc=1 expected=0' "$domain/probe.kt" \
  DIFF_NATIVE_STDLIB_MODE=source MOCK_EXIT=1
for marker in 'XFAIL: mismatch' 'DIFF_EXPECT_EXIT: 23'; do
  printf '// %s\nfun main() {}\n' "$marker" > "$domain/probe.kt"
  run "reject $marker" 1 'Native source domains require zero exit' "$domain/probe.kt" DIFF_NATIVE_STDLIB_MODE=source
  test ! -s "$TRACE"
done
echo 'PASS source domains require explicit source mode, exact output and successful execution'
run 'default artifact' 0 'Summary: total=1 failed=0 passed=1' "$fixture"
trace_line 'producer --stdlib-only --emit library'
trace_line 'candidate --no-stdlib --stdlib-library'
no_trace ' --stdlib-from-source '
echo 'PASS default artifact producer/consumer unchanged'
run 'explicit artifact' 0 'Summary: total=1 failed=0 passed=1' "$fixture" DIFF_STDLIB_LIBRARY="$tmp/artifact"
trace_line "candidate --no-stdlib --stdlib-library $tmp/artifact"
no_trace 'producer '
echo 'PASS explicit artifact no producer'
# A default artifact exists from the earlier producer; source must still ignore it.
run 'parallel source' 0 'Summary: total=1 failed=0 passed=1' "$fixture" \
  DIFF_NATIVE_STDLIB_MODE=source DIFF_PARALLEL_NATIVE_COMPILE=1 DIFF_KSWIFTC_FLAGS=-O2
trace_line 'candidate --stdlib-from-source -O2'
no_trace 'producer '; no_trace ' --stdlib-library '
echo 'PASS parallel source compile ignores existing default artifact'
run 'compile-fail source' 0 'Summary: total=1 failed=0 passed=1' "$tmp/compile_fail/bad.kt" \
  DIFF_NATIVE_STDLIB_MODE=source
trace_line 'candidate --stdlib-from-source'
no_trace 'producer '; no_trace ' --stdlib-library '; no_trace 'reference-run '
echo 'PASS compile-fail source uses same source policy'
run 'excluded source' 1 'No cases selected for DIFF_BACKEND=native' "$tmp/excluded.kt" DIFF_NATIVE_STDLIB_MODE=source
test ! -s "$TRACE"
echo 'PASS excluded inputs do not invoke tools'
for mode in jvm wasm; do
  run "source $mode" 1 'requires the native backend' "$fixture" DIFF_BACKEND="$mode" DIFF_NATIVE_STDLIB_MODE=source
  test ! -s "$TRACE"; echo "PASS reject source mode with $mode"
done
run 'explicit artifact and source' 1 'without DIFF_STDLIB_LIBRARY' "$fixture" \
  DIFF_NATIVE_STDLIB_MODE=source DIFF_STDLIB_LIBRARY="$tmp/artifact"
test ! -s "$TRACE"; echo 'PASS reject explicit artifact and source'
for flag in --stdlib --no-stdlib --stdlib-only --stdlib-from-source '--stdlib-library fake.kklib' --stdlib-library=fake.kklib; do
  run "conflicting $flag" 1 'Conflicting stdlib option' "$fixture" \
    DIFF_NATIVE_STDLIB_MODE=source DIFF_KSWIFTC_FLAGS="$flag"
  test ! -s "$TRACE"; echo "PASS reject $flag in source mode"
done
run 'manual source flag' 1 'Use DIFF_NATIVE_STDLIB_MODE=source' "$fixture" DIFF_KSWIFTC_FLAGS=--stdlib-from-source
test ! -s "$TRACE"; echo 'PASS reject manual source flag in native artifact mode'
run 'unknown mode' 1 'Invalid DIFF_NATIVE_STDLIB_MODE' "$fixture" DIFF_NATIVE_STDLIB_MODE=unknown
test ! -s "$TRACE"; echo 'PASS reject unknown stdlib mode'

expected="$scripts/../Tests/SharedFixtures/Kotlin/anonymous_object_outer_run.expected"
run 'no skipped expectation' 1 'No cases selected for DIFF_BACKEND=native' "$tmp/excluded.kt" \
  DIFF_NATIVE_STDLIB_MODE=source DIFF_NATIVE_EXPECT_STDOUT="$expected"
test ! -s "$TRACE"
run 'no directory expectation' 1 'requires a single Native input' "$tmp/compile_fail" DIFF_NATIVE_EXPECT_STDOUT="$expected"
run 'no negative expectation' 1 'requires a passing Native runtime case' "$tmp/compile_fail/bad.kt" DIFF_NATIVE_EXPECT_STDOUT="$expected" DIFF_STDLIB_LIBRARY="$tmp/artifact"
printf '// DIFF_EXPECT_EXIT: 7\nfun main() {}\n' > "$tmp/exit.kt"
run 'no nonzero expectation' 1 'requires exit 0' "$tmp/exit.kt" DIFF_NATIVE_EXPECT_STDOUT="$expected" DIFF_STDLIB_LIBRARY="$tmp/artifact"
echo 'PASS fixed stdout requires a single successful Native case'

runner="$tmp/repo/Scripts/diff_native_anonymous_object_outer_run.sh"
cp "$scripts/diff_native_anonymous_object_outer_run.sh" "$runner"
mkdir -p "$tmp/repo/Tests"
ln -s "$scripts/../Tests/SharedFixtures" "$tmp/repo/Tests/SharedFixtures"
fixtures="$tmp/repo/Scripts/../Tests/SharedFixtures/Kotlin"
run 'missing artifact' 1 'Set DIFF_STDLIB_LIBRARY' O0
run 'unsupported optimization' 1 'O0|O2' O1 DIFF_STDLIB_LIBRARY="$tmp/artifact"
run 'no timeout' 1 'positive number of seconds' O2 DIFF_STDLIB_LIBRARY="$tmp/artifact" DIFF_COMPILE_TIMEOUT=0
for opt in O0 O2; do
  run "capture $opt" 0 'Summary: total=1 failed=0 passed=1' "$opt" DIFF_STDLIB_LIBRARY="$tmp/artifact"
  [[ "$(grep -c '^candidate ' "$TRACE")" == 4 && "$(grep -c '^stock ' "$TRACE")" == 4 ]]
  no_trace 'producer '
  source_timeout=2100
  if [[ "$opt" == O2 ]]; then source_timeout=4200; fi
  [[ "$(grep -cx 'limits artifact 900 10' "$TRACE")" == 2 ]]
  [[ "$(grep -cx "limits source $source_timeout 60" "$TRACE")" == 2 ]]
  for name in anonymous_object_outer_run anonymous_object_outer_run_controls; do
    flags="-$opt -m AnonymousObjectOuterRun --no-incremental $fixtures/$name.kt"
    trace_line "candidate --no-stdlib --stdlib-library $tmp/artifact $flags"
    trace_line "candidate --stdlib-from-source $flags"
    trace_line "artifact=unset expected=$fixtures/$name.expected"
    trace_line "artifact=$tmp/artifact expected=$fixtures/$name.expected"
  done
  echo "PASS exact capture fixtures and module in both Native modes $opt"
done
for failure in raw reference stderr timeout; do
  case "$failure" in
    raw) reason='candidate raw stdout differs' ;;
    reference) reason='reference raw stdout differs' ;;
    stderr) reason='expected empty runtime stderr' ;;
    timeout) reason='run kotlinc=0 kswiftc=124' ;;
  esac
  run "reject $failure" 1 "$reason" O0 DIFF_STDLIB_LIBRARY="$tmp/artifact" MOCK_FAILURE="$failure"
  [[ "$(grep -c '^candidate ' "$TRACE")" == 1 ]]
  echo "PASS stop on capture $failure failure"
done
run 'stop on source compile timeout' 1 'kswiftc=124' O2 \
  DIFF_STDLIB_LIBRARY="$tmp/artifact" DIFF_COMPILE_TIMEOUT=43 MOCK_FAILURE=source-timeout
[[ "$(grep -c '^candidate ' "$TRACE")" == 3 ]]
trace_line 'limits artifact 43 10'
trace_line 'limits source 43 60'
no_trace 'producer '
echo 'PASS stop on source timeout without falling back to artifact'
