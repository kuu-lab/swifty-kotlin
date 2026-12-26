#!/usr/bin/env bash
# Explicit invalid module/scope selections must not silently pass.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/Scripts"
cat > "$tmp/Scripts/swift_test.sh" <<'RUN'
#!/usr/bin/env bash
echo run >> "$TRACE"
RUN
printf 'ffi\t^SmokeTests\\.Smoke/\nsema\t^DomainTests\\.Domain/\n' > "$tmp/manifest.tsv"
export LEAN_CHECK_REPO_ROOT="$tmp" LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv"
export TRACE="$tmp/trace" SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_VERIFY_DISCOVERY LEAN_CHECK_READ_ORACLES LEAN_CHECK_WRITE_ORACLES KSWIFTK_CI_TEST_SOURCES_JSON LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEANCHECK_DRY_RUN
check() { bash "$script_dir/check_lean.sh" --skip-build; }
reject() {
    : > "$TRACE"
    rc=0
    check > "$tmp/out" 2> "$tmp/err" || rc=$?
    [[ "$rc" == 2 && ! -s "$TRACE" ]]
    grep -F "$1" "$tmp/err"
}
export LEAN_CHECK_SCOPE=all LEAN_CHECK_MODULES=TypoTests
reject 'unknown Lean check modules: TypoTests'
export LEAN_CHECK_MODULES=SmokeTests,TypoTests
reject 'unknown Lean check modules: TypoTests'
export LEAN_CHECK_MODULES=', ,'
reject 'must contain at least one module'
export LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=DomainTests
reject 'no Lean regression checks selected for scope ffi'
export LEANCHECK_DRY_RUN=1
reject 'no Lean regression checks selected for scope ffi'
unset LEANCHECK_DRY_RUN
export LEAN_CHECK_MODULES=SmokeTests
: > "$TRACE"
check
[[ "$(cat "$TRACE")" == run ]]
export LEAN_CHECK_SHARD_INDEX=2 LEAN_CHECK_SHARD_COUNT=2
: > "$TRACE"
check
[[ ! -s "$TRACE" ]]
echo 'Lean module selection validation passed'
