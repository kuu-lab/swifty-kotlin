#!/usr/bin/env bash
# The declaration mask must copy ordinary runs without a fragment per token.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import random
import sys
import tracemalloc
sys.path.insert(0, "Scripts")
from merge_lean_domains import ScanError, scan_decls, strip_comments

def mask(value):
    return "".join("\n" if char == "\n" else " " for char in value)

# Build expected masks from known lexical spans, not from the implementation.
opaque = [
    '-- line α\r', '/- nested /- child -/ end -/', '/-\nα\r\u2028\n-/',
    '"escaped \\" quote /-"', 'r##"raw \n -- \r\u2028 "# /-"##', "'x'", "'\\n'",
]
ordinary = ["def value := ", "\tα «β» +native := ", "\n\r\u2028", "end Alpha", "123 + (x)"]
rng = random.Random(71)
for _ in range(300):
    parts = [(rng.choice(ordinary), False)]
    for __ in range(rng.randrange(1, 20)):
        item = rng.choice(opaque)
        # End a line comment before the next known fragment. Separate raw
        # literals/identifiers so this constructed lexer oracle is unambiguous.
        parts += [(" ", False), (item, True), ("\n ", False), (rng.choice(ordinary), False)]
    text = "".join(value for value, _ in parts)
    expected = "".join(mask(value) if hidden else value for value, hidden in parts)
    assert strip_comments(text) == expected, repr(text)
# Adjacent block comments act as token separators even with no spaces.
assert strip_comments("def/-α-/value") == "def" + mask("/-α-/") + "value"
assert strip_comments("\t  plain\r\u2028\n") == "\t  plain\r\u2028\n"
assert scan_decls('namespace Alpha\n/- def hidden := 0 -/\ndef value := "def hidden"\nend Alpha\n') == {(('Alpha',), 'value')}
for text, error in (("plain /- unterminated", "unterminated Lean block comment"),
                    ('plain "unterminated', "unterminated Lean string"),
                    ('plain r##"unterminated"#', "unterminated Lean raw string")):
    try:
        strip_comments(text)
    except ScanError as actual:
        assert str(actual) == error, actual
    else:
        raise AssertionError("malformed source accepted")
# A large unmasked run should not retain one list entry per ordinary token.
# The result and the source are already present; only temporary allocations
# during masking are measured. Leave a generous bound for interpreter noise.
plain = "def value := (f 1 + 2)\n" * 12000
tracemalloc.start()
result = strip_comments(plain)
_, peak = tracemalloc.get_traced_memory()
tracemalloc.stop()
assert result == plain
assert peak < len(plain) * 2, (peak, len(plain))
print("Lean declaration masks preserve offsets and avoid ordinary token fragments")
PY
