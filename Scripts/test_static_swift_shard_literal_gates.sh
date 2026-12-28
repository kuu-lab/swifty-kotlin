#!/usr/bin/env bash
# Literal prefilters must not change the existing static lexer/state/weights.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/lib" "$tmp/bin" "$tmp/Tests"
cp "$scripts/shard_swift_tests.sh" "$tmp/"
cp "$scripts/lib/common.sh" "$tmp/lib/"
export REAL_XARGS="$(command -v xargs)" PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
cat > "$tmp/Tests/Alpha.swift" <<'SWIFT'
@Suite
// declassify infrastructure; not a declaration
@available(macOS 13, *)
struct Alpha {
    @Test
    @available(macOS 13, *)
    func testOne() {}
    @Test func testTwo() {}
}
SWIFT
cat > "$tmp/Tests/Extension.swift" <<'SWIFT'
// extensionX is not a matching extension
extension Alpha {
    func testThree() {}
}
SWIFT
cat > "$tmp/Tests/Beta.swift" <<'SWIFT'
final class Beta: XCTestCase {
    func testOne() {}
}
SWIFT
cat > "$tmp/Tests/Gamma.swift" <<'SWIFT'
@Suite struct Gamma {
    @Test func first() {}
    @Test func second() {}
}
SWIFT
cat > "$tmp/Tests/Delta.swift" <<'SWIFT'
@Suite
// classification and structure are only near matches
struct Delta {
    @Test func first() {}
}
SWIFT
cat > "$tmp/Tests/Near.swift" <<'SWIFT'
@Suite
structural Near
struct NotRegistered {}
final class NotXCTest: XCTestCas {}
@Suite
struct Ω {}
// className and extensionX are only near matches
SWIFT
cat > "$tmp/bin/xargs" <<'XARGS'
#!/usr/bin/env bash
if [[ "$SPLIT_BATCHES" == 1 ]]; then exec "$REAL_XARGS" -n 1 "$@"; fi
exec "$REAL_XARGS" "$@"
XARGS
chmod +x "$tmp/bin/xargs"
cat > "$tmp/swift_test.sh" <<'RUN'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == --skip-build && "$2" == --filter ]]
printf '%s\n' "$3" >> "$TRACE"
RUN
for split in 0 1; do
    export SPLIT_BATCHES="$split"
    for index in 0 1 2; do
        : > "$TRACE"
        bash "$tmp/shard_swift_tests.sh" --mode static --require-matches --tests-dir "$tmp/Tests" --target-prefix RuntimeTests --shard-index "$index" --shard-count 3 > "$tmp/out" 2> "$tmp/log"
        grep -F 'found 4 candidate suite/class names with estimated test weight 11.' "$tmp/log"
        case "$index" in
            0) [[ $(cat "$TRACE") == '^RuntimeTests\.(Alpha)(/|$)' ]] ;;
            1) [[ $(cat "$TRACE") == '^RuntimeTests\.(Gamma)(/|$)' ]] ;;
            2) [[ $(cat "$TRACE") == '^RuntimeTests\.(Beta|Delta)(/|$)' ]] ;;
        esac
    done
done
echo 'Static Swift literal gates preserve suite state, extension weights and exact shards'
