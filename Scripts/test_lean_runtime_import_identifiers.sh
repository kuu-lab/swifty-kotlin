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
# A long contiguous unquoted identifier should be read in one anchored run,
# while quoted segments and punctuation retain the original lexer behavior.
name = "ParserProofs." + ("a" * 50000) + "℘'!?«Q.R».β_2"
header = "import " + name + "\nimport ParserProofs.Other\ndef f := 0"
text = ObservedText(header)
with patch("builtins.open", return_value=Reader(header)):
    assert parse_header_imports("fixture.lean") == [name, "ParserProofs.Other"]
assert text.reads < 200, text.reads

import re
from lean_bindings.RuntimeModules import HEADER_IDENTIFIER, RuntimeImportError
assert not HEADER_IDENTIFIER.flags & (re.ASCII | re.IGNORECASE)
for ch in ("a", "9", "_", "'", ".", "!", "?", "é", "β", "Ⅷ", "℘", "ℏ",
           "\u20ff", "\u2150", "\u0301", "🚋", "«", "»", "\n", "\u2028"):
    expected = ch.isalnum() or ch in "_.'!?" or 0x2100 <= ord(ch) <= 0x214f
    assert bool(HEADER_IDENTIFIER.fullmatch(ch)) == expected, repr(ch)
header = "import ParserProofs.abc«unterminated"
text = ObservedText(header)
with patch("builtins.open", return_value=Reader(header)):
    try:
        parse_header_imports("fixture.lean")
    except RuntimeImportError as error:
        assert str(error) == "fixture.lean: unterminated quoted import identifier"
    else:
        raise AssertionError("unterminated quoted segment accepted")
PYTEST
echo 'Lean import identifier continuation preserved'
