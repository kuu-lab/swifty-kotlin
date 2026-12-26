#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/Sources/LeanParser" "$tmp/Tests/Formal/left" \
  "$tmp/Tests/Formal/right" "$tmp/lean/bin"
git -C "$tmp" init -q
git -C "$tmp" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture

printf 'ffi\t^CompilerCoreTests\\.Fixture/\toracle=left/Same.lean:LEFT_ORACLE\toracle=right/Same.lean:RIGHT_ORACLE\toracle=Flat.lean:FLAT_ORACLE\n' > "$tmp/manifest.tsv"
for name in left/Same right/Same Flat; do
  printf 'import ParserProofs.Fixture\n' > "$tmp/Tests/Formal/$name.lean"
done
cat > "$tmp/lean/bin/lean" <<'STUB'
#!/bin/bash
set -euo pipefail
[[ "$*" == '--print-prefix' ]]
echo "$LEAN_FIXTURE_ROOT/lean"
STUB
cat > "$tmp/lean/bin/lake" <<'STUB'
#!/bin/bash
set -euo pipefail
case "$1" in
  build) [[ "$*" == 'build ParserProofs.Fixture' ]];;
  env)
    case "$4" in
      ../../Tests/Formal/left/Same.lean) echo '[11]';;
      ../../Tests/Formal/right/Same.lean) echo '[22]';;
      ../../Tests/Formal/Flat.lean) echo '[33]';;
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
set -euo pipefail
[[ "$(cat "$LEFT_ORACLE")" == '[11]' ]] || { echo "left oracle mismatch" >&2; exit 3; }
[[ "$(cat "$RIGHT_ORACLE")" == '[22]' ]] || { echo "right oracle mismatch" >&2; exit 3; }
[[ "$(cat "$FLAT_ORACLE")" == '[33]' ]] || { echo "flat oracle mismatch" >&2; exit 3; }
echo 'all three oracle values match'
STUB
chmod +x "$tmp/lean/bin/"*
export LEAN="$tmp/lean/bin/lean" LEAN_FIXTURE_ROOT="$tmp" LEAN_CHECK_REPO_ROOT="$tmp"
export LEAN_CHECKS_MANIFEST="$tmp/manifest.tsv" LEAN_CHECK_SCOPE=ffi LEAN_CHECK_MODULES=CompilerCoreTests
export SWIFT_BUILD_SYSTEM=native
unset LEAN_CHECK_WRITE_ORACLES LEAN_CHECK_READ_ORACLES LEAN_CHECK_SKIP_ENUM_GEN LEANCHECK_DRY_RUN \
  LEAN_CHECK_SHARD_INDEX LEAN_CHECK_SHARD_COUNT LEAN_CHECK_VERIFY_DISCOVERY KSWIFTK_CI_TEST_SOURCES_JSON
check() { bash "$script_dir/check_lean.sh" --skip-build; }

# Normal temporary generation and artifact round trip must preserve both names.
check || exit 1
LEAN_CHECK_WRITE_ORACLES="$tmp/artifact" check || exit 1
[[ "$(cat "$tmp/artifact/left/Same.json")" == '[11]' ]] || exit 1
[[ "$(cat "$tmp/artifact/right/Same.json")" == '[22]' ]] || exit 1
[[ "$(cat "$tmp/artifact/Flat.json")" == '[33]' ]] || exit 1
[[ "$(cat "$tmp/artifact/commit")" == "$(git -C "$tmp" rev-parse HEAD)" ]] || exit 1
LEAN_CHECK_READ_ORACLES="$tmp/artifact" check || exit 1
# Existing flat filename and HEAD contract remain intact.
rm "$tmp/artifact/left/Same.json"
if LEAN_CHECK_READ_ORACLES="$tmp/artifact" check > "$tmp/error" 2>&1; then
  echo "FAIL: missing nested oracle must be rejected" >&2
  exit 1
fi
grep -Fq 'missing or empty Lean oracle' "$tmp/error" || exit 1
printf 'ffi\t^CompilerCoreTests\\.Fixture/\toracle=../Invalid.lean:INVALID_ORACLE\n' > "$tmp/manifest.tsv"
if LEANCHECK_DRY_RUN=1 check > "$tmp/error" 2>&1; then
  echo "FAIL: invalid relative oracle path must be rejected" >&2
  exit 1
fi
grep -Fq 'invalid relative Lean oracle path' "$tmp/error" || exit 1
echo 'PASS: distinct relative oracle paths, artifact round-trip and invalid path rejection'
