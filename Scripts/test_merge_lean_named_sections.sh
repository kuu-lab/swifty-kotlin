#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import scan_decls, Source, pack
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
print("Balanced named Lean sections remain mergeable and do not become namespaces")
PY
