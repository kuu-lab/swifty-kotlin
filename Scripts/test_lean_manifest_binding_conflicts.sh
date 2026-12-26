#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv" LEANCHECK_DRY_RUN=1 LEAN_CHECK_SCOPE=all
export SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_MODULES LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT
check() { bash "$script_dir/check_lean.sh" --skip-build; }
row() { printf 'ffi\t^CompilerCoreTests\\.Fixture/\t%s\t%s\n' "$1" "$2" > "$tmp/manifest.tsv"; }
# A single check cannot consume two distinct values through the same variable.
reject() {
  row "$1" "$2"
  if check > "$tmp/out" 2> "$tmp/error"; then
    cat "$tmp/out" >&2
    echo "FAIL: conflicting variable assignments were accepted" >&2
    exit 1
  fi
  grep -Fq "conflicting assignments for environment variable 'FIXTURE'" "$tmp/error" || exit 1
  [[ ! -s "$tmp/out" ]] || exit 1
}
reject 'oracle=A.lean:FIXTURE' 'oracle=B.lean:FIXTURE'
reject 'env=FIXTURE=one' 'env=FIXTURE=two'
reject 'env=FIXTURE=one' 'oracle=A.lean:FIXTURE'
reject 'oracle=A.lean:FIXTURE' 'env=FIXTURE=one'

# Identical bindings remain accepted; different checks may use different values.
row 'oracle=A.lean:FIXTURE' 'oracle=A.lean:FIXTURE'
check > "$tmp/out" || exit 1
grep -Fq 'FIXTURE=<oracle:A.lean>' "$tmp/out" || exit 1
row 'env=FIXTURE=one' 'env=FIXTURE=one'
check > "$tmp/out" || exit 1
grep -Fq 'FIXTURE=one' "$tmp/out" || exit 1
printf 'ffi\t^CompilerCoreTests\\.First/\toracle=A.lean:FIXTURE\nffi\t^CompilerCoreTests\\.Second/\toracle=B.lean:FIXTURE\n' > "$tmp/manifest.tsv"
check > "$tmp/out" || exit 1
[[ "$(grep -c '^group count=1 ' "$tmp/out")" == 2 ]] || exit 1
grep -Fq 'FIXTURE=<oracle:A.lean>' "$tmp/out" || exit 1
grep -Fq 'FIXTURE=<oracle:B.lean>' "$tmp/out" || exit 1
echo 'PASS: conflicting within-row assignments rejected; compatible groups retained'
