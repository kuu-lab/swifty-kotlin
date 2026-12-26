#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import scan_decls
source = '''
namespace Alpha
def note := "/- not a comment"
def real := 1
def raw := r#"
namespace Ghost
def phantom := 0
end Ghost
"#
def/- separator -/finalValue := 2
end Alpha
'''
expected = {(("Alpha",), name) for name in ("note", "real", "raw", "finalValue")}
assert scan_decls(source) == expected, scan_decls(source)
other = '''
namespace Beta
def raw := r#"
end Beta
def anotherPhantom := 1
"#
def real := 2
end Beta
'''
assert scan_decls(other) == {(("Beta",), "raw"), (("Beta",), "real")}
print("Lean merge declaration scan keeps actual names and ignores literal contents")
PY
