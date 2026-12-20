#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/bin"
cp "$script_dir/shard_swift_tests.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export SHARD_TEST_LIST="$tmp/tests" SHARD_CALLS="$tmp/calls"
{
    for i in {000..400}; do printf 'NightlyTests.Suite/test%s()\n' "$i"; done
    # Include a free function, a duplicated ID, an exclusion, and an impostor
    # that would be accepted if awk consumed the regex's escaped period.
    printf '%s\n' 'NightlyTests.topLevel(value:)' 'NightlyTests.Suite/test000()' \
        'NightlyTests.Skip/special()' 'NightlyTestsXSneak/test()' 'OtherTests.C/test()'
} > "$SHARD_TEST_LIST"

cat >"$tmp/bin/swift" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2 $3" == 'test list --skip-build' ]]
cat "$SHARD_TEST_LIST"
STUB
chmod +x "$tmp/bin/swift"
cat > "$tmp/Scripts/swift_test.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
[[ "$1 $2" == '--skip-build --filter' ]]
[[ "$4" == '--no-parallel' ]]
printf '%s\n' "$3" >> "$SHARD_CALLS"
if [[ "${FAIL_FIRST:-0}" == 1 && "$(wc -l < "$SHARD_CALLS")" -eq 1 ]]; then
  exit 21
fi
STUB

export PATH="$tmp/bin:$PATH"
export SWIFT_BUILD_SYSTEM=native
export KSWIFTK_CI_FAST_BUILD=0 SWIFT_ENABLE_COMPILE_CACHE=0
shard() {
    bash "$tmp/Scripts/shard_swift_tests.sh" --mode dynamic --require-matches \
        --list-exclude '^NightlyTests\.Skip/' "$@"
}
for i in {0..3}; do
    shard --list-filter '^NightlyTests\.' --list-only --shard-index "$i" --shard-count 4
done >"$tmp/union"
LC_ALL=C sort "$tmp/union" >"$tmp/actual"
grep -E '^NightlyTests\.' "$SHARD_TEST_LIST" | grep -v '^NightlyTests\.Skip/' |
    LC_ALL=C sort -u >"$tmp/expected"
cmp "$tmp/expected" "$tmp/actual"
if shard --list-filter '^Missing\.' --list-only >"$tmp/error" 2>&1; then
    echo 'expected missing-target failure' >&2
    exit 1
fi
grep -F 'no tests matched required regex' "$tmp/error"
if shard --list-filter '^NightlyTests\.' --list-only --shard-count 1 --shard-index 1; then
    echo 'expected invalid shard failure' >&2
    exit 1
fi

status=0
FAIL_FIRST=1 shard --list-filter '^NightlyTests\.' --continue-on-failure -- --no-parallel || status=$?
[[ "$status" -eq 21 ]] && [[ "$(wc -l < "$SHARD_CALLS")" -eq 2 ]]
python3 - "$tmp/expected" "$SHARD_CALLS" <<'PY'
from pathlib import Path
import re
import sys

tests = Path(sys.argv[1]).read_text().splitlines()
filters = [re.compile(pattern) for pattern in Path(sys.argv[2]).read_text().splitlines()]
assert all(sum(bool(pattern.search(test)) for pattern in filters) == 1 for test in tests)
assert all(sum(bool(pattern.search(f"{test}/argument")) for pattern in filters) == 1 for test in tests)
assert not any(pattern.search("NightlyTestsXSneak/test()") for pattern in filters)
PY
echo 'Nightly Swift sharding checks passed'

# The four core shards do not duplicate plain Lean groups, but the dedicated
# test shard still exercises oracle, environment-specific, and excluded tests.
groups="$(LEAN_CHECK_SCOPE=nightly SWIFT_BUILD_SYSTEM=native LEANCHECK_DRY_RUN=1 \
    bash "$script_dir/check_lean.sh" --skip-build)"
grep -F 'filter=^CompilerCoreFrontendTests\.TypeArgumentsLeanParityTests/' <<<"$groups"
grep -F 'filter=^CompilerCoreTests\.JVMReifiedClonesTests/' <<<"$groups"
grep -F 'env=[KSWIFTK_KIR_VERIFY=1]' <<<"$groups"
grep -F 'CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels' <<<"$groups"
grep -F 'CompilerCoreKIRLoweringTests\.TailrecJoinPruningTests/' <<<"$groups"
