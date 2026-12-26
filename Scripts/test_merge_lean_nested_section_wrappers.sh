#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import body_is_wrapped_sections, Source, Bin, render, module_map_for
nested = """section
section
namespace Alpha
def value := 1
end Alpha
end
end
"""
assert body_is_wrapped_sections(nested)
assert body_is_wrapped_sections(nested + "-- trailing comment\n")
assert not body_is_wrapped_sections(nested + "def outside := 2\n")
assert not body_is_wrapped_sections("section\ndef raw := r#\"\nsection\nend\n\"#\nend\n")
assert not body_is_wrapped_sections("section\nsection\ndef broken := 1\nend\n")
other = "namespace Beta\ndef value := 2\nend Beta\n"
a = Source("ParserProofs/Alpha.lean", nested + "-- trailing comment\n", False)
b = Source("ParserProofs/Beta.lean", other, False)
bin = Bin([a,b], "AlphaBeta")
merged = render(bin, module_map_for([bin]))
assert "\nsection\nsection\nsection\n" not in merged
assert "\nsection\nsection\nnamespace Alpha\n" in merged
print("Redundant wrapper omitted only for an already balanced nested section body")
PY
