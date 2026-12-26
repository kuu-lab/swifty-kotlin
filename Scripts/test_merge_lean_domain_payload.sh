#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import COMMENT, import_mods, body_without_header, rewrite_imports, payload, Source, Bin, render, check_plan, module_map_for
source = f'''import Init
set_option warningAsError true
{COMMENT}
/-
import ParserProofs.Comment
-/
def sample := r#"
import ParserProofs.Fake
set_option warningAsError true
{COMMENT}
"#
'''
assert import_mods(source) == ["Init"], import_mods(source)
body = body_without_header(source)
literal = f'''r#"
import ParserProofs.Fake
set_option warningAsError true
{COMMENT}
"#'''
assert literal in body
assert "import ParserProofs.Comment" in body
assert body.count(COMMENT) == 1
assert body.count("set_option warningAsError true") == 1
new = rewrite_imports(source, {"Init": "Std", "ParserProofs.Fake": "Wrong", "ParserProofs.Comment": "Wrong"}, None)
assert new.startswith("import Std\n")
assert literal in new and "import ParserProofs.Comment" in new
counts = payload(source, "Sample", False)
assert counts["import ParserProofs.Fake"] == 1
assert counts["set_option warningAsError true"] == 1
assert counts[COMMENT] == 1
assert counts["import ParserProofs.Comment"] == 1
# An already-wrapped source keeps its existing sections without receiving
# another wrapper. Payload validation must subtract only newly added wrappers.
wrapped = Source("ParserProofs/NestedAlready.lean", """
section
section
namespace Alpha
def value := 1
end Alpha
end
end
""", False)
ordinary = Source("ParserProofs/NestedOrdinary.lean", """
namespace Beta
def value := 2
end Beta
""", False)
merged = Bin([wrapped, ordinary], "NestedBoth")
mapping = module_map_for([merged])
text = render(merged, mapping)
assert text.splitlines().count("section") == 3
check_plan([wrapped, ordinary], [merged], mapping, {merged.rel: text})
# Losing a real source section still must be rejected.
try:
    check_plan([wrapped, ordinary], [merged], mapping,
               {merged.rel: text.replace("section\nsection\n", "section\n", 1)})
except SystemExit as error:
    assert "payload mismatch" in str(error), error
else:
    raise AssertionError("missing original wrapper was accepted")
print("Lean domain planner preserves imports and options appearing in literal/body text")
PY
