#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHONPATH="$scripts" python3 - <<'PY'
from merge_lean_domains import Source, Bin, module_map_for, render, check_plan

a = Source("ParserProofs/DomainA.lean", """section
section
def wrappedValue : Nat := 42
end
end
""", False)
b = Source("ParserProofs/DomainB.lean", "def siblingValue : Nat := 13\n", False)
merged = Bin([a, b], "Domain")
mapping = module_map_for([merged])
output = render(merged, mapping)
assert output.splitlines().count("section") == 3
assert output.splitlines().count("end") == 3
check_plan([a, b], [merged], mapping, {merged.rel: output})
try:
    check_plan([a, b], [merged], mapping, {
        merged.rel: output.replace("def wrappedValue : Nat := 42", "def wrappedValue : Nat := 43"),
    })
except SystemExit as error:
    assert "payload mismatch" in str(error)
else:
    raise AssertionError("changed definition was not detected")
print("Lean domain wrapper accounting passed")
PY
