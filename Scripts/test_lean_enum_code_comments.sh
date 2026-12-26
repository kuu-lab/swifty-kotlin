#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0,"Scripts/lean_bindings")
from Generate import parse_swift_enum_cases, parse_swift_enum_case_names
source = """
// enum Kind { case phantom }
let text = #"/- /* not a comment */ //"#
enum Kind: UInt8 {
    case first = 5 // } not a real end
    /* nested comment
       /* } */
       case phantom = 2
    */
    case second /* comment */ = 8
    case third
    static let label = "/* not a comment */"
}
"""
assert parse_swift_enum_cases(source, "Kind") == [("first",5),("second",8),("third",9)]
assert parse_swift_enum_case_names(source, "Kind") == ["first","second","third"]
print("Swift enum comments preserve generated case identity")
PY
