#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESCRIBE_LEAN="$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
RUNTIME_DIR="$REPO_ROOT/Sources/LeanParser/ParserProofs/Runtime"

if grep -qE '^(import ParserProofs\.|#describe )' "$DESCRIBE_LEAN"; then
  echo "FAIL: Scripts/lean_bindings/Describe.lean must not list individual modules or #describe entries; annotate Sources/LeanParser/ParserProofs/Runtime modules with '-- @describe word [ParserProofs.Runtime.<Module>.<function>]' or '-- @describe scalar [ParserProofs.Runtime.<Module>.<function>]'." >&2
  exit 1
fi

count=$(python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$RUNTIME_DIR" --count)
echo "PASS: validated $count Lean binding directives"

# Exercise the discovery contract separately from the current repository data.
fixture=$(mktemp -d "${TMPDIR:-/tmp}/lean-discovery.XXXXXX")
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/runtime"
cat > "$fixture/runtime/Alpha.lean" <<'EOF'
namespace ParserProofs.Runtime.Alpha
-- @describe word
 -- @describe invalid
-- @describe scalar ParserProofs.Runtime.Other.explicit
EOF
printf '%s\n' '-- @describe word ParserProofs.Runtime.Zeta.run' > "$fixture/runtime/Zeta.lean"
printf '%s\n' '-- @describe invalid' > "$fixture/runtime/TypedDispatch0.lean"
printf '%s\n' '-- @describe invalid' > "$fixture/runtime/TypedScalar.lean"
ln -s TypedScalar.lean "$fixture/runtime/Linked.lean"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" \
    --modules-output "$fixture/modules" --describes-output "$fixture/describes"
printf '%s\n' ParserProofs.Runtime.Alpha ParserProofs.Runtime.Zeta > "$fixture/expected-modules"
printf '%s\n' '#describe word ParserProofs.Runtime.Alpha.run' \
    '#describe scalar ParserProofs.Runtime.Other.explicit' '#describe word ParserProofs.Runtime.Zeta.run' > "$fixture/expected-describes"
cmp "$fixture/expected-modules" "$fixture/modules"
cmp "$fixture/expected-describes" "$fixture/describes"
reject() {
    local name=$1 directive=$2
    printf '%s\n' "$directive" > "$fixture/runtime/$name.lean"
    if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count > /dev/null 2>&1; then
        echo "FAIL: accepted invalid directive '$directive' in $name.lean" >&2
        exit 1
    fi
    rm "$fixture/runtime/$name.lean"
}
reject InvalidABI '-- @describe bogus ParserProofs.Runtime.Other.run'
reject Extra '-- @describe word ParserProofs.Runtime.Other.run extra'
reject MissingNamespace '-- @describe scalar'
reject Unqualified '-- @describe word run'
reject 'Invalid-Name' '-- @describe word ParserProofs.Runtime.Other.run'
reject '' '-- @describe word ParserProofs.Runtime.Other.run'
# The same operation would elaborate to the same schema and collide in
# Generate.py, so reject it before invoking Lake or Lean.
cp "$fixture/runtime/Alpha.lean" "$fixture/Alpha.backup"
printf '%s\n' '-- @describe word ParserProofs.Runtime.Alpha.run' >> "$fixture/runtime/Alpha.lean"
if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count > "$fixture/duplicate.out" 2>"$fixture/duplicate.err"; then
    echo 'FAIL: accepted duplicate directive in the same module' >&2
    exit 1
fi
grep -Fq 'Duplicate -- @describe word ParserProofs.Runtime.Alpha.run' "$fixture/duplicate.err"
mv "$fixture/Alpha.backup" "$fixture/runtime/Alpha.lean"
reject DuplicateAcrossFiles '-- @describe word ParserProofs.Runtime.Alpha.run'
# Different ABI keys have separate operation identities; discovery does
# not impose new type/ABI restrictions beyond its existing contract.
printf '%s\n' '-- @describe scalar ParserProofs.Runtime.Alpha.run' > "$fixture/runtime/OtherABI.lean"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/runtime" --count | grep -qx 4
rm "$fixture/runtime/OtherABI.lean"
mkdir "$fixture/empty"
if python3 -B "$REPO_ROOT/Scripts/lean_bindings/Discover.py" --runtime-dir "$fixture/empty" --count > /dev/null 2>&1; then
    echo 'FAIL: accepted empty runtime directory' >&2
    exit 1
fi
echo 'PASS: binding discovery ordering and invalid-directive checks'
