#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/Sources/LeanParser" "$tmp/Tests/Formal" "$tmp/lean/bin"
printf 'ffi\t^CompilerCoreTests\\.Fixture/\toracle=Fixture.lean:FIXTURE_ORACLE\n' > "$tmp/manifest.tsv"
cat > "$tmp/Tests/Formal/Fixture.lean" <<'LEAN'
/-
import ParserProofs.NotAnActualImport
/- nested comment -/
-/
import Lean
import ParserProofs.Fixture
import BackendProofs.Fixture
import SemaProofs.Fixture
import KIRProofs.Fixture
LEAN
printf 'import ParserProofs.Unselected\n' > "$tmp/Tests/Formal/Unselected.lean"
cat > "$tmp/lean/bin/lean" <<'STUB'
#!/bin/bash
[[ "$*" == '--print-prefix' ]] || exit 2
echo "$LEAN_FIXTURE_ROOT/lean"
STUB
cat > "$tmp/lean/bin/lake" <<'STUB'
#!/bin/bash
case "$1" in
  build)
    expected='build ParserProofs.Fixture BackendProofs.Fixture SemaProofs.Fixture KIRProofs.Fixture'
    if [[ "$*" != "$expected" ]]; then
      echo "unexpected oracle build inputs: $*" >&2
      exit 3
    fi;;
  env)
    [[ "$4" == '../../Tests/Formal/Fixture.lean' ]] || exit 4
    echo '[42]';;
  *) exit 2;;
esac
STUB
cat > "$tmp/Scripts/build_lean.sh" <<'STUB'
#!/bin/bash
[[ "$*" == '--generate-enum-codes' ]]
STUB
cat > "$tmp/Scripts/swift_test.sh" <<'STUB'
#!/bin/bash
[[ "$(cat "$FIXTURE_ORACLE")" == '[42]' ]] || exit 5
echo 'oracle fixture is exact'
STUB
chmod +x "$tmp/lean/bin/"*
export LEAN="$tmp/lean/bin/lean" LEAN_FIXTURE_ROOT="$tmp" LEAN_CHECK_REPO_ROOT="$tmp"
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv" LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=CompilerCoreTests
export SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_WRITE_ORACLES LEAN_CHECK_READ_ORACLES LEAN_CHECK_SKIP_ENUM_GEN LEANCHECK_DRY_RUN \
  LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEAN_CHECK_VERIFY_DISCOVERY KSWIFTK_CI_TEST_SOURCES_JSON
bash "$script_dir/check_lean.sh" --skip-build || exit 1
echo 'PASS: actual local oracle imports in header order'
