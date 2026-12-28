#!/usr/bin/env bash
# A failed test capture is not a retryable Swift process crash.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
cp "$script_dir/swift_test.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export REAL_TEE="$(command -v tee)"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace" TEE_TRACE="$tmp/tee-trace"
export GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$tmp/summary"
export SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 SWIFT_TEST_BUILD_JOBS=2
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
printf '%s\n' "$FIRST_OUTPUT"
exit "$FIRST_STATUS"
SWIFT
cat > "$tmp/bin/tee" <<'TEE'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${FAIL_CAPTURE:-0}" == 1 && ! -s "$TEE_TRACE" ]]; then
    echo failed >> "$TEE_TRACE"
    if [[ "${PARTIAL_CAPTURE:-0}" == 1 ]]; then
        # Consume the whole subprocess output, but leave only the first
        # line in the log as a failed disk write could do.
        IFS= read -r first
        printf '%s\n' "$first" > "$1"
        printf '%s\n' "$first"
        cat
    else
        "$REAL_TEE" "$@"
    fi
    if [[ "${REMOVE_CAPTURE:-0}" == 1 ]]; then rm -f "$1"; fi
    exit 19
fi
echo complete >> "$TEE_TRACE"
exec "$REAL_TEE" "$@"
TEE
chmod +x "$tmp/bin/"*
run() {
    bash "$tmp/Scripts/swift_test.sh" --skip-build "$@"
}
check() {
    local expected_status="$1" expected_trace="$2" expected_tee="$3" rc=0
    shift 3
    : > "$TRACE"
    : > "$TEE_TRACE"
    rm -f "$GITHUB_STEP_SUMMARY"
    run "$@" > "$tmp/out" 2>&1 || rc=$?
    [[ "$rc" == "$expected_status" ]] || { cat "$tmp/out"; echo "unexpected exit: $rc"; exit 1; }
    [[ "$(cat "$TRACE")" == "$expected_trace" ]]
    [[ "$(cat "$TEE_TRACE")" == "$expected_tee" ]]
}
export FIRST_OUTPUT=$'Program crashed: test process\nFAILED: Suite/test'
export FIRST_STATUS=7 FAIL_CAPTURE=1 PARTIAL_CAPTURE=1
check 19 first failed
grep -Fq 'unable to capture Swift test output (tee exit 19)' "$tmp/out"
! grep -Fq 'retrying...' "$tmp/out"
! grep -Fq 'All tests passed.' "$tmp/out"
# A full failed capture still retains parsed genuine failure diagnostics.
export PARTIAL_CAPTURE=0
check 19 first failed
grep -Fq '::error title=Test Failure::Suite/test' "$tmp/out"
# A zero Swift status cannot hide an output-capture failure.
export FIRST_OUTPUT='Test run with 1 tests passed' FIRST_STATUS=0
check 19 first failed --filter Suite
grep -Fq 'unable to capture Swift test output (tee exit 19)' "$tmp/out"
! grep -Fq 'All tests passed.' "$tmp/out"
# If even the partial output file is unavailable, the known tee exit is
# still authoritative (and this is not an eligible retry).
export REMOVE_CAPTURE=1
check 19 first failed --filter Suite
grep -Fq 'unable to capture Swift test output (tee exit 19)' "$tmp/out"
! grep -Fq 'retrying...' "$tmp/out"
export REMOVE_CAPTURE=0
# Preserve normal pipeline status and Swift crash-only retry.
export FAIL_CAPTURE=0 FIRST_STATUS=7 FIRST_OUTPUT='ordinary nonzero exit'
check 7 first complete
export FIRST_OUTPUT='Program crashed: test process'
check 0 $'first\nretry' $'complete\ncomplete'
grep -Fq 'retrying...' "$tmp/out"
export FIRST_STATUS=0 FIRST_OUTPUT='Test run with 1 tests passed'
check 0 first complete
grep -Fq 'All tests passed.' "$tmp/out"
echo 'Swift crash-only retry rejects failed output capture'
