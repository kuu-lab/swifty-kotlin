#!/usr/bin/env bash
# Invalid shard coordinates are configuration failures, not empty success.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/lib" "$tmp/bin" "$tmp/Tests"
cp "$script_dir/shard_swift_tests.sh" "$tmp/"
cp "$script_dir/lib/common.sh" "$tmp/lib/"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
printf 'final class SuiteA: XCTestCase {\n func testOne() {}\n}\n' > "$tmp/Tests/A.swift"
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
printf 'list\n' >> "$TRACE"
printf 'RuntimeTests.SuiteA/testOne()\n'
SWIFT
cat > "$tmp/swift_test.sh" <<'RUN'
#!/usr/bin/env bash
printf 'run\n' >> "$TRACE"
RUN
chmod +x "$tmp/bin/swift"
run() {
    local mode=$1; shift
    if [[ "$mode" == static ]]; then
        bash "$tmp/shard_swift_tests.sh" --mode static --tests-dir "$tmp/Tests" --target-prefix RuntimeTests "$@"
    else
        bash "$tmp/shard_swift_tests.sh" --mode dynamic --list-filter '^RuntimeTests\.' "$@"
    fi
}
if [[ ${1:-} == old-witness ]]; then
    : > "$TRACE"
    run static --require-matches --shard-index 0 --shard-count 0
    [[ "$(cat "$TRACE")" == run ]]
    : > "$TRACE"
    run dynamic --shard-index 2 --shard-count 2
    [[ "$(cat "$TRACE")" == list ]]
    echo 'Old sharder accepted invalid coordinates'
    exit
fi
for mode in static dynamic; do
    for pair in '0 0' '2 2' '-1 2' '0 -2' '0 typo' '08 10' '0 9999999999999999'; do
        read -r index count <<< "$pair"
        : > "$TRACE"
        rc=0
        run "$mode" --shard-index "$index" --shard-count "$count" > "$tmp/out" 2> "$tmp/err" || rc=$?
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -E 'shard (count and index|index must be less)' "$tmp/err"
    done
done
: > "$TRACE"
run static --require-matches --shard-index 0 --shard-count 1
[[ "$(cat "$TRACE")" == run ]]
: > "$TRACE"
run dynamic --shard-index 1 --shard-count 2
[[ "$(cat "$TRACE")" == list ]]
echo 'Swift shard coordinates validated'
