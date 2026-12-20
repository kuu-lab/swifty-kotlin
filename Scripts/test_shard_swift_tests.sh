#!/usr/bin/env bash
# Exercise the actual sharder without building or running Swift tests.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/lib" "$scratch/bin" "$scratch/Tests"
cp "$script_dir/shard_swift_tests.sh" "$scratch/"
cp "$script_dir/lib/common.sh" "$scratch/lib/"
export PATH="$scratch/bin:$PATH"
export SHARD_CALLS="$scratch/calls"
export SWIFT_BUILD_SYSTEM=native KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
cat > "$scratch/bin/swift" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$*" == 'test list --skip-build --build-system native' ]]
awk 'BEGIN {
    for (i = 0; i < 804; i++) printf "Core.Suite/test%03d()\n", i
    print "Other.Suite/testIgnored"
}'
STUB
cat > "$scratch/swift_test.sh" <<'STUB'
set -euo pipefail
[[ "$1" == --skip-build && "$2" == --filter ]]
printf '%s\n' "$3" >> "$SHARD_CALLS"
STUB
chmod +x "$scratch/bin/swift"

run_shard() {
    bash "$scratch/shard_swift_tests.sh" "$@"
}

: > "$SHARD_CALLS"
run_shard --mode dynamic --list-filter '^Core\.' --list-exclude 'test803' --shard-index 0 --shard-count 2
awk -F'|' '
NR == 1 && NF == 401 && index($0, "test000\\(\\)") && index($0, "test798\\(\\)") { pass++ }
NR == 2 && NF == 3 && index($0, "test800\\(\\)") && index($0, "test802\\(\\)") { pass++ }
END { exit !(NR == 2 && pass == 2) }
' "$SHARD_CALLS"
if grep -Eq 'test001|test803|Other' "$SHARD_CALLS"; then exit 1; fi

awk 'BEGIN {
    for (i = 0; i < 51; i++) printf "final class Suite%02d: XCTestCase {\n func testOne() {}\n}\n", i
}' > "$scratch/Tests/Suites.swift"
: > "$SHARD_CALLS"
run_shard --mode static --tests-dir "$scratch/Tests" --target-prefix RuntimeTests -- --no-parallel
awk -F'|' '
NR == 1 && NF == 51 && /Suite00/ && /Suite49/ { pass++ }
NR == 2 && NF == 2 && /Suite50/ { pass++ }
END { exit !(NR == 2 && pass == 2) }
' "$SHARD_CALLS"

# A failing producer must not turn a nonempty shard into a green no-op.
cat > "$scratch/bin/sed" <<'STUB'
#!/usr/bin/env bash
exit 42
STUB
chmod +x "$scratch/bin/sed"
: > "$SHARD_CALLS"
if run_shard --mode dynamic --list-filter '^Core\.' > "$scratch/error" 2>&1; then
    echo 'Expected filter generation to fail' >&2
    exit 1
fi
grep -F 'could not generate dynamic test filters' "$scratch/error"
[[ ! -s "$SHARD_CALLS" ]]
