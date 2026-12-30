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
case "${SHARD_FIXTURE:-core}" in
    backend)
        awk 'BEGIN {
            for (i = 0; i < 1180; i++) printf "CompilerBackendTests.JVMBackendTests/test%04d()\n", i
            for (i = 0; i < 4061; i++) printf "CompilerBackendTests.Suite%03d/test%04d()\n", i % 655, i
            print "Other.Suite/testIgnored"
        }' ;;
    duplicate)
        printf '%s\n' 'Core.Suite/test000()' 'Core.Suite/test000()' ;;
    *)
        awk 'BEGIN {
            for (i = 0; i < 804; i++) printf "Core.Suite/test%03d()\n", i
            print "Other.Suite/testIgnored"
        }' ;;
esac
STUB
cat > "$scratch/swift_test.sh" <<'STUB'
set -euo pipefail
[[ "$1" == --skip-build && "$2" == --filter ]]
printf '%s\n' "$3" >> "$SHARD_CALLS"
if [[ -n "${SHARD_FAILURES:-}" ]]; then
    call_count="$(wc -l < "$SHARD_CALLS" | tr -d ' ')"
    IFS=, read -r -a failures <<< "$SHARD_FAILURES"
    exit "${failures[call_count - 1]:-0}"
fi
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

# Two cohorts in one module: only the serial scan prunes the parallel subtree.
mkdir -p "$scratch/Tests/Parallel/Nested" "$scratch/empty"
printf '@Suite\nstruct ParallelSuite {\n    @Test func testOne() {}\n}\n' > "$scratch/Tests/Parallel/Nested/ParallelSuite.swift"
: > "$SHARD_CALLS"
run_shard --mode static --require-matches --tests-dir "$scratch/Tests/" --exclude-subdirectory Parallel --target-prefix RuntimeTests -- --no-parallel
[[ $(wc -l < "$SHARD_CALLS") -eq 2 ]]
grep -Fq 'Suite50' "$SHARD_CALLS"
if grep -Fq 'ParallelSuite' "$SHARD_CALLS"; then exit 1; fi
: > "$SHARD_CALLS"
run_shard --mode static --require-matches --tests-dir "$scratch/Tests/Parallel" --target-prefix RuntimeTests
[[ $(cat "$SHARD_CALLS") == '^RuntimeTests\.(ParallelSuite)(/|$)' ]]
: > "$SHARD_CALLS"
if run_shard --mode static --require-matches --tests-dir "$scratch/empty" --target-prefix RuntimeTests > "$scratch/error" 2>&1; then
    echo 'Expected an empty required static cohort to fail' >&2
    exit 1
fi
grep -Fq 'required static shard 0 has no suites' "$scratch/error"
if run_shard --mode static --require-matches --tests-dir "$scratch/Tests" --exclude-subdirectory Missing --target-prefix RuntimeTests > "$scratch/error" 2>&1; then
    echo 'Expected a missing pruned subtree to fail' >&2
    exit 1
fi
grep -Fq 'expected direct subdirectory' "$scratch/error"
[[ ! -s "$SHARD_CALLS" ]]

# Exact method discovery keeps a large multi-file suite distributed across
# every shard. Exercise a realistic 5241-ID shape, including 1180 JVM methods.
export SHARD_FIXTURE=backend
for i in {0..7}; do
    export SHARD_CALLS="$scratch/backend-$i"
    : > "$SHARD_CALLS"
    run_shard --mode dynamic --require-matches --continue-on-failure \
        --list-filter '^CompilerBackendTests\.' --target-prefix CompilerBackendTests \
        --shard-index "$i" --shard-count 8
done
python3 - "$scratch" <<'PYTEST'
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
expected = {f"CompilerBackendTests.JVMBackendTests/test{i:04d}()" for i in range(1180)}
expected |= {f"CompilerBackendTests.Suite{i % 655:03d}/test{i:04d}()" for i in range(4061)}
seen = set()
for shard in range(8):
    found = set()
    chunks = (root / f"backend-{shard}").read_text().splitlines()
    assert len(chunks) == 2
    for pattern in chunks:
        assert pattern.startswith("^(") and pattern.endswith(")(/|$)")
        ids = [line.replace(r"\.", ".").replace(r"\(", "(").replace(r"\)", ")")
               for line in pattern[2:-6].split("|")]
        assert len(ids) <= 400 and len(set(ids)) == len(ids)
        assert not found.intersection(ids)
        found.update(ids)
    assert len(found) in (655, 656)
    assert 147 <= sum(".JVMBackendTests/" in entry for entry in found) <= 148
    assert not seen.intersection(found)
    seen.update(found)
assert seen == expected
PYTEST
unset SHARD_FIXTURE
export SHARD_CALLS="$scratch/calls"

# An opt-in required filter never reports success with no discovered IDs,
# an empty shard, or ambiguous duplicate IDs. Legacy mode is unchanged.
: > "$SHARD_CALLS"
run_shard --mode dynamic --list-filter '^DoesNotExist\.'
if run_shard --mode dynamic --require-matches --list-filter '^DoesNotExist\.' > "$scratch/error" 2>&1; then
    echo 'Expected required filter to fail' >&2
    exit 1
fi
grep -F 'no tests matched required filter' "$scratch/error"
if run_shard --mode dynamic --require-matches --list-filter 'test000' --shard-index 1 --shard-count 2 > "$scratch/error" 2>&1; then
    echo 'Expected required empty shard to fail' >&2
    exit 1
fi
grep -F 'required shard 1 has no tests' "$scratch/error"
export SHARD_FIXTURE=duplicate
if run_shard --mode dynamic --require-matches --list-filter '^Core\.' > "$scratch/error" 2>&1; then
    echo 'Expected required duplicate IDs to fail' >&2
    exit 1
fi
grep -F 'duplicate discovered test identifiers' "$scratch/error"
unset SHARD_FIXTURE
[[ ! -s "$SHARD_CALLS" ]]

# Preserve the first ordinary failure while finishing the other chunks.
export SHARD_FAILURES=17,0,23
: > "$SHARD_CALLS"
status=0
run_shard --mode dynamic --continue-on-failure --list-filter '^Core\.' || status=$?
[[ $status == 17 && $(wc -l < "$SHARD_CALLS") -eq 3 ]]
: > "$SHARD_CALLS"
status=0
run_shard --mode dynamic --list-filter '^Core\.' || status=$?
[[ $status == 17 && $(wc -l < "$SHARD_CALLS") -eq 1 ]]
export SHARD_FAILURES=143,0,0
: > "$SHARD_CALLS"
status=0
run_shard --mode dynamic --continue-on-failure --list-filter '^Core\.' || status=$?
[[ $status == 143 && $(wc -l < "$SHARD_CALLS") -eq 1 ]]
export SHARD_FAILURES=139,0,137
: > "$SHARD_CALLS"
status=0
run_shard --mode dynamic --continue-on-failure --list-filter '^Core\.' || status=$?
[[ $status == 139 && $(wc -l < "$SHARD_CALLS") -eq 3 ]]
unset SHARD_FAILURES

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
