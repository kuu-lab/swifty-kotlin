#!/usr/bin/env bash
# swiftbuild only produces per-target test bundles, unlike native SwiftPM.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts"
cat > "$tmp/Scripts/swift_test.sh" <<'TEST'
#!/usr/bin/env bash
set -euo pipefail
product="${SWIFT_TEST_PRODUCT:-}"
printf '%s:%s\n' "$product" "$*" >> "$TRACE"
if [[ "$*" == '--skip-build --list-tests' ]]; then
    case "$product" in
        FirstTests) echo 'FirstTests.First/works()'; echo 'FirstTests.First/other()';;
        SecondTests) [[ "${MISSING_SECOND:-0}" == 1 ]] || echo 'SecondTests.Second/works()';;
        *) echo 'No all-in-one test bundle' >&2; exit 1 ;;
    esac
elif [[ "$*" == --skip-build\ --filter\ * ]]; then
    [[ "$product" == FirstTests || "$product" == SecondTests ]]
else
    exit 99
fi
TEST
printf 'ffi\t^FirstTests\\.First/works\nffi\t^FirstTests\\.First/other\nffi\t^SecondTests\\.Second/works\n' > "$tmp/manifest.tsv"
export LEAN_CHECK_REPO_ROOT="$tmp" LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv"
export LEAN_CHECK_SCOPE=ffi LEAN_CHECK_VERIFY_DISCOVERY=1 SWIFT_BUILD_SYSTEM=swiftbuild TRACE="$tmp/trace"
unset SWIFT_TEST_PRODUCT LEAN_CHECK_MODULES LEAN_CHECK_READ_ORACLES LEAN_CHECK_WRITE_ORACLES
unset KSWIFTK_CI_TEST_SOURCES_JSON LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEANCHECK_DRY_RUN
run() { bash "$script_dir/check_lean.sh" --skip-build; }
run > "$tmp/out" 2>&1 || { cat "$tmp/out" >&2; exit 1; }
[[ "$(grep -c '^FirstTests:--skip-build --list-tests$' "$TRACE")" == 1 ]]
[[ "$(grep -c '^SecondTests:--skip-build --list-tests$' "$TRACE")" == 1 ]]
[[ "$(grep -c -- '--filter' "$TRACE")" == 2 ]]
: > "$TRACE"
export MISSING_SECOND=1
if run > "$tmp/out" 2>&1; then
    echo 'missing second target accepted' >&2
    exit 1
fi
grep -F '^SecondTests\.Second/works' "$tmp/out"
[[ "$(wc -l < "$TRACE" | tr -d ' ')" == 2 ]]
echo 'Lean discovery covers each swiftbuild test product.'
