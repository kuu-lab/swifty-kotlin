#!/usr/bin/env bash
# Comments in multiline Lake arrays are not runtime roots.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/ParserProofs"
printf 'def one : Nat := 1\n' > "$tmp/ParserProofs/One.lean"
printf 'def two : Nat := 2\n' > "$tmp/ParserProofs/Two.lean"
printf 'def proof : Nat := 3\n' > "$tmp/ParserProofs/ProofOnly.lean"
for key in roots globs; do
    cat > "$tmp/lakefile.toml" <<EOF
name = "fixture"
[[lean_lib]]
name = "ParserRuntime"
$key = [
  "ParserProofs.One", # active root
  # "ParserProofs.ProofOnly",
  # ] this bracket is commented out
  "ParserProofs.Two",
]
EOF
    python3 "$script_dir/lean_bindings/RuntimeModules.py" --source-dir "$tmp" --format modules > "$tmp/actual"
    printf 'ParserProofs.One\nParserProofs.Two\n' > "$tmp/expected"
    diff -u "$tmp/expected" "$tmp/actual"
done
echo 'Multiline Lake array comments preserved'
