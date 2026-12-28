#!/usr/bin/env bash
# Check the real repository and exercise the ratchet against an isolated fixture.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 "$scripts/check_lean_native_decide.py"

# Ordinary token alternatives are disjoint from literals and cannot contain LF.
# Keep gap scans, comment/literal line accounting, and lazy errors unchanged.
python3 -B - "$scripts" <<'PY'
import sys

sys.path.insert(0, sys.argv[1])
import check_lean_native_decide as guard

class ObservedSource(str):
    count_calls = 0

    def count(self, *args):
        ObservedSource.count_calls += 1
        return super().count(*args)

source = ObservedSource("def a := 1\n+native [x]")
ordinary = [("def", 1), ("a", 1), (":=", 1), ("1", 1),
            ("+native", 2), ("[", 2), ("x", 2), ("]", 2)]
assert list(guard.code_tokens(source)) == ordinary
assert ObservedSource.count_calls == len(ordinary), ObservedSource.count_calls
mixed = str(source) + '\n-- note\n/- nested /- x -/\n body -/\n"one\ntwo" r#"raw\ntext"# ' + "'x'\nlast"
tail = [("<literal>", 6), ("<literal>", 7), ("<literal>", 8), ("last", 9)]
assert list(guard.code_tokens(mixed)) == ordinary + tail
assert list(guard.code_tokens(mixed, include_line_comments=True)) == ordinary + [("-- note", 3)] + tail
assert list(guard.code_tokens("x\u2028y\r\nz")) == [("x", 1), ("y", 1), ("z", 2)]
tokens = guard.code_tokens("def x /- unfinished")
assert next(tokens) == ("def", 1) and next(tokens) == ("x", 1)
try:
    next(tokens)
except ValueError as error:
    assert str(error) == "line 1: unterminated Lean block comment"
else:
    raise AssertionError("missing lazy lexer error")
# Named alternatives have mutually exclusive dispatch identities, including
# the outer raw group when the nested hashes group participates.
for text, expected in (("word", "word"), ("+native", "flag"), (":=", "symbol"),
                       ("'x'", "char"), ('"', "string"), ('r##"', "raw"),
                       ('r"', "raw"), ("--", None), ("/-", None)):
    match = guard.TOKEN.match(text)
    assert match.lastgroup == expected, (text, match.lastgroup)

from unittest.mock import patch

class ObservedMatch:
    def __init__(self, match):
        self.match = match

    def __getattr__(self, name):
        return getattr(self.match, name)

    def __getitem__(self, key):
        group_reads.append(key)
        return self.match[key]

class ObservedPattern:
    def __init__(self, pattern):
        self.pattern = pattern

    def search(self, *args):
        match = self.pattern.search(*args)
        return ObservedMatch(match) if match is not None else None

group_reads = []
with patch.object(guard, "TOKEN", ObservedPattern(guard.TOKEN)):
    assert list(guard.code_tokens(str(source))) == ordinary
assert group_reads == [0] * len(ordinary), group_reads
print("PASS ordinary Lean tokens need only gap newline scans")
PY

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
proofs="$fixture/Sources/LeanParser/ParserProofs"
tests="$fixture/Sources/LeanParser/TestSources/ParserProofs/Tests"
backend="$fixture/Sources/LeanParser/BackendProofs"
sema="$fixture/Sources/LeanParser/SemaProofs"
kir="$fixture/Sources/LeanParser/KIRProofs"
mkdir -p "$fixture/Scripts" "$proofs/Runtime" "$tests" "$backend" "$sema" "$kir"
cp "$scripts/check_lean_native_decide.py" "$fixture/Scripts/"
baseline="$fixture/Scripts/lean_native_decide_baseline.tsv"
printf 'Existing.lean\t1\n' > "$baseline"

check() {
  python3 "$fixture/Scripts/check_lean_native_decide.py"
}

expect_error() {
  local message="$1" output
  if output="$(check 2>&1)"; then
    echo "native_decide check unexpectedly succeeded: $message" >&2
    exit 1
  fi
  grep -Fq "$message" <<< "$output"
}

cat > "$proofs/Existing.lean" <<'EOF'
/- native_decide
    /- nested native_decide -/
-/
-- native_decide
def note := "native_decide"
def raw := r#"native_decide: "quoted""#
def rawWithSlash := r"\"
def quote : Char := '"'
def native_decide_count := 1
def syntaxExamples := "decide +native; decide (config := {native := true})"
-- decide +native
/- by decide (config := {native := true}) -/
theorem fixture : true = true := by decide
theorem fixture : true = true := by decide +kernel
theorem fixture : true = true := by decide -native
theorem fixture : true = true := by decide (config := { native := false, kernel := true })
theorem fixture : true = true := by native_decide
EOF
printf 'example : true = true := by native_decide\n' > "$tests/TestOnly.lean"
check

# Discovered nonregular Lean leaf sources must not be silently ignored (or
# block waiting for a FIFO writer). Non-Lean special leaves and directories
# whose names end in .lean retain the existing source-selection behavior.
python3 - "$fixture/Scripts/check_lean_native_decide.py" "$proofs/Runtime" <<'PYFILE'
import os
from pathlib import Path
import subprocess
import sys
script, runtime = Path(sys.argv[1]), Path(sys.argv[2])
ordinary_fifo = runtime / "ignored.pipe"
os.mkfifo(ordinary_fifo)
directory = runtime / "Folder.lean"
directory.mkdir()
(directory / "Ordinary.lean").write_text("def ordinary : Nat := 1\n")
def run():
    return subprocess.run([sys.executable, str(script)], capture_output=True, text=True, timeout=5)
result = run()
assert result.returncode == 0, result
fifo = runtime / "Pending.lean"
os.mkfifo(fifo)
result = run()
assert result.returncode == 1 and not result.stdout, result
assert "Runtime/Pending.lean: cannot check a non-regular proof source" in result.stderr, result
fifo.unlink()
ordinary_fifo.unlink()
(directory / "Ordinary.lean").unlink()
directory.rmdir()
PYFILE
check

printf 'theorem fixture : true = true := by native_decide\n' >> "$proofs/Existing.lean"
expect_error '2 native decision uses exceed the reviewed limit of 1'
sed 's/by native_decide/by decide/' "$proofs/Existing.lean" > "$proofs/Replacement.lean"
mv "$proofs/Replacement.lean" "$proofs/Existing.lean"
check

printf 'theorem fixture : true = true := by\n  native_decide\n' > "$proofs/Runtime/New.lean"
expect_error 'Runtime/New.lean:2: 1 native decision uses exceed the reviewed limit of 0'
rm "$proofs/Runtime/New.lean"

# The separated backend library is still covered, with a distinct budget.
printf 'theorem fixture : true = true := by native_decide\n' > "$backend/Existing.lean"
expect_error 'BackendProofs/Existing.lean:1: 1 native decision uses exceed the reviewed limit of 0'
rm "$backend/Existing.lean"
for domain in "$sema" "$kir"; do
  printf 'theorem fixture : true = true := by native_decide\n' > "$domain/Existing.lean"
  expect_error "$(basename "$domain")/Existing.lean:1: 1 native decision uses exceed the reviewed limit of 0"
  rm "$domain/Existing.lean"
done

cat > "$proofs/Runtime/ExplicitOptions.lean" <<'EOF'
theorem fixture : true = true := by decide +native
theorem fixture : true = true := by decide -revert /- preserved comment -/ +native
theorem fixture : true = true := by
  decide (config := { revert := false, native := true })
theorem fixture : true = true := by decide (config := { native := (Bool.true) })
EOF
expect_error 'Runtime/ExplicitOptions.lean:1: 4 native decision uses exceed the reviewed limit of 0 (lines 1, 2, 4, 5)'
rm "$proofs/Runtime/ExplicitOptions.lean"
check

# Lean identifier characters include letter-like Unicode symbols. Names
# containing those characters are not the standalone native_decide token.
cat > "$proofs/Runtime/LetterLikeIdentifiers.lean" <<'EOF'
def ℘native_decide : Nat := 42
def helper℘native_decide : Nat := 43
#eval ℘native_decide + helper℘native_decide
theorem letterLikeFixture : 42 = 42 := by decide
EOF
check
printf 'theorem letterLikeNativeFixture : true = true := by native_decide\n' >> "$proofs/Runtime/LetterLikeIdentifiers.lean"
expect_error 'Runtime/LetterLikeIdentifiers.lean:5: 1 native decision uses exceed the reviewed limit of 0'
rm "$proofs/Runtime/LetterLikeIdentifiers.lean"

printf '/- unfinished\n' > "$proofs/Malformed.lean"
expect_error 'unterminated Lean block comment'
rm "$proofs/Malformed.lean"

printf '../Escaped.lean\t2\n' >> "$baseline"
expect_error 'invalid relative Lean path'
printf 'Existing.lean\t1\nExisting.lean\t2\n' > "$baseline"
expect_error 'duplicate path Existing.lean'
rm "$baseline"
expect_error 'lean_native_decide_baseline.tsv'
printf 'Existing.lean\t1\n' > "$baseline"
ln -s "$tests" "$proofs/Alias"
expect_error 'cannot check a symlinked proof source'
rm "$proofs/Alias"
mv "$proofs" "$fixture/moved"
expect_error 'missing or symlinked production proof root'

mv "$fixture/moved" "$proofs"
# Keep production hygiene at the already achieved zero count without a
# second lexical pass. Comments and strings do not introduce declarations.
cat > "$proofs/Hygiene.lean" <<'EOF'
import Std.Data.HashMap
-- import Std
/- example : True := trivial
  /- partial def loop : Nat := loop -/
-/
def note := "example partial def import Std"
def «example» := 1
def «partial def import Std» := 2
theorem keep : True := trivial
EOF
printf 'import Std\nexample : True := trivial\npartial def testOnly : Nat := 1\n' > "$tests/Hygiene.lean"
check
for domain in "$proofs" "$backend" "$sema" "$kir"; do
  printf 'example : True := trivial\n' > "$domain/Regression.lean"
  expect_error 'production example; move concrete examples to TestSources/'
  printf 'private partial /- comment -/ def repeated : Nat := repeated\n' > "$domain/Regression.lean"
  expect_error 'production partial def; use a terminating definition'
  printf 'import Std\n' > "$domain/Regression.lean"
  expect_error 'umbrella import Std; import only required submodules'
  rm "$domain/Regression.lean"
done
check

# Both checks use the same token sequence while preserving separate diagnostics:
# native_decide is still counted inside quoted identifiers, but hygiene skips
# quoted identifiers. Hygiene diagnostics precede the per-file native budget.
python3 -B - "$scripts" <<'PY'
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_lean_native_decide as guard

class ObservedLocated(list):
    iterations = 0

    def __iter__(self):
        ObservedLocated.iterations += 1
        return super().__iter__()

with TemporaryDirectory() as tmp:
    root = Path(tmp)
    for source, _ in guard.PRODUCTION_SOURCES:
        (root / source).mkdir(parents=True)
    baseline = root / guard.BASELINE
    baseline.parent.mkdir()
    baseline.write_text("")
    path = root / guard.SOURCE / "Mixed.lean"
    path.write_text(
        "import Std\nexample : True := trivial\n"
        "def «native_decide» := 1\nprivate partial def loop : Nat := loop\n"
        "theorem a : True := by decide +native\n"
        "theorem b : True := by decide (config := { native := (Bool.true) })\n"
    )
    with patch.object(guard, "list", ObservedLocated, create=True):
        violations = guard.check(root)
    assert [line.split(": ", 1)[0] for line in violations] == [
        f"{guard.SOURCE}/Mixed.lean:1", f"{guard.SOURCE}/Mixed.lean:2",
        f"{guard.SOURCE}/Mixed.lean:4", f"{guard.SOURCE}/Mixed.lean:3",
    ], violations
    assert "3 native decision uses" in violations[-1] and "(lines 3, 5, 6)" in violations[-1], violations
    assert ObservedLocated.iterations == 1, ObservedLocated.iterations
# Bounded lookahead preserves existing lexical behavior at incomplete input,
# nested delimiters, and optionally parenthesized literal truth.
for source, expected in (
    ("decide", []),
    ("decide +kernel +native", [1]),
    ("decide -native", []),
    ("decide (config := {", []),
    ("decide (config := { native :=", []),
    ("decide (config := { native := true", []),
    ("decide (config := { native := true,", [1]),
    ("decide (config := { native := (Bool.true) })", [1]),
    ("decide (config := { native := (Bool.true })", []),
    ("decide (config := { native := (false) })", []),
    ("decide (config := { native := true x })", []),
    ("decide (config := { other := { native := true } })", []),
    ("decide (config := { other := [0], native := true })", [1]),
    ("decide (config := { native := " + "(" * 5000 + "Bool.true" + ")" * 5000 + " })", [1]),
    ("decide (config := { native := " + "(" * 5000 + "Bool.true" + ")" * 4999 + " })", []),
):
    assert guard.inspect_production(list(guard.code_tokens(source))) == (expected, []), source[:100]
assert guard.inspect_production(list(guard.code_tokens("partial"))) == ([], [])
assert guard.inspect_production(list(guard.code_tokens("import Std"))) == (
    [], [(1, "umbrella import Std; import only required submodules")])
assert guard.inspect_production(list(guard.code_tokens("import Std."))) == ([], [])
print("PASS native and hygiene checks share located token traversals with ordered diagnostics")
PY

# Plain and unterminated no-quote strings do not need the character-wise
# repetition regex. Any backslash before the first quote retains the old
# matcher, including escape parity and multiline token positions.
python3 -B - "$scripts" <<'PY'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_lean_native_decide as guard

with patch.object(guard, "QUOTED", wraps=guard.QUOTED) as quoted:
    body = "π🚋 ordinary text " * 5000
    assert list(guard.code_tokens('"' + body + '"\nlast')) == [("<literal>", 1), ("last", 2)]
    assert list(guard.code_tokens('"first\nsecond" last')) == [("<literal>", 1), ("last", 2)]
    assert list(guard.code_tokens('"" last')) == [("<literal>", 1), ("last", 1)]
    tokens = guard.code_tokens('def x\n"' + body + "\\")
    assert next(tokens) == ("def", 1) and next(tokens) == ("x", 1)
    try:
        next(tokens)
    except ValueError as error:
        assert str(error) == "line 2: unterminated Lean string"
    else:
        raise AssertionError("missing lazy unterminated string error")
    assert quoted.match.call_count == 0, quoted.match.call_count
    for body in ('a\\"b', 'a' + "\\" * 2, 'a\\x\nb'):
        source = '"' + body + '" last'
        line = 1 + body.count("\n")
        assert list(guard.code_tokens(source)) == [("<literal>", 1), ("last", line)]
    assert quoted.match.call_count == 3, quoted.match.call_count
    # Raw literal matching remains entirely separate.
    assert list(guard.code_tokens('r#"a\\"b"# last')) == [("<literal>", 1), ("last", 1)]
    assert quoted.match.call_count == 3, quoted.match.call_count
print("PASS plain Lean strings avoid regex allocation; escape fallback and lazy errors preserved")
PY
