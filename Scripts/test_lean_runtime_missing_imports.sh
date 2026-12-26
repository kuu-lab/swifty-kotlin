#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
source="$tmp/lean"
mkdir -p "$source/ParserProofs/Runtime" "$source/BackendProofs" "$source/SemaProofs" "$source/KIRProofs"
cat > "$source/lakefile.toml" <<'TOML'
[[lean_lib]]
name = "ParserRuntime"
globs = ["ParserProofs.Runtime.+"]
TOML
tool="$root/Scripts/lean_bindings/RuntimeModules.py"
for domain in ParserProofs BackendProofs SemaProofs KIRProofs; do
  printf 'def %sFixture : Nat := 1\n' "$domain" > "$source/$domain/Fixture.lean"
done
cat > "$source/ParserProofs/Runtime/Run.lean" <<'LEAN'
import Init
import ParserProofs.Fixture
import BackendProofs.Fixture
import SemaProofs.Fixture
import KIRProofs.Fixture
import ParserProofs.GeneratedEnumCodes
LEAN
discover() { python3 -B "$tool" --source-dir "$source" --format modules "$@"; }
# A source fingerprint intentionally excludes generated bindings before their production.
discover --exclude-generated > "$tmp/list" || exit 1
printf '%s\n' BackendProofs.Fixture KIRProofs.Fixture ParserProofs.Fixture \
  ParserProofs.Runtime.Run SemaProofs.Fixture > "$tmp/expected"
cmp "$tmp/expected" "$tmp/list" || exit 1
for domain in ParserProofs BackendProofs SemaProofs KIRProofs; do
  mv "$source/$domain/Fixture.lean" "$source/$domain/Fixture.save"
  if discover --exclude-generated > "$tmp/out" 2> "$tmp/error"; then
    echo "FAIL: missing local $domain import was silently omitted" >&2
    exit 1
  fi
  [[ ! -s "$tmp/out" ]] || exit 1
  grep -Fq "missing local Lean module $domain/Fixture.lean" "$tmp/error" || exit 1
  mv "$source/$domain/Fixture.save" "$source/$domain/Fixture.lean"
done
# Non-fingerprint runtime discovery needs the generated module to be present.
if discover > "$tmp/out" 2> "$tmp/error"; then
  echo "FAIL: non-excluded missing generated module was silently omitted" >&2
  exit 1
fi
[[ ! -s "$tmp/out" ]] || exit 1
grep -Fq 'missing local Lean module ParserProofs/GeneratedEnumCodes.lean' "$tmp/error" || exit 1
touch "$source/ParserProofs/GeneratedEnumCodes.lean"
discover > "$tmp/list" || exit 1
grep -Fxq ParserProofs.GeneratedEnumCodes "$tmp/list" || exit 1
echo 'PASS: existing local imports, missing local imports and generated-source exclusion'
