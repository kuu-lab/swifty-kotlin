#!/usr/bin/env bash
# Lean permits apostrophes and letter-like symbols in module identifiers.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/ParserProofs/Runtime"
printf 'name = "fixture"\n[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["ParserProofs.Runtime.+"]\n' > "$tmp/lakefile.toml"
printf 'def helper : Nat := 1\n' > "$tmp/ParserProofs/Helper'.lean"
printf 'def helperUnicode : Nat := 3\n' > "$tmp/ParserProofs/Helper℘.lean"
# The ordinary prefix is a distinct module and must not be mistaken for either.
printf 'def unrelated : Nat := 0\n' > "$tmp/ParserProofs/Helper.lean"
printf "import ParserProofs.Helper'\nimport ParserProofs.Helper℘\ndef run : Nat := helper + helperUnicode\n" > "$tmp/ParserProofs/Runtime/Run.lean"
python3 "$script_dir/lean_bindings/RuntimeModules.py" --source-dir "$tmp" --format modules | LC_ALL=C sort > "$tmp/actual"
printf "ParserProofs.Helper'\nParserProofs.Helper℘\nParserProofs.Runtime.Run\n" | LC_ALL=C sort > "$tmp/expected"
diff -u "$tmp/expected" "$tmp/actual"
echo 'Lean import identifier continuation preserved'
