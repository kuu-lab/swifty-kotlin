#!/usr/bin/env bash
# A failed static discovery/assignment producer may output partial valid rows.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/lib" "$tmp/bin" "$tmp/Tests"
cp "$script_dir/shard_swift_tests.sh" "$tmp/"
cp "$script_dir/lib/common.sh" "$tmp/lib/"
export REAL_FIND="$(command -v find)" REAL_AWK="$(command -v awk)"
export PATH="$tmp/bin:$PATH"
export TRACE="$tmp/trace" FIXTURE_ROOT="$tmp"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
printf 'final class SuiteA: XCTestCase {\n func testOne() {}\n}\n' > "$tmp/Tests/A.swift"
printf 'final class SuiteB: XCTestCase {\n func testTwo() {}\n}\n' > "$tmp/Tests/B.swift"
cat > "$tmp/bin/find" <<'FIND'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == discovery ]]; then
    printf '%s\0' "$FIXTURE_ROOT/Tests/A.swift"
    exit 17
fi
exec "$REAL_FIND" "$@"
FIND
cat > "$tmp/bin/awk" <<'AWK'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == assignment && "$*" == *requested_index=* ]]; then
    cat >/dev/null
    printf 'SuiteA\n'
    exit 18
fi
exec "$REAL_AWK" "$@"
AWK
cat > "$tmp/swift_test.sh" <<'SWIFT'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TRACE"
SWIFT
chmod +x "$tmp/bin/find" "$tmp/bin/awk"
run() {
    bash "$tmp/shard_swift_tests.sh" --mode static --require-matches --tests-dir "$tmp/Tests" --target-prefix RuntimeTests
}
for stage in discovery assignment; do
    export FAIL_STAGE="$stage"
    : > "$TRACE"
    rc=0
    run > "$tmp/out" 2> "$tmp/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 && -s "$TRACE" ]]
        grep -F 'SuiteA' "$TRACE"
        if grep -Fq SuiteB "$TRACE"; then exit 1; fi
    else
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F "static suite $stage failed." "$tmp/err"
    fi
done
export FAIL_STAGE=none
: > "$TRACE"
run
grep -F 'SuiteA|SuiteB' "$TRACE"
echo 'Static Swift shard producer status verified'
