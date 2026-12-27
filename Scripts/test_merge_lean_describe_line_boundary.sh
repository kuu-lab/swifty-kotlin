#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import explicit_describe, describe_names
source = """namespace ParserProofs.Runtime.Alpha
def run : UInt64 := 1
end ParserProofs.Runtime.Alpha
section
-- @describe scalar
end
"""
expected = """namespace ParserProofs.Runtime.Alpha
def run : UInt64 := 1
end ParserProofs.Runtime.Alpha
section
-- @describe scalar ParserProofs.Runtime.Alpha.run
end
"""
assert explicit_describe(source, "Alpha") == expected, explicit_describe(source, "Alpha")
assert describe_names(source, "Alpha") == describe_names(expected, "Alpha")
assert explicit_describe(expected, "Merged") == expected
print("Implicit Lean binding directives are confined to their own source line")
PY
