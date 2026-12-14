#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-lean-registrations.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

for registration in "$script_dir"/lean_checks/*.sh; do
    bash -n "$registration"
done

mkdir -p "$test_dir/repo/Scripts/lean_checks" "$test_dir/repo/Sources/LeanParser" "$test_dir/bin"
cp "$script_dir/check_lean.sh" "$test_dir/repo/Scripts/"

export TEST_LEAN_PREFIX="$test_dir" TEST_LEAN_LOG="$test_dir/log"
cat > "$test_dir/bin/lean" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ "$1" == --print-prefix && "$PWD" == */Sources/LeanParser ]]
printf '%s\n' "$TEST_LEAN_PREFIX"
EOF
cat > "$test_dir/bin/lake" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ "$PWD" == */Sources/LeanParser ]]
if [[ "$1" == build ]]; then
    echo 'lake build' >> "$TEST_LEAN_LOG"
else
    [[ "$1" == env && "$3" == --run && "$4" == ../../Tests/Formal/*.lean ]]
    echo "oracle ${4##*/}" >> "$TEST_LEAN_LOG"
    echo "${4##*/}"
fi
EOF
cat > "$test_dir/repo/Scripts/build_lean.sh" <<'EOF'
set -eu
[[ "$LEAN" == /* && "$LEAN" -ef "$TEST_LEAN_PREFIX/bin/lean" ]]
if [[ "${1:-}" == --generate-enum-codes ]]; then
    echo 'generate enum codes' >> "$TEST_LEAN_LOG"
else
    echo 'build resource' >> "$TEST_LEAN_LOG"
fi
EOF
cat > "$test_dir/repo/Scripts/swift_test.sh" <<'EOF'
set -eu
if [[ "${EXPECT_FORWARDED_ARGS:-}" == yes ]]; then
    [[ "$1" == --skip-build && "$2" == -Xswiftc && "$3" == 'argument with spaces' ]]
    shift 3
fi
[[ "$#" == 2 && "$1" == --filter ]]
oracle=none
if [[ -n "${TEST_ORACLE:-}" ]]; then
    oracle=$(cat "$TEST_ORACLE")
fi
second_oracle=none
if [[ -n "${TEST_SECOND_ORACLE:-}" ]]; then
    second_oracle=$(cat "$TEST_SECOND_ORACLE")
fi
printf 'swift %s oracle=%s second=%s kir=%s feature=%s\n' "$2" "$oracle" "$second_oracle" "${KSWIFTK_KIR_VERIFY:-unset}" "${KSWIFTK_FEATURE_FLAG:-unset}" >> "$TEST_LEAN_LOG"
[[ "$2" != "${FAIL_TEST_FILTER:-}" ]] || exit 4
EOF
chmod +x "$test_dir/bin/lean" "$test_dir/bin/lake"
cat > "$test_dir/repo/Scripts/lean_checks/01-oracle.sh" <<'EOF'
run_lean_oracle_check Example.lean TEST_ORACLE '^CompilerCoreFrontendTests\.ExampleLeanCheck/' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/02-shared-oracle.sh" <<'EOF'
run_lean_oracle_check Example.lean TEST_SECOND_ORACLE '^CompilerCoreFrontendTests\.SharedOracleLeanCheck/' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/03-kir-labels.sh" <<'EOF'
KSWIFTK_KIR_VERIFY=1 run_lean_check '^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/04-following-check.sh" <<'EOF'
run_lean_check '^CompilerCoreTests\.FollowingLeanCheck/' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/05-feature-flag.sh" <<'EOF'
KSWIFTK_FEATURE_FLAG=1 run_lean_check '^CompilerCoreFrontendTests\.FeatureFlagLeanCheck/' "$@"
EOF

unset TEST_ORACLE TEST_SECOND_ORACLE KSWIFTK_KIR_VERIFY KSWIFTK_FEATURE_FLAG
export SWIFT_BUILD_SYSTEM=native
run_checks() {
    (cd "$test_dir" && LEAN=bin/lean ./repo/Scripts/check_lean.sh "$@")
}

cat > "$test_dir/expected" <<'EOF'
generate enum codes
lake build
oracle Example.lean
swift ^CompilerCoreFrontendTests\.ExampleLeanCheck/|^CompilerCoreFrontendTests\.SharedOracleLeanCheck/|^CompilerCoreTests\.FollowingLeanCheck/ oracle=Example.lean second=Example.lean kir=unset feature=unset
swift ^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels oracle=none second=none kir=1 feature=unset
swift ^CompilerCoreFrontendTests\.FeatureFlagLeanCheck/ oracle=none second=none kir=unset feature=1
EOF

EXPECT_FORWARDED_ARGS=yes run_checks --skip-build -Xswiftc 'argument with spaces'
diff -u "$test_dir/expected" "$TEST_LEAN_LOG"

rm "$TEST_LEAN_LOG"
run_checks
{ echo 'build resource'; sed -n '2,$p' "$test_dir/expected"; } | diff -u - "$TEST_LEAN_LOG"

rm "$TEST_LEAN_LOG"
status=0
EXPECT_FORWARDED_ARGS=yes FAIL_TEST_FILTER='^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels' \
    run_checks --skip-build -Xswiftc 'argument with spaces' || status=$?
[[ "$status" == 4 ]]
sed -n '1,5p' "$test_dir/expected" | diff -u - "$TEST_LEAN_LOG"

rm "$TEST_LEAN_LOG"
EXPECT_FORWARDED_ARGS=yes LEAN_CHECK_MODULES=CompilerCoreKIRLoweringTests \
    run_checks --skip-build -Xswiftc 'argument with spaces'
cat > "$test_dir/expected_filtered" <<'EOF'
swift ^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels oracle=none second=none kir=1 feature=unset
EOF
diff -u "$test_dir/expected_filtered" "$TEST_LEAN_LOG"

mv "$test_dir/repo/Scripts/lean_checks" "$test_dir/registrations"
rm "$TEST_LEAN_LOG"
if run_checks > "$test_dir/output" 2>&1; then
    echo 'FAIL: accepted missing Lean check registrations' >&2
    exit 1
fi
grep -qF 'No Lean regression checks registered' "$test_dir/output"
[[ ! -e "$TEST_LEAN_LOG" ]]

# Restore synthetic registrations for shard validation & execution tests
mv "$test_dir/registrations" "$test_dir/repo/Scripts/lean_checks"

assert_shard_error() {
    local description="$1"
    shift
    if env "$@" bash "$script_dir/check_lean.sh" --skip-build > "$test_dir/shard_err" 2>&1; then
        echo "FAIL: expected non-zero exit for invalid shard config ($description)" >&2
        exit 1
    fi
    grep -q 'error: LEAN_CHECK_SHARD_' "$test_dir/shard_err"
}

assert_shard_error "index without count" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=1 LEAN_CHECK_SHARD_COUNT=
assert_shard_error "count without index" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX= LEAN_CHECK_SHARD_COUNT=3
assert_shard_error "index zero" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=0 LEAN_CHECK_SHARD_COUNT=3
assert_shard_error "index exceeds count" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=4 LEAN_CHECK_SHARD_COUNT=3
assert_shard_error "count zero" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=1 LEAN_CHECK_SHARD_COUNT=0
assert_shard_error "negative index" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=-1 LEAN_CHECK_SHARD_COUNT=3
assert_shard_error "non-numeric index" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=abc LEAN_CHECK_SHARD_COUNT=3
assert_shard_error "non-numeric count" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SHARD_INDEX=1 LEAN_CHECK_SHARD_COUNT=abc

# Verify real CompilerCoreSemaTests dry-run sharding (1/3 + 2/3 + 3/3 == unsharded)
python3 - "$script_dir/check_lean.sh" <<'PY'
import os
import re
import subprocess
import sys

check_lean = sys.argv[1]

def run_dry(shard_index=None, shard_count=None):
    env = os.environ.copy()
    env["LEANCHECK_DRY_RUN"] = "1"
    env["LEAN_CHECK_MODULES"] = "CompilerCoreSemaTests"
    env["LEAN_CHECK_SCOPE"] = "ffi"
    env.pop("LEAN_CHECK_SHARD_INDEX", None)
    env.pop("LEAN_CHECK_SHARD_COUNT", None)
    if shard_index is not None:
        env["LEAN_CHECK_SHARD_INDEX"] = str(shard_index)
        env["LEAN_CHECK_SHARD_COUNT"] = str(shard_count)
    out = subprocess.check_output(
        ["bash", check_lean, "--skip-build"],
        env=env,
        text=True,
    )
    checks = []
    filters = []
    for line in out.splitlines():
        m_checks = re.match(r'^group checks=\[(.*)\]$', line)
        if m_checks and m_checks.group(1):
            checks.extend(item.strip() for item in m_checks.group(1).split(", "))
        m_filter = re.match(r'^\s*filter=(.*)$', line)
        if m_filter and m_filter.group(1):
            filters.extend(re.split(r'\|(?=\^)', m_filter.group(1)))
    return out, checks, filters

unsharded_out, all_checks, all_filters = run_dry()
assert len(all_checks) >= 3, f"expected at least 3 Sema checks, got {len(all_checks)}"
assert len(all_checks) == len(all_filters), "checks and filters count mismatch"

one_of_one_out, _, _ = run_dry(1, 1)
assert one_of_one_out == unsharded_out, "shard 1/1 dry-run output must match unsharded"

combined_checks = []
combined_filters = []
shard_sizes = []
for idx in (1, 2, 3):
    _, shard_checks, shard_filters = run_dry(idx, 3)
    assert shard_checks, f"shard {idx}/3 unexpectedly empty"
    assert len(shard_checks) == len(shard_filters), f"shard {idx}/3 count mismatch"
    shard_sizes.append(len(shard_filters))
    combined_checks.extend(shard_checks)
    combined_filters.extend(shard_filters)

assert max(shard_sizes) - min(shard_sizes) <= 1, f"uneven shard sizes: {shard_sizes}"
assert len(combined_filters) == len(set(combined_filters)), "duplicate filters across shards"
assert sorted(combined_checks) == sorted(all_checks), "check names mismatch across shards"
assert sorted(combined_filters) == sorted(all_filters), "filters mismatch across shards"
PY

echo 'Lean check registration tests passed.'
