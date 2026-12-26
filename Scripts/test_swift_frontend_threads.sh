#!/usr/bin/env bash
# Exercise the actual wrapper command construction without a Swift build.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Scripts/lib" "$scratch/Tests" "$scratch/bin"
for f in swift_build.sh build_swift_tests.sh swift_test.sh; do
    cp "$script_dir/$f" "$scratch/Scripts/"
done
cp "$script_dir/lib/common.sh" "$scratch/Scripts/lib/"
export SWIFT_THREAD_CALL="$scratch/call" PATH="$scratch/bin:$PATH"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_TEST_BUILD_TARGETS SWIFT_BUILD_DEFAULT_PRODUCTS
cat > "$scratch/bin/swift" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$SWIFT_THREAD_CALL"
if [[ "${SWIFT_FAKE_FAILURE:-}" == 1 ]]; then
    printf '%s\n' 'FAILED: Suite/test' 'FAILED: Other.test' 'FAILED: Suite/test'
    exit 1
fi
STUB
chmod +x "$scratch/bin/swift"

check() {
    local wrapper="$1" expected="$2"
    shift 2
    : > "$SWIFT_THREAD_CALL"
    bash "$scratch/Scripts/$wrapper" "$@" > "$scratch/output" 2>&1
    local actual=0 wanted=0
    actual="$(grep -cFx -- '-num-threads' "$SWIFT_THREAD_CALL" || true)"
    if [[ "$expected" != none ]]; then
        wanted=1
        grep -A2 -Fx -- '-num-threads' "$SWIFT_THREAD_CALL" | tail -1 | grep -Fxq "$expected"
    fi
    [[ "$actual" == "$wanted" ]] || { cat "$SWIFT_THREAD_CALL" >&2; exit 1; }
}

reject() {
    local wrapper="$1" needle="$2"
    shift 2
    : > "$SWIFT_THREAD_CALL"
    if bash "$scratch/Scripts/$wrapper" "$@" > "$scratch/output" 2>&1; then
        echo "Expected rejection for $wrapper" >&2
        exit 1
    fi
    [[ ! -s "$SWIFT_THREAD_CALL" ]] && grep -Fq "$needle" "$scratch/output"
}

for wrapper in swift_build.sh build_swift_tests.sh swift_test.sh; do
    check "$wrapper" none -j 4
    SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 check "$wrapper" 2 -j 4
    SWIFT_FRONTEND_THREADS=3 check "$wrapper" 3 --build-system=native -j 4
    SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 check "$wrapper" 5 -Xswiftc -num-threads -Xswiftc 5
    SWIFT_FRONTEND_THREADS=2 reject "$wrapper" 'requires explicit native SwiftPM' -j 4
    SWIFT_BUILD_SYSTEM=swiftbuild SWIFT_FRONTEND_THREADS=2 reject "$wrapper" 'requires explicit native SwiftPM' -j 4
    for value in 0 -1 abc 1.5; do
        SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS="$value" reject "$wrapper" 'must be a positive integer'
    done
done
# Verify effective backend precedence follows each wrapper's actual argument order.
SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 reject swift_build.sh 'requires explicit native SwiftPM' --build-system swiftbuild
SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 reject swift_test.sh 'requires explicit native SwiftPM' --build-system swiftbuild
SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 check build_swift_tests.sh 2 --build-system swiftbuild
# Normal skipped-build tests keep compiler flags aligned; discovery stays unchanged.
SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 check swift_test.sh 2 --skip-build
SWIFT_BUILD_SYSTEM=swiftbuild SWIFT_FRONTEND_THREADS=2 check swift_test.sh none list --skip-build
# The first caller argument must still suppress implicit debug flags.
for wrapper in swift_build.sh build_swift_tests.sh swift_test.sh; do
    KSWIFTK_CI_FAST_BUILD=1 KSWIFTK_DEBUG_INFO=none check "$wrapper" none -g -j 2
    grep -Fxq -- '-g' "$SWIFT_THREAD_CALL"
    if grep -Fxq -- '-debug-info-format' "$SWIFT_THREAD_CALL"; then
        echo "$wrapper: explicit first debug argument was ignored" >&2
        exit 1
    fi
    grep -Fxq -- '--disable-xctest' "$SWIFT_THREAD_CALL"
    KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_DEBUG_INFO=none check "$wrapper" none -j 2
    grep -Fxq -- '-debug-info-format' "$SWIFT_THREAD_CALL"
    if grep -Fxq -- '--disable-xctest' "$SWIFT_THREAD_CALL"; then
        echo "$wrapper: fast mode disabled but flag was inserted" >&2
        exit 1
    fi
done

KSWIFTK_CI_FAST_BUILD=1 KSWIFTK_DEBUG_INFO=none check swift_test.sh none list --skip-build
grep -Fxq -- '--disable-xctest' "$SWIFT_THREAD_CALL"
if grep -Fxq -- '-debug-info-format' "$SWIFT_THREAD_CALL"; then
    echo "swift test list received a build-only debug flag" >&2
    exit 1
fi

# Worker detection preserves command priority, validation, and empty success.
cat > "$scratch/bin/nproc" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' nproc >> "$PROBE_LOG"
printf '%s\n' "$NPROC_VALUE"
exit "$NPROC_STATUS"
STUB
cat > "$scratch/bin/sysctl" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == -n ]]
printf '%s\n' "$2" >> "$PROBE_LOG"
case "$2" in
    hw.logicalcpu) printf '%s\n' "$LOGICAL_VALUE" ;;
    hw.physicalcpu) printf '%s\n' "$PHYSICAL_VALUE" ;;
    *) exit 2 ;;
esac
STUB
chmod +x "$scratch/bin/nproc" "$scratch/bin/sysctl"
source "$scratch/Scripts/lib/common.sh"
export PROBE_LOG="$scratch/probes"
check_workers() {
    local expected="$1" probes="$2"
    : > "$PROBE_LOG"
    local actual
    actual="$(detect_workers)"
    [[ "$actual" == "$expected" ]]
    [[ "$(cat "$PROBE_LOG")" == "$probes" ]]
}
NPROC_VALUE=7 NPROC_STATUS=0 LOGICAL_VALUE=6 PHYSICAL_VALUE=4 check_workers 7 nproc
NPROC_VALUE=9 NPROC_STATUS=1 LOGICAL_VALUE=6 PHYSICAL_VALUE=4 check_workers 6 $'nproc\nhw.logicalcpu'
NPROC_VALUE=invalid NPROC_STATUS=0 LOGICAL_VALUE=0 PHYSICAL_VALUE=4 check_workers 4 $'nproc\nhw.logicalcpu\nhw.physicalcpu'
NPROC_VALUE=0 NPROC_STATUS=0 LOGICAL_VALUE=bad PHYSICAL_VALUE=0 check_workers '' $'nproc\nhw.logicalcpu\nhw.physicalcpu'

# Summary rows retain grouping and deduplication in failure order.
summary="$scratch/summary"
status=0
GITHUB_ACTIONS=true GITHUB_STEP_SUMMARY="$summary" SWIFT_FAKE_FAILURE=1     bash "$scratch/Scripts/swift_test.sh" -j 2 > "$scratch/failure" 2>&1 || status=$?
[[ "$status" == 1 ]]
cat > "$scratch/expected-summary" <<'TABLE'
## Swift Test Failures (2)

| Suite | Test |
|-------|------|
| `Suite` | `Suite/test` |
| `Other` | `Other.test` |

TABLE
cmp "$scratch/expected-summary" "$summary"
echo "test_swift_frontend_threads.sh: all assertions passed."
