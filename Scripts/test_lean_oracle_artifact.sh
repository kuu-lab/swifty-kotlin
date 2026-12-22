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
[[ $* == '--skip-build --filter ^CompilerCoreTests\.Fixture/' || $* == '--filter ^CompilerCoreTests\.Fixture/' ]]
[[ "$(cat "$KSWIFTK_FIXTURE_ORACLE")" == '[42]' ]]
printf 'swift fixture stdout\n'
exit "${LEAN_FIXTURE_TEST_EXIT:-0}"
TEST

export LEAN=/does/not/exist
export LEAN_CHECK_REPO_ROOT="$tmp"
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv"
export LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=CompilerCoreTests
export LEAN_CHECK_READ_ORACLES="$tmp/oracles"
# The fake test launcher is independent of the host Swift build system.
export SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_WRITE_ORACLES LEANCHECK_DRY_RUN LEAN_CHECK_SKIP_ENUM_GEN LEAN_FIXTURE_TEST_EXIT
unset KSWIFTK_CI_TEST_SOURCES_JSON LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT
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

# Exercise both normal and artifact-write generation with fake tools. The fake
# Lean install guarantees no actual compiler or Swift build is involved.
unset LEAN_CHECK_READ_ORACLES
mkdir -p "$tmp/Sources/LeanParser" "$tmp/Tests/Formal" "$tmp/lean/bin"
printf 'import ParserProofs.Selected\nimport ParserProofs.Shared\n' > "$tmp/Tests/Formal/Fixture.lean"
printf 'import ParserProofs.Unselected\n' > "$tmp/Tests/Formal/Unselected.lean"
printf 'import ParserProofs.OtherModule\n' > "$tmp/Tests/Formal/OtherModule.lean"
printf 'sema\t^CompilerCoreTests\\.Unselected/\toracle=Unselected.lean:KSWIFTK_UNUSED_ORACLE\n' >> "$tmp/manifest.tsv"
printf 'ffi\t^CompilerCoreSemaTests\\.Other/\toracle=OtherModule.lean:KSWIFTK_OTHER_ORACLE\n' >> "$tmp/manifest.tsv"
cat > "$tmp/lean/bin/lean" <<'LEAN'
#!/usr/bin/env bash
set -euo pipefail
[[ $* == '--print-prefix' ]]
printf '%s\n' "$LEAN_FIXTURE_ROOT/lean"
LEAN
cat > "$tmp/lean/bin/lake" <<'LAKE'
#!/usr/bin/env bash
set -euo pipefail
case "$1" in
    build)
        [[ $* == 'build ParserProofs.Selected ParserProofs.Shared' ]]
        printf 'selected modules\n' >> "$LEAN_FIXTURE_ROOT/trace"
        ;;
    env)
        [[ $# == 4 && $2 == "$LEAN" && $3 == '--run' && $4 == '../../Tests/Formal/Fixture.lean' ]]
        printf 'selected oracle\n' >> "$LEAN_FIXTURE_ROOT/trace"
        printf '[42]\n'
        ;;
    *) exit 1 ;;
esac
LAKE
cat > "$tmp/Scripts/build_lean.sh" <<'BUILD'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    --generate-enum-codes) printf 'enum codes\n' >> "$LEAN_FIXTURE_ROOT/trace" ;;
    '') printf 'full build\n' >> "$LEAN_FIXTURE_ROOT/trace" ;;
    *) exit 1 ;;
esac
BUILD
chmod +x "$tmp/lean/bin/lean" "$tmp/lean/bin/lake"
export LEAN="$tmp/lean/bin/lean" LEAN_FIXTURE_ROOT="$tmp"

check_trace() {
    local expected="$1"
    [[ "$(cat "$tmp/trace")" == "$expected" ]]
}

# Default skip-build mode still generates enum codes and only builds selected
# import modules. Timing lines must remain on stderr and preserve PASS/FAIL.
: > "$tmp/trace"
check > "$tmp/stdout" 2> "$tmp/stderr"
check_trace $'enum codes\nselected modules\nselected oracle'
[[ "$(cat "$tmp/stdout")" == 'swift fixture stdout' ]]
grep -E '^check_lean: PASS all \(1 checks\) elapsed=[0-9]+\.[0-9]{2}s$' "$tmp/stderr"

: > "$tmp/trace"
export LEAN_CHECK_SKIP_ENUM_GEN=1
check > "$tmp/stdout" 2> "$tmp/stderr"
check_trace $'selected modules\nselected oracle'

# The switch is limited to skip-build enum generation: full builds still run.
: > "$tmp/trace"
bash "$script_dir/check_lean.sh" > "$tmp/stdout" 2> "$tmp/stderr"
check_trace $'full build\nselected modules\nselected oracle'

# Artifact write mode uses the same selected import logic and respects the
# enum-code skip switch. Reuse must not invoke Lean again.
: > "$tmp/trace"
export LEAN_CHECK_WRITE_ORACLES="$tmp/written"
check
check_trace $'selected modules\nselected oracle'
[[ "$(cat "$tmp/written/Fixture.json")" == '[42]' ]]
[[ "$(cat "$tmp/written/commit")" == "$(git -C "$tmp" rev-parse HEAD)" ]]
[[ ! -e "$tmp/written/Unselected.json" && ! -e "$tmp/written/OtherModule.json" ]]
unset LEAN_CHECK_WRITE_ORACLES
export LEAN_CHECK_READ_ORACLES="$tmp/written"
: > "$tmp/trace"
export LEAN=/does/not/exist
check > "$tmp/stdout" 2> "$tmp/stderr"
[[ ! -s "$tmp/trace" ]]

# Report the failure elapsed time without masking the original test exit code.
export LEAN_FIXTURE_TEST_EXIT=17
rc=0
check > "$tmp/stdout" 2> "$tmp/stderr" || rc=$?
[[ $rc == 17 ]]
[[ "$(cat "$tmp/stdout")" == 'swift fixture stdout' ]]
grep -E '^check_lean: FAIL all \(1 checks\) elapsed=[0-9]+\.[0-9]{2}s$' "$tmp/stderr"
