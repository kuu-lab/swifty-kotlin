#!/usr/bin/env bash
# Exercise actual wrappers with a controlled Swift executable and CPU probe.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Scripts/lib" "$scratch/Tests" "$scratch/bin"
for f in swift_build.sh build_swift_tests.sh swift_test.sh; do
    cp "$script_dir/$f" "$scratch/Scripts/"
done
cp "$script_dir/lib/common.sh" "$scratch/Scripts/lib/"
export PATH="$scratch/bin:$PATH" SWIFT_BUDGET_CALL="$scratch/call" SWIFT_BUDGET_WIDTH="$scratch/width"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_TEST_BUILD_TARGETS SWIFT_BUILD_DEFAULT_PRODUCTS
unset SWIFT_BUILD_JOBS SWIFT_TEST_BUILD_JOBS SWIFT_TEST_WORKERS SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH
unset KSWIFTK_VERIFY_MEMORY_BUDGET_MIB KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB
export CPU_PROBE=8
cat > "$scratch/bin/swift" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$SWIFT_BUDGET_CALL"
printf '%s\n' "${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-}" > "$SWIFT_BUDGET_WIDTH"
STUB
cat > "$scratch/bin/nproc" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$CPU_PROBE"
STUB
cat > "$scratch/bin/sysctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$CPU_PROBE"
STUB
cat > "$scratch/bin/xcrun" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == "--find xctest" ]]
STUB
chmod +x "$scratch/bin/"*
call() {
    local wrapper="$1"
    shift
    : > "$SWIFT_BUDGET_CALL"
    : > "$SWIFT_BUDGET_WIDTH"
    bash "$scratch/Scripts/$wrapper" "$@" > "$scratch/output" 2>&1
}
expect_jobs() {
    local want="$1" actual
    actual="$(awk 'p { print; exit } $0 == "-j" { p=1 }' "$SWIFT_BUDGET_CALL")"
    [[ "$actual" == "$want" ]] || { echo "expected -j ${want:-absent}, actual ${actual:-absent}" >&2; cat "$SWIFT_BUDGET_CALL" >&2; return 1; }
}
expect_width() {
    [[ "$(cat "$SWIFT_BUDGET_WIDTH")" == "$1" ]]
}
reject() {
    local wrapper="$1" needle="$2"
    : > "$SWIFT_BUDGET_CALL"
    if bash "$scratch/Scripts/$wrapper" > "$scratch/output" 2>&1; then
        echo "expected rejection: $wrapper" >&2; return 1
    fi
    [[ ! -s "$SWIFT_BUDGET_CALL" ]] && grep -Fq "$needle" "$scratch/output"
}

# No opt-in: preserve original automatic CPU jobs and Swift Testing defaults.
call swift_build.sh; expect_jobs 8
call swift_test.sh; expect_jobs 8; expect_width ""
call build_swift_tests.sh; expect_jobs ""

# Both budget values required; malformed, zero and under-one-worker fail
# before invoking the actual toolchain. Large values cannot overflow bash math.
for wrapper in swift_build.sh build_swift_tests.sh swift_test.sh; do
    KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=4096 reject "$wrapper" 'must both be positive integers'
    KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB=1536 reject "$wrapper" 'must both be positive integers'
    for invalid in '' 0 -1 1.5 abc 08 1000000000; do
        KSWIFTK_VERIFY_MEMORY_BUDGET_MIB="$invalid" KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB=1 reject "$wrapper" 'must both be positive integers'
        KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=4096 KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB="$invalid" reject "$wrapper" 'must both be positive integers'
    done
    KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=1023 KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB=1024 reject "$wrapper" 'smaller than one worker'
done

export KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=4096 KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB=1536
for wrapper in swift_build.sh build_swift_tests.sh swift_test.sh; do
    call "$wrapper"; expect_jobs 2
    CPU_PROBE=1 call "$wrapper"; expect_jobs 1
    CPU_PROBE=0 call "$wrapper"; expect_jobs 2
    KSWIFTK_VERIFY_MEMORY_BUDGET_MIB=1536 call "$wrapper"; expect_jobs 1
    call "$wrapper" -j 5; expect_jobs 5
    call "$wrapper" --jobs=5
    grep -Fxq -- '--jobs=5' "$SWIFT_BUDGET_CALL"
    expect_jobs ""
    call "$wrapper" -Xswiftc -j5; expect_jobs 2
    grep -Fxq -- '-j5' "$SWIFT_BUDGET_CALL"
done
SWIFT_BUILD_JOBS=6 call swift_build.sh; expect_jobs 6
SWIFT_TEST_BUILD_JOBS=6 call build_swift_tests.sh; expect_jobs 6
SWIFT_BUILD_JOBS=7 call build_swift_tests.sh; expect_jobs 7
SWIFT_TEST_BUILD_JOBS=6 call swift_test.sh; expect_jobs 6; expect_width 2
SWIFT_TEST_WORKERS=7 call swift_test.sh; expect_jobs 2; expect_width 7
SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH=7 call swift_test.sh; expect_width 7
call swift_test.sh --experimental-maximum-parallelization-width=7; expect_width ""
call swift_test.sh --no-parallel; expect_width ""
call swift_test.sh list --skip-build; expect_width ""
call swift_test.sh --skip-build; expect_width 2

# XCTest's separate worker knob uses the same cap, unless explicitly overridden.
printf '%s\n' 'import XCTest' > "$scratch/Tests/Fixture.swift"
call swift_test.sh; grep -A1 -Fx -- '--num-workers' "$SWIFT_BUDGET_CALL" | tail -1 | grep -Fxq 2
call swift_test.sh --num-workers 5; grep -A1 -Fx -- '--num-workers' "$SWIFT_BUDGET_CALL" | tail -1 | grep -Fxq 5
SWIFT_TEST_WORKERS=5 call swift_test.sh; expect_width 5
grep -A1 -Fx -- '--num-workers' "$SWIFT_BUDGET_CALL" | tail -1 | grep -Fxq 5
echo "Verification memory budget wrapper controls passed."
