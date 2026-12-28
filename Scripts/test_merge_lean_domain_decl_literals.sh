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
# Preserve every character offset and LF, including CR, Unicode separators,
# nested comments, escaped literals, and adjacent declaration tokens.
import tracemalloc
from merge_lean_domains import strip_comments, ScanError
opaque = [
    "/- nested /- 😀\r\n-/π\u2028\x85 -/",
    'r#"raw\nnamespace Ghost\r\u2029"#',
    '"escaped \\" quote\n\r😀"',
    "'π'",
    "-- line\r\u2028\x85",
]
for token in opaque:
    source="prefix "+token+"\nsuffix"
    expected="prefix "+"".join("\n" if c=="\n" else " " for c in token)+"\nsuffix"
    assert strip_comments(source)==expected,(repr(source),repr(strip_comments(source)))
    assert len(strip_comments(source))==len(source)
for source, message in (
    ("/- unterminated\n", "unterminated Lean block comment"),
    ('r#"unterminated\n', "unterminated Lean raw string"),
    ('"unterminated\n', "unterminated Lean string"),
):
    try:strip_comments(source)
    except ScanError as error:assert str(error)==message
    else:raise AssertionError("accepted malformed literal/comment")
    assert scan_decls(source) is None
source="/-"+"x"*500000+"-/\nnamespace Real"
expected=" "*(500004)+"\nnamespace Real"
tracemalloc.start()
assert strip_comments(source)==expected
_,peak=tracemalloc.get_traced_memory()
tracemalloc.stop()
assert peak<2*1024*1024,peak
print("Lean merge declaration scan keeps actual names and ignores literal contents")
PY
