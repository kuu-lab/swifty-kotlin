#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import COMMENT, import_mods, body_without_header, rewrite_imports, payload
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
print("Lean domain planner preserves imports and options appearing in literal/body text")
PY
