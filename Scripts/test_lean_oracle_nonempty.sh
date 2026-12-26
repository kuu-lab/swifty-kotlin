#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/Sources/LeanParser" "$tmp/Tests/Formal" "$tmp/lean/bin"
git -C "$tmp" init -q
git -C "$tmp" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture
printf 'ffi\t^CompilerCoreTests\\.Fixture/\toracle=Fixture.lean:FIXTURE_ORACLE\n' > "$tmp/manifest.tsv"
printf 'import ParserProofs.Fixture\n' > "$tmp/Tests/Formal/Fixture.lean"
cat > "$tmp/lean/bin/lean" <<'STUB'
#!/bin/bash
[[ "$*" == '--print-prefix' ]] || exit 2
echo "$LEAN_FIXTURE_ROOT/lean"
STUB
cat > "$tmp/lean/bin/lake" <<'STUB'
#!/bin/bash
case "$1" in
  build) [[ "$*" == 'build ParserProofs.Fixture' ]] || exit 2;;
  env)
    case "$ORACLE_FIXTURE" in
      empty) :;;
      whitespace) printf ' \n\t\n';;
      text) printf 'Passed 42 vectors\n';;
      *) exit 2;;
    esac;;
  *) exit 2;;
esac
STUB
cat > "$tmp/Scripts/build_lean.sh" <<'STUB'
#!/bin/bash
[[ "$*" == '--generate-enum-codes' ]]
STUB
cat > "$tmp/Scripts/swift_test.sh" <<'STUB'
#!/bin/bash
touch "$LEAN_FIXTURE_ROOT/consumer"
[[ -f "$FIXTURE_ORACLE" ]] || exit 3
STUB
chmod +x "$tmp/lean/bin/"*
export LEAN="$tmp/lean/bin/lean" LEAN_FIXTURE_ROOT="$tmp" LEAN_CHECK_REPO_ROOT="$tmp"
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv" LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=CompilerCoreTests
export SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_WRITE_ORACLES LEAN_CHECK_READ_ORACLES LEAN_CHECK_SKIP_ENUM_GEN LEANCHECK_DRY_RUN \
  LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEAN_CHECK_VERIFY_DISCOVERY KSWIFTK_CI_TEST_SOURCES_JSON
check() { bash "$script_dir/check_lean.sh" --skip-build; }
reject_generation() {
  local mode="$1"
  rm -f "$tmp/consumer"
  if ORACLE_FIXTURE="$mode" check > "$tmp/error" 2>&1; then
    echo "FAIL: $mode oracle generation accepted" >&2
    exit 1
  fi
  grep -Fq 'missing or empty Lean oracle' "$tmp/error" || exit 1
  [[ ! -e "$tmp/consumer" ]] || exit 1
  if ORACLE_FIXTURE="$mode" LEAN_CHECK_WRITE_ORACLES="$tmp/artifact-$mode" check > "$tmp/error" 2>&1; then
    echo "FAIL: $mode oracle artifact declared complete" >&2
    exit 1
  fi
  grep -Fq 'missing or empty Lean oracle' "$tmp/error" || exit 1
  [[ ! -e "$tmp/artifact-$mode/commit" ]] || exit 1
}
reject_generation empty
reject_generation whitespace
# Valid non-JSON text remains accepted and its bytes preserved.
ORACLE_FIXTURE=text check || exit 1
ORACLE_FIXTURE=text LEAN_CHECK_WRITE_ORACLES="$tmp/artifact" check || exit 1
printf 'Passed 42 vectors\n' > "$tmp/expected"
cmp "$tmp/expected" "$tmp/artifact/Fixture.json" || exit 1
ORACLE_FIXTURE=text LEAN_CHECK_READ_ORACLES="$tmp/artifact" check || exit 1
rm -f "$tmp/consumer"
printf ' \n\t\n' > "$tmp/artifact/Fixture.json"
if ORACLE_FIXTURE=text LEAN_CHECK_READ_ORACLES="$tmp/artifact" check > "$tmp/error" 2>&1; then
  echo 'FAIL: whitespace-only existing oracle artifact accepted' >&2
  exit 1
fi
grep -Fq 'missing or empty Lean oracle' "$tmp/error" || exit 1
[[ ! -e "$tmp/consumer" ]] || exit 1
echo 'PASS: empty and whitespace-only oracle outputs rejected; plain text preserved'
