#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/oracles"
git -C "$tmp" init -q
git -C "$tmp" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture
git -C "$tmp" rev-parse HEAD > "$tmp/oracles/commit"

printf 'ffi\t^CompilerCoreTests\\.Fixture/\toracle=Fixture.lean:KSWIFTK_FIXTURE_ORACLE\n' > "$tmp/manifest.tsv"
cat > "$tmp/Scripts/swift_test.sh" <<'TEST'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == '--skip-build --filter ^CompilerCoreTests\.Fixture/' ]]
[[ "$(cat "$KSWIFTK_FIXTURE_ORACLE")" == '[42]' ]]
TEST

export LEAN=/does/not/exist
export LEAN_CHECK_REPO_ROOT="$tmp"
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv"
export LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=CompilerCoreTests
export LEAN_CHECK_READ_ORACLES="$tmp/oracles"
unset LEAN_CHECK_WRITE_ORACLES LEANCHECK_DRY_RUN
check() { bash "$script_dir/check_lean.sh" --skip-build; }
reject() {
    if check > "$tmp/error" 2>&1; then
        echo "Expected check_lean to reject the oracle artifact" >&2
        exit 1
    fi
    grep -F "$1" "$tmp/error"
}

reject 'missing or empty Lean oracle'
printf '[42]\n' > "$tmp/oracles/Fixture.json"
check
printf 'wrong-head\n' > "$tmp/oracles/commit"
reject 'Lean oracle artifact does not match checkout HEAD'
