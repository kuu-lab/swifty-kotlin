#!/usr/bin/env bash
# Exercise the real wrapper/sharder argument construction and count the scans.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Scripts/lib" "$scratch/Tests" "$scratch/bin"
cp "$script_dir/swift_test.sh" "$script_dir/shard_swift_tests.sh" "$scratch/Scripts/"
cp "$script_dir/lib/common.sh" "$scratch/Scripts/lib/"
export REAL_GREP="$(command -v grep)" SCANS="$scratch/scans" CALL="$scratch/call"
export PATH="$scratch/bin:$PATH" KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
export SWIFT_BUILD_SYSTEM=native SWIFT_TEST_BUILD_JOBS=2 SWIFT_TEST_WORKERS=2
unset SWIFT_FRONTEND_THREADS SWIFT_TEST_PRODUCT
cat > "$scratch/bin/grep" <<'STUB'
#!/usr/bin/env bash
for arg in "$@"; do
    if [[ "$arg" == 'import XCTest' ]]; then
        printf 'scan\n' >> "$SCANS"
        break
    fi
done
exec "$REAL_GREP" "$@"
STUB
cat > "$scratch/bin/swift" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CALL"
if [[ "$1 $2" == 'test list' ]]; then
    printf '%s\n' 'Core.ProbeSuite/test()'
fi
STUB
cat > "$scratch/bin/xcrun" <<'STUB'
#!/usr/bin/env bash
[[ "$*" == '--find xctest' ]]
STUB
chmod +x "$scratch/bin/"*
printf '@Suite\nstruct ProbeSuite { @Test func test() {} }\n' > "$scratch/Tests/Probe.swift"

check_wrapper() {
    local fast="$1" expected_disable="$2"
    shift 2
    : > "$SCANS"
    KSWIFTK_CI_FAST_BUILD="$fast" bash "$scratch/Scripts/swift_test.sh" "$@" > /dev/null 2>&1
    [[ $(wc -l < "$SCANS" | tr -d ' ') == 1 ]]
    if [[ "$expected_disable" == yes ]]; then
        grep -Fxq -- '--disable-xctest' "$CALL"
    else
        ! grep -Fxq -- '--disable-xctest' "$CALL"
    fi
}
check_wrapper 1 yes --skip-build
check_wrapper 1 yes list --skip-build
check_wrapper 0 no --skip-build

# XCTest-enabled trees preserve the original flags without scanning twice.
printf '\nimport XCTest\n' >> "$scratch/Tests/Probe.swift"
check_wrapper 1 no --skip-build
check_wrapper 1 no list --skip-build

# A static shard never lists SwiftPM tests. A dynamic shard prepares the
# original list flags once. Stub the subsequent child wrapper, which has its
# own scan policy exercised above.
printf '@Suite\nstruct ProbeSuite { @Test func test() {} }\n' > "$scratch/Tests/Probe.swift"
cat > "$scratch/Scripts/swift_test.sh" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
: > "$SCANS"
: > "$CALL"
KSWIFTK_CI_FAST_BUILD=1 bash "$scratch/Scripts/shard_swift_tests.sh" --mode static --tests-dir "$scratch/Tests" --target-prefix Core --require-matches > /dev/null 2>&1
[[ ! -s "$SCANS" && ! -s "$CALL" ]]
: > "$SCANS"
KSWIFTK_CI_FAST_BUILD=1 bash "$scratch/Scripts/shard_swift_tests.sh" --mode dynamic --list-filter '^Core\.' --require-matches > /dev/null 2>&1
[[ $(wc -l < "$SCANS" | tr -d ' ') == 1 ]]
grep -Fxq -- '--disable-xctest' "$CALL"
echo 'test_swift_xctest_scan.sh: all assertions passed.'
