#!/usr/bin/env bash
# xargs batches must not lose extension test weights or duplicate suite IDs.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/lib" "$tmp/bin" "$tmp/Tests"
cp "$script_dir/shard_swift_tests.sh" "$tmp/"
cp "$script_dir/lib/common.sh" "$tmp/lib/"
export REAL_XARGS="$(command -v xargs)"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
cat > "$tmp/Tests/A.swift" <<'SWIFT'
#if os(macOS)
final class SuiteA: XCTestCase {
    func testOne() {}
}
#endif
SWIFT
cat > "$tmp/Tests/AOther.swift" <<'SWIFT'
#if !os(macOS)
final class SuiteA: XCTestCase {
    func testOne() {}
}
#endif
SWIFT
cat > "$tmp/Tests/AExtension.swift" <<'SWIFT'
extension SuiteA {
    func testTwo() {}
    func testThree() {}
    func testFour() {}
    func testFive() {}
}
SWIFT
cat > "$tmp/Tests/B.swift" <<'SWIFT'
final class SuiteB: XCTestCase {
    func testOne() {}
    func testTwo() {}
}
SWIFT
cat > "$tmp/bin/xargs" <<'XARGS'
#!/usr/bin/env bash
if [[ "$SPLIT_BATCHES" == 1 ]]; then
    exec "$REAL_XARGS" -n 1 "$@"
fi
exec "$REAL_XARGS" "$@"
XARGS
cat > "$tmp/swift_test.sh" <<'RUN'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$TRACE"
RUN
chmod +x "$tmp/bin/xargs"
run() {
    bash "$tmp/shard_swift_tests.sh" --mode static --require-matches --tests-dir "$tmp/Tests" --target-prefix RuntimeTests --shard-index "$1" --shard-count 2
}
for split in 0 1; do
    export SPLIT_BATCHES="$split"
    for index in 0 1; do
        : > "$TRACE"
        run "$index" > "$tmp/out" 2> "$tmp/log-$split-$index"
        cp "$TRACE" "$tmp/trace-$split-$index"
    done
done
if [[ ${1:-} == old-witness ]]; then
    grep -F 'found 3 candidate suite/class names' "$tmp/log-1-0"
    grep -F 'SuiteA|SuiteA' "$tmp/trace-1-1"
    echo 'Old sharder duplicated SuiteA across batches'
    exit
fi
for index in 0 1; do
    grep -F 'found 2 candidate suite/class names with estimated test weight 10.' "$tmp/log-0-$index"
    grep -F 'found 2 candidate suite/class names with estimated test weight 10.' "$tmp/log-1-$index"
    cmp "$tmp/trace-0-$index" "$tmp/trace-1-$index"
done
grep -F 'SuiteA' "$tmp/trace-1-0"
grep -F 'SuiteB' "$tmp/trace-1-1"
if grep -Fq SuiteA "$tmp/trace-1-1" || grep -Fq SuiteB "$tmp/trace-1-0"; then exit 1; fi
echo 'Static Swift shard multi-batch weights verified'
