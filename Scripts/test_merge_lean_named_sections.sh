#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import scan_decls, Source, Bin, pack, estimate, render, BUDGET, check_plan, module_map_for
source = """
namespace Alpha
section Shared
variable (n : Nat)
def value := n
namespace Nested
section Inner
def inner := 1
end Inner
end Nested
end Shared
end Alpha
"""
expected = {(("Alpha",), "value"), (("Alpha", "Nested"), "inner")}
assert scan_decls(source) == expected, scan_decls(source)
assert scan_decls(source.replace("end Inner", "end Wrong")) is None
other = "namespace Beta\ndef value := 1\nend Beta\n"
assert len(pack([Source("ParserProofs/Alpha.lean", source, False),
                 Source("ParserProofs/Beta.lean", other, False)], {})) == 1
# A header-only file still occupies three rendered lines. At the boundary,
# the initial packing must enforce the actual upper bound, not add then eject.
empty = Source("ParserProofs/BudgetEmpty.lean", "import Init\n", False)
def boundary(lines):
    body = "namespace Alpha\n" + "-- filler\n" * (lines - 3) + "def value := 1\nend Alpha\n"
    return Source("ParserProofs/BudgetAlpha.lean", "import Init\n" + body, False)
fits = boundary(BUDGET - 12)
over = boundary(BUDGET - 11)
for item, count in [(fits, BUDGET), (over, BUDGET + 1)]:
    merged = Bin([item, empty], "BudgetBoth")
    mapping = module_map_for([merged])
    text = render(merged, mapping)
    assert len(text.splitlines()) == count
    assert estimate([item, empty]) == count
    bins = pack([item, empty], {})
    assert len(bins) == (1 if count == BUDGET else 2)
    if count > BUDGET:
        try:
            check_plan([item, empty], [merged], mapping, {merged.rel: text})
        except SystemExit as error:
            assert "is 1001 lines" in str(error), error
        else:
            raise AssertionError("final line budget check did not reject over-budget output")
# Conditional wrapper elision and mapped/deduplicated imports preserve the bound.
nested = Source("ParserProofs/BudgetNested.lean", "import Init\nsection\nsection\nnamespace Beta\ndef value := 2\nend Beta\nend\nend\n", False)
merged = Bin([nested, empty], "BudgetShorter")
assert len(render(merged, {"Init": merged.module}).splitlines()) < estimate([nested, empty])
print("Balanced named Lean sections remain mergeable and do not become namespaces")
PY
