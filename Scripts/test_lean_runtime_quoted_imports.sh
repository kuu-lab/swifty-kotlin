#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/lean-runtime-quoted.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT
mkdir -p "$TMP_DIR/ParserProofs"
cat > "$TMP_DIR/lakefile.toml" <<'TOML'
name = "quoted"
[[lean_lib]]
name = "ParserRuntime"
globs = ["ParserProofs.Root"]
[[lean_lib]]
name = "ParserProofs"
globs = ["ParserProofs.+"]
TOML
printf 'def quotedValue : Nat := 42\n' >"$TMP_DIR/ParserProofs/if.lean"
printf 'def dottedValue : Nat := 43\n' >"$TMP_DIR/ParserProofs/A.B.lean"
printf 'import «ParserProofs».«if»\nimport ParserProofs.«A.B»\n#eval quotedValue + dottedValue\n' >"$TMP_DIR/ParserProofs/Root.lean"
python3 -B "$ROOT/Scripts/lean_bindings/RuntimeModules.py" --source-dir "$TMP_DIR" --format paths >"$TMP_DIR/actual"
printf '%s\n' "$TMP_DIR/ParserProofs/A.B.lean" "$TMP_DIR/ParserProofs/Root.lean" "$TMP_DIR/ParserProofs/if.lean" >"$TMP_DIR/expected"
diff -u "$TMP_DIR/expected" "$TMP_DIR/actual"
python3 -B "$ROOT/Scripts/lean_bindings/RuntimeModules.py" --source-dir "$TMP_DIR" --format modules >"$TMP_DIR/modules"
printf '%s\n' 'ParserProofs.«A.B»' 'ParserProofs.Root' 'ParserProofs.if' >"$TMP_DIR/expected"
diff -u "$TMP_DIR/expected" "$TMP_DIR/modules"
# Quote delimiters are not part of the package identity.
printf 'import «Mathlib».Data\n' >"$TMP_DIR/ParserProofs/Root.lean"
if python3 -B "$ROOT/Scripts/lean_bindings/RuntimeModules.py" --source-dir "$TMP_DIR" >"$TMP_DIR/bad" 2>"$TMP_DIR/error"; then
    echo "FAIL: quoted proof-only package was accepted" >&2
    exit 1
fi
grep -q 'Mathlib is proof-only' "$TMP_DIR/error"
echo "PASS: Lean quoted runtime imports"
