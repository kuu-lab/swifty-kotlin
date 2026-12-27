#!/usr/bin/env bash
# An unterminated failure record must prevent infrastructure-crash retry.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
cp "$script_dir/swift_test.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace" GITHUB_STEP_SUMMARY="$tmp/summary"
export GITHUB_ACTIONS=true SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 SWIFT_TEST_BUILD_JOBS=2
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_TEST_WORKERS SWIFT_TEST_PRODUCT
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
set -euo pipefail
if [[ -s "$TRACE" ]]; then
    echo retry >> "$TRACE"
    printf 'Test run with 1 tests passed\n'
    exit 0
fi
echo first >> "$TRACE"
printf '%s' "$FIRST_OUTPUT"
exit "${FIRST_STATUS:-1}"
SWIFT
chmod +x "$tmp/bin/swift"
run() { bash "$tmp/Scripts/swift_test.sh" --skip-build "$@"; }
check() {
    local expected_rc="$1" expected_trace="$2" expected_failure="$3"
    local rc=0
    : > "$TRACE"
    rm -f "$GITHUB_STEP_SUMMARY"
    run > "$tmp/out" 2>&1 || rc=$?
    [[ "$rc" == "$expected_rc" ]]
    [[ "$(cat "$TRACE")" == "$expected_trace" ]]
    if [[ -n "$expected_failure" ]]; then
        grep -Fq "::error title=Test Failure::$expected_failure" "$tmp/out"
        grep -Fq "\`$expected_failure\`" "$GITHUB_STEP_SUMMARY"
        ! grep -Fq 'crashed with a signal' "$tmp/out"
        ! grep -Fq 'All tests passed.' "$tmp/out"
    else
        [[ ! -e "$GITHUB_STEP_SUMMARY" ]]
    fi
}
# All existing recognized patterns may be complete but lack their final LF.
export FIRST_OUTPUT=$'Program crashed: test process\nFAILED: Suite/test'
check 1 first 'Suite/test'
export FIRST_OUTPUT=$'Program crashed: test process\nTest Case \'-[Suite.Class method]\' failed'
check 1 first 'Suite.Class method'
export FIRST_OUTPUT=$'Program crashed: test process\n✘ Test Suite.method'
check 1 first 'Suite.method'
export FIRST_OUTPUT=$'Program crashed: test process\n✗ Suite.other'
check 1 first 'Suite.other'
# An already parsed identical record stays deduplicated at EOF.
export FIRST_OUTPUT=$'Program crashed: test process\nFAILED: Suite/test\nFAILED: Suite/test'
check 1 first 'Suite/test'
[[ "$(grep -Fc '::error title=Test Failure::Suite/test' "$tmp/out")" == 1 ]]
# Ordinary line-terminated failure and failure without crash retain status.
export FIRST_OUTPUT=$'Program crashed: test process\nFAILED: Suite/test\n'
check 1 first 'Suite/test'
export FIRST_OUTPUT='FAILED: Suite/test'
check 1 first 'Suite/test'
# No complete failure record: crash retry remains eligible, including an
# ordinary unterminated trailing diagnostic.
export FIRST_OUTPUT=$'Program crashed: test process\nnonfailure tail'
check 0 $'first\nretry' ''
grep -Fq 'crashed with a signal' "$tmp/out"
grep -Fq 'All tests passed.' "$tmp/out"
export FIRST_OUTPUT='Program crashed: test process'
check 0 $'first\nretry' ''
export FIRST_OUTPUT='ordinary nonzero exit' FIRST_STATUS=7
check 7 first ''
export FIRST_OUTPUT='Test run with 1 tests passed' FIRST_STATUS=0
check 0 first ''
echo 'Swift crash retry preserves unterminated genuine failure records'
