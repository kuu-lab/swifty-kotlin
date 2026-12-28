#!/usr/bin/env bash
# A filter value named list/last is not a SwiftPM discovery subcommand.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
cp "$script_dir/swift_test.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
export SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 SWIFT_TEST_BUILD_JOBS=2
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_TEST_WORKERS SWIFT_TEST_PRODUCT
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TRACE"
if [[ -n "${TEST_OUTPUT:-}" ]]; then
    printf '%s\n' "$TEST_OUTPUT"
else
    printf 'Test run with %s tests passed\n' "$MATCHES"
fi
exit "${SWIFT_RESULT:-0}"
SWIFT
chmod +x "$tmp/bin/swift"
run() { bash "$tmp/Scripts/swift_test.sh" --skip-build "$@"; }
export MATCHES=0
if [[ ${1:-} == old-witness ]]; then
    run --filter list
    ! grep -Fxq -- '--parallel' "$TRACE"
    ! grep -Fxq -- '-num-threads' "$TRACE"
    echo 'Old wrapper treated filter list as discovery and accepted zero tests'
    exit
fi
for name in list last; do
    rc=0
    run --filter "$name" > "$tmp/out" 2>&1 || rc=$?
    [[ "$rc" == 1 ]]
    grep -F 'no tests matched the filter' "$tmp/out"
    grep -Fxq -- '--parallel' "$TRACE"
    grep -Fxq -- '-num-threads' "$TRACE"
done
run list
! grep -Fxq -- '--parallel' "$TRACE"
! grep -Fxq -- '-num-threads' "$TRACE"
export MATCHES=1
run --filter list
grep -Fxq -- '--parallel' "$TRACE"
# A failed log read must not masquerade as an absent marker. Restrict
# injection to this wrapper's captured output and the individual probes.
real_grep=$(command -v grep)
export REAL_GREP="$real_grep" PROBE_TRACE="$tmp/probes"
cat > "$tmp/bin/grep" <<'GREP'
#!/usr/bin/env bash
case "${*: -1}" in
    */swift_test_out.*)
        case "$2" in
            'No matching test cases were run') probe=literal ;;
            'Test run with 0 tests?|Executed 0 tests?') probe=zero ;;
            'Test run with [1-9][0-9]* tests?|Executed [1-9][0-9]* tests?') probe=positive ;;
            *) exec "$REAL_GREP" "$@" ;;
        esac
        printf '%s\n' "$probe" >> "$PROBE_TRACE"
        [[ "${FAIL_PROBE:-}" != "$probe" && "${FAIL_PROBE:-}" != all ]] || exit 2
        ;;
esac
exec "$REAL_GREP" "$@"
GREP
chmod +x "$tmp/bin/grep"
check_probe() {
    local expected_rc="$1" expected_probes="$2" expected_message="$3"
    shift 3
    local status=0
    : > "$PROBE_TRACE"
    run "$@" > "$tmp/out" 2>&1 || status=$?
    [[ "$status" == "$expected_rc" ]]
    [[ "$(cat "$PROBE_TRACE")" == "$expected_probes" ]]
    if [[ -n "$expected_message" ]]; then
        "$REAL_GREP" -F "$expected_message" "$tmp/out"
    fi
}
export TEST_OUTPUT='Test run with 0 tests passed' FAIL_PROBE=all
check_probe 2 literal 'unable to scan filtered test output' --filter Foo
export FAIL_PROBE=literal
check_probe 2 literal 'unable to scan filtered test output' --filter Foo
export FAIL_PROBE=zero
check_probe 2 $'literal\nzero' 'unable to scan filtered test output' --filter Foo
export TEST_OUTPUT=$'No matching test cases were run\nExecuted 3 tests' FAIL_PROBE=positive
check_probe 2 $'literal\npositive' 'unable to scan filtered test output' --filter Foo
export FAIL_PROBE=zero
check_probe 0 $'literal\npositive' 'All tests passed.' --filter Foo
export TEST_OUTPUT='Test run with 0 tests passed' FAIL_PROBE=
check_probe 1 $'literal\nzero\npositive' 'no tests matched the filter' --filter Foo
export TEST_OUTPUT='Executed 3 tests' FAIL_PROBE=positive
check_probe 0 $'literal\nzero' 'All tests passed.' --filter Foo
export TEST_OUTPUT='Test run with 0 tests passed' FAIL_PROBE=literal
check_probe 0 '' 'All tests passed.'
check_probe 0 '' '' list
export SWIFT_RESULT=7
check_probe 7 '' '' --filter Foo
unset SWIFT_RESULT TEST_OUTPUT FAIL_PROBE
echo 'Swift filter argument classification verified'
