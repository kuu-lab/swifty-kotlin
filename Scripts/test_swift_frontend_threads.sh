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
echo "test_swift_frontend_threads.sh: all assertions passed."
