#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/runtime"
cat > "$tmp/runtime/Alpha.lean" <<'LEAN'
/-
-- @describe scalar ParserProofs.Runtime.Alpha.ghost
/- nested
-- @describe invalid
-/
-/
namespace ParserProofs.Runtime.Alpha
def note := r#"
-- @describe bogus
"#
-- @describe word
def run : UInt64 := 0
end ParserProofs.Runtime.Alpha
LEAN
python3 -B "$script_dir/lean_bindings/Discover.py" --runtime-dir "$tmp/runtime" \
  --modules-output "$tmp/modules" --describes-output "$tmp/describes"
printf '%s\n' ParserProofs.Runtime.Alpha > "$tmp/expected-modules"
printf '%s\n' '#describe word ParserProofs.Runtime.Alpha.run' > "$tmp/expected-describes"
cmp "$tmp/expected-modules" "$tmp/modules"
cmp "$tmp/expected-describes" "$tmp/describes"
# A namespace mentioned exclusively in a block comment must not validate an
# implicit directive.
cat > "$tmp/runtime/Fake.lean" <<'LEAN'
/-
namespace ParserProofs.Runtime.Fake
-/
-- @describe scalar
LEAN
if python3 -B "$script_dir/lean_bindings/Discover.py" --runtime-dir "$tmp/runtime" >"$tmp/out" 2>&1; then
    echo 'comment-only namespace accepted' >&2
    exit 1
fi
grep -F 'requires a fully qualified function' "$tmp/out"
echo 'Lean binding discovery ignores inactive directive and namespace lines'
