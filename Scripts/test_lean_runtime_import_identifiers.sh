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
# Long comment contents must not cause one Python-level probe per character.
python3 -B - "$script_dir" <<'PYTEST'
import io
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
from lean_bindings.RuntimeModules import parse_header_imports


class ObservedText(str):
    reads = 0

    def __getitem__(self, key):
        if isinstance(key, int):
            self.reads += 1
        return super().__getitem__(key)


body = "π🚋 / - x " * 10000
visible = "import ParserProofs.Real" + chr(10) + "def f := 0"
for header, expected in (
    ("/-" + body + "/- nested -/ -/" + visible, ["ParserProofs.Real"]),
    ("/-" + body + "-//- adjacent -/" + visible, ["ParserProofs.Real"]),
    ("/-" + body + "-/" + visible, ["ParserProofs.Real"]),
    ("/-" + body + "/-/" + visible, []),
    ("/-" + body + visible, []),
):
    text = ObservedText(header)

    class Reader(io.StringIO):
        def read(self):
            return text

    with patch("builtins.open", return_value=Reader(header)):
        assert parse_header_imports("fixture.lean") == expected
    assert text.reads < 200, text.reads
PYTEST
echo 'Lean import identifier continuation preserved'
