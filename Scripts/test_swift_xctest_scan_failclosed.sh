#!/usr/bin/env bash
# Failed XCTest discovery must not be treated as an XCTest-free source tree.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
for script in swift_test.sh swift_build.sh build_swift_tests.sh shard_swift_tests.sh; do
    cp "$script_dir/$script" "$tmp/Scripts/"
done
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export REAL_GREP="$(command -v grep)" TRACE="$tmp/trace"
export PATH="$tmp/bin:$PATH" SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=1
export KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0 SWIFT_TEST_BUILD_JOBS=2 SWIFT_TEST_WORKERS=2
unset SWIFT_FRONTEND_THREADS SWIFT_TEST_PRODUCT
printf '@Suite\nstruct SuiteA { @Test func testOne() {} }\n' > "$tmp/Tests/Probe.swift"
cat > "$tmp/bin/grep" <<'GREP'
#!/usr/bin/env bash
for arg in "$@"; do
    if [[ "$arg" == 'import XCTest' && "$FAIL_SCAN" == 1 ]]; then
        exit 2
    fi
done
exec "$REAL_GREP" "$@"
GREP
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$TRACE"
if [[ "$1 $2" == 'test list' ]]; then printf 'Core.SuiteA/testOne()\n'; fi
SWIFT
chmod +x "$tmp/bin/"*
export FAIL_SCAN=1
for wrapper in swift_test.sh swift_build.sh build_swift_tests.sh shard_swift_tests.sh; do
    : > "$TRACE"
    args=()
    if [[ "$wrapper" == shard_swift_tests.sh ]]; then args=(--mode dynamic --list-filter '^Core\.' --require-matches); fi
    rc=0
    bash "$tmp/Scripts/$wrapper" "${args[@]}" > "$tmp/out" 2>&1 || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 && -s "$TRACE" ]]
        grep -Fx -- '--disable-xctest' "$TRACE"
    else
        [[ "$rc" == 2 && ! -s "$TRACE" ]]
        grep -F 'failed to scan Swift test sources for XCTest imports' "$tmp/out"
    fi
done
export FAIL_SCAN=0
: > "$TRACE"
bash "$tmp/Scripts/swift_test.sh" --skip-build
grep -Fx -- '--disable-xctest' "$TRACE"
echo 'Swift XCTest scan failure distinguished from no imports'
