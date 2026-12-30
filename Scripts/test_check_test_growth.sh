#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
# Preserve physical Git LF lines across chunk boundaries (including CRLF)
# and keep both consumers from retaining a full line list on a large diff.
python3 -B - "$scripts" <<'PYTEST'
import random
import sys
import tracemalloc
from itertools import zip_longest
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

split = growth.diff_lines

def oracle(text):
    physical = text.split("\n")
    last = physical.pop()
    result = [line.removesuffix("\r") for line in physical]
    return result + ([last] if last else [])
separators = ("\n", "\r", "\r\n", "\v", "\f", "\x1c", "\x1d", "\x1e",
              "\x85", "\u2028", "\u2029")
for text in ("", "plain", "\n", "\r\n", "\n\n", "a" * 300000):
    assert list(split(text)) == oracle(text)
for sep in separators + ("\x00", "\x1f", "π", "😀"):
    for prefix in (65534, 65535, 65536, 65537):
        for end in ("", "\r\n", "tail"):
            text = "x" * prefix + sep + "\r\n" + sep + end
            assert list(split(text)) == oracle(text), (repr(sep), prefix, end)
# Also cross several chunks with mixed separators and repeated empty lines.
rng = random.Random(59)
for _ in range(20):
    text = "".join(rng.choices(separators + ("π", "a", "😀"), k=100000))
    assert list(split(text)) == oracle(text)
class CustomDiff(str):
    def splitlines(self):
        raise AssertionError("Git patch framing must not use splitlines")
assert list(split(CustomDiff("literal\u2028separator\rnext\n"))) == ["literal\u2028separator\rnext"]

path = "Tests/CompilerBackendTests/Domain.swift"
diff = (f"diff --git a/{path} b/{path}\n--- /dev/null\n+++ b/{path}\n@@ -0,0 +1,100000 @@\n"
        + "+let x = 42; ordinary source line\n" * 100000
        + "diff --git a/Scripts/diff_cases/new.kt b/Scripts/diff_cases/new.kt\r\n"
          "new file mode 100644\r\n+++ b/Scripts/diff_cases/new.kt\r\n")
expected_changes = list(growth.changed_lines(diff))
expected_paths = list(growth.new_diff_case_paths(diff))
with patch.object(growth, "diff_lines", side_effect=oracle):
    assert all(left == right for left, right in zip_longest(
        expected_changes, growth.changed_lines(diff), fillvalue=object()))
    assert expected_paths == list(growth.new_diff_case_paths(diff)) == ["Scripts/diff_cases/new.kt"]
del expected_changes

for iterator, expected in ((growth.changed_lines, 100000), (growth.new_diff_case_paths, 1)):
    tracemalloc.start()
    count = sum(1 for _ in iterator(diff))
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    assert count == expected, count
    assert peak < 2 * 1024 * 1024, peak
print("PASS bounded physical Git diff line chunks and both consumers")
PYTEST

repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
git config user.email test@example.invalid
git config user.name "Test fixture"
git config commit.gpgsign false
git commit -q --allow-empty -m base
base="$(git rev-parse HEAD)"

mkdir -p Tests/{CompilerBackendTests,CompilerCoreKIRLoweringTests,CompilerCoreSemaTests/Sema}
cat > Tests/CompilerBackendTests/Fixture.swift <<'EOF'
@Test
func pure() throws {
    let source = try diffCaseSource("pure.kt")
    try assertKotlinOutput(
        source,
        expected: "ok\n"
    )
}

@Test
func mixed() throws {
    let source = try diffCaseSource("mixed.kt")
    try assertKotlinOutput(source, expected: "ok")
    #expect(artifactContainsEntryPoint)
}

@Test func pureInline() throws {
    let source = try diffCaseSource("inline.kt", file: #filePath)
    try assertKotlinOutput(source, moduleName: "Inline", expected: "ok")
}

@Test func mixedInline() throws {
    let source = try diffCaseSource("mixed-inline.kt")
    try assertKotlinOutput(source, expected: "ok")
    #expect(artifactContainsEntryPoint)
}

@Test(arguments: [0, 2]) func matrix(optimization: Int) throws {
    let source = try diffCaseSource("matrix.kt")
    try assertKotlinOutput(source, expected: "ok", optLevel: optimization)
}
EOF
cat > Tests/CompilerCoreKIRLoweringTests/KIR.swift <<'EOF'
#expect(callees.contains("kk_simple"))
#expect(!callees.contains("kk_negative"))
#expect(callees.contains("kk_with_contract"), semanticReason)
EOF
cat > Tests/CompilerCoreKIRLoweringTests/ABISuite.swift <<'EOF'
#expect(callees.contains("kk_abi"))
EOF
cat > Tests/CompilerCoreSemaTests/Sema/LeanFFIStdlibContractTests.swift <<'EOF'
let ffi = fixture(includeStdlib: true)
let safe = fixture(includeStdlib: false) // includeStdlib: true is not allowed here
EOF
cat > Tests/CompilerCoreSemaTests/Sema/Domain.swift <<'EOF'
let integration = fixture(includeStdlib: true)
EOF
git add Tests
git commit -q -m additions
output="$(python3 "$scripts/check_test_growth.py" "$base")"
[[ "$(wc -l <<< "$output" | tr -d ' ')" == 5 ]]
grep -q '^Tests/CompilerBackendTests/Fixture.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerBackendTests/Fixture.swift:17: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreKIRLoweringTests/KIR.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreSemaTests/Sema/LeanFFIStdlibContractTests.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreSemaTests/Sema/Domain.swift:1: warning: Net stdlib opt-in growth: +1' <<< "$output"
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD)" ]]

# Classify a path only once per advisory invocation, including paths seen
# on both sides of the diff. The last path component is not a directory.
python3 -B - "$scripts" <<'PYPATH'
import sys
from collections import Counter
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

splits = Counter()
class CountedPath(str):
    def split(self, *args, **kwargs):
        splits[self] += 1
        return super().split(*args, **kwargs)

ordinary = CountedPath("Tests/CompilerBackendTests/Fixtures.swift")
hidden = CountedPath("Tests/CompilerBackendTests/Fixtures/Case.swift")
golden = CountedPath("Tests/CompilerBackendTests/GoldenCases/Case.swift")
shared = CountedPath("Tests/CompilerBackendTests/SharedFixtures/Case.swift")
rows = [("-", ordinary, 1, "includeStdlib: true")]
for path in (ordinary, hidden, golden, shared):
    rows += [("+", path, 2, "includeStdlib: true"),
             ("+", path, 3, "includeStdlib: true"),
             ("+", path, 4, '#expect(callees.contains("kk_test"))')]
reads = []
def read(path):
    reads.append(path)
    return ""

for _ in range(2):
    with patch.object(growth, "changed_lines", return_value=iter(rows)):
        warnings = list(growth.advisories("", read))
    assert [(path, line) for path, line, _ in warnings] == [(ordinary, 4), (ordinary, 2)]
    assert reads == [ordinary], reads
    assert splits == Counter({path: 1 for path in (ordinary, hidden, golden, shared)}), splits
    reads.clear()
    splits.clear()
print("PASS fixture path classification reused only within one advisory invocation")
PYPATH

git mv Tests/CompilerBackendTests/Fixture.swift Tests/CompilerBackendTests/Renamed.swift
git commit -q -m move
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD^)" ]]

# Added-line lists are needed only for the existing wrapper-eligible paths.
# Preserve all earlier warnings and their order, as well as eligible reads.
python3 -B - "$scripts" <<'PYTEST'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

files = {
    "Tests/CompilerBackendTests/Plain.swift": "let a = 1\nlet b = 2\n",
    growth.FFI_SMOKE: "let ffi = fixture(includeStdlib: true)\nlet ordinary = 1\n",
    "Tests/CompilerCoreSemaTests/Sema/Domain.swift": '#expect(callees.contains("kk_test"))\nlet foo = fixture(includeStdlib: true)\n',
    "Tests/CompilerBackendTests/ABIContract.swift": "let abi = 1\nlet other = 2\n",
    "Tests/CompilerBackendTests/Fixtures/Fixture.swift": "let skipped = fixture(includeStdlib: true)\nlet ignored = 1\n",
    "Tests/CompilerBackendTests/Second.swift": "// assertKotlinOutput hidden\nlet c = 3\n",
    "Tests/RuntimeTests/Ordinary.swift": "let runtime = 1\nlet more = 2\n",
}
diff = "".join(
    f"diff --git a/{path} b/{path}\n--- /dev/null\n+++ b/{path}\n@@ -0,0 +1,{len(source.splitlines())} @@\n"
    + "".join("+" + line + "\n" for line in source.splitlines())
    for path, source in files.items()
)
reads = []

def read(path):
    reads.append(path)
    return files[path]

with patch.object(growth, "set", wraps=set, create=True) as sets, \
     patch.object(growth, "list", wraps=list, create=True) as lists:
    warnings = list(growth.advisories(diff, read))
assert reads == ["Tests/CompilerBackendTests/Plain.swift", "Tests/CompilerBackendTests/Second.swift"], reads
assert [(path, line) for path, line, _ in warnings] == [
    (growth.FFI_SMOKE, 1),
    ("Tests/CompilerCoreSemaTests/Sema/Domain.swift", 1),
    ("Tests/CompilerCoreSemaTests/Sema/Domain.swift", 2),
], warnings
assert ["Keep FFI smoke" in warnings[0][2], "Positive runtime-symbol" in warnings[1][2],
        "Net stdlib opt-in growth: +1" in warnings[2][2]] == [True, True, True], warnings
assert lists.call_count == 2, lists.call_count
assert sets.call_count == 0, sets.call_count
print("PASS retain added-line lists only for wrapper-eligible Swift paths")
PYTEST

# Sorted coverage must treat duplicate and out-of-order hunks as the same
# mathematical line set, including sparse and arbitrarily large line numbers.
python3 -B - "$scripts" <<'PYTEST'
import random
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

covers = getattr(growth, "covers_added_lines", lambda lines, start, end: start in lines and set(range(start, end + 1)) <= set(lines))
for lines, start, end, expected in (
    ([], 1, 1, False), ([1], 1, 1, True), ([1, 1, 3], 1, 3, False),
    ([1, 1, 2, 3, 3], 1, 3, True), ([1, 3, 4], 2, 4, False),
    ([1, 2, 4, 5], 1, 5, False),
    ([10**100, 10**100 + 1], 10**100, 10**100 + 1, True),
    ([10**100, 10**100 + 2], 10**100, 10**100 + 2, False),
):
    assert covers(lines, start, end) is expected, (lines, start, end)
rng = random.Random(277)
for _ in range(3000):
    numbers = sorted(rng.randrange(100) for _ in range(rng.randrange(100)))
    start = rng.randrange(100)
    end = start + rng.randrange(20)
    reference = start in numbers and set(range(start, end + 1)) <= set(numbers)
    assert covers(numbers, start, end) == reference

path = "Tests/CompilerBackendTests/OutOfOrder.swift"
source = '@Test func pure() throws {\n let source = try diffCaseSource("pure.kt")\n try assertKotlinOutput(source, expected: "ok")\n}\n'
source_lines = source.splitlines()
def diff_for(numbers):
    return (f"diff --git a/{path} b/{path}\n--- /dev/null\n+++ b/{path}\n"
            + "".join(f"@@ -0,0 +{n},1 @@\n+{source_lines[n - 1]}\n" for n in numbers))
for numbers, count, fallback in (
    ([4, 2, 1, 3, 2], 1, True), ([4, 2, 1, 2], 0, True),
    ([1, 2, 3, 4], 1, False), ([1, 1, 2, 2, 3, 4], 1, False),
    ([1, 1, 3, 4], 0, False), ([4, 2, 1, 3, 2] * 1000, 1, True),
):
    allocated = []
    def record_set(values):
        retained = set(values)
        allocated.append(retained)
        return retained
    with patch.object(growth, "set", side_effect=record_set, create=True):
        result = list(growth.advisories(diff_for(numbers), lambda p: source))
    assert len(result) == count, result
    if result:
        assert result[0][:2] == (path, 1), result
    assert len(allocated) == int(fallback), allocated
    if fallback:
        assert allocated[0] == set(numbers), allocated
print("PASS added-line coverage keeps monotone paths set-free and deduplicates nonmonotone hunks")
PYTEST

# All wrapper patterns require the literal assertKotlinOutput. Keep source
# reads and positive/malformed scans in the same order; skip only impossibles.
python3 -B - "$scripts" <<'PY'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

sources = {
    "Plain.swift": "func foo() {\n #expect(true)\n}\n",
    "Simple.swift": '@Test func plain() throws {\n let source = try diffCaseSource("pure.kt")\n try assertKotlinOutput(source, expected: "ok")\n}\n',
    "Inline.swift": '@Test func inline() throws {\n try assertKotlinOutput(\n """\n fun main() { println(1) }\n """, expected: "ok")\n}\n',
    "InlineVar.swift": '@Test func inlineVar() throws {\n let source = """\n fun main() { println(1) }\n """\n try assertKotlinOutput(source, expected: "ok")\n}\n',
    "Hidden.swift": "// assertKotlinOutput(\nfunc foo() {}\n",
}
files = {"Tests/CompilerBackendTests/" + name: source for name, source in sources.items()}
diff = "".join(
    f"diff --git a/{path} b/{path}\n--- /dev/null\n+++ b/{path}\n@@ -0,0 +1,{len(source.splitlines())} @@\n"
    + "".join("+" + line + "\n" for line in source.splitlines())
    for path, source in files.items()
)
reads = []
def read(path):
    reads.append(path)
    return files[path]

scanned = []
class ObservedPattern:
    def __init__(self, pattern):
        self.pattern = pattern

    def finditer(self, source):
        scanned.append(source)
        return self.pattern.finditer(source)

with patch.object(growth, "SIMPLE_WRAPPER", ObservedPattern(growth.SIMPLE_WRAPPER)), \
     patch.object(growth, "INLINE_WRAPPERS", tuple(map(ObservedPattern, growth.INLINE_WRAPPERS))):
    warnings = list(growth.advisories(diff, read))
assert reads == list(files), reads
assert [path for path, _, _ in warnings] == [
    "Tests/CompilerBackendTests/" + name for name in ("Simple.swift", "Inline.swift", "InlineVar.swift")
], warnings
assert scanned == [source for source in list(files.values())[1:] for _ in range(3)], len(scanned)
print("PASS wrapper regex scans only run on files containing the mandatory literal")
PY

# Moving an existing opt-in into another suite is not a net increase.
printf 'let replacement = fixture(includeStdlib: true)\n' > Tests/CompilerCoreSemaTests/Sema/Domain.swift
printf '// includeStdlib: true in a comment\nlet note = "includeStdlib: true"\n' >> Tests/CompilerCoreSemaTests/Sema/Domain.swift
mkdir -p Tests/CompilerCoreSemaTests/Fixtures
printf 'let source = fixture(includeStdlib: true)\n' > Tests/CompilerCoreSemaTests/Fixtures/NonTest.swift
git add Tests
git commit -q -m relocation
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD^)" ]]
mkdir -p Tests/CompilerCoreFrontendTests
printf 'let a = fixture(includeStdlib: true)\nlet b = fixture(includeStdlib: true)\n' > Tests/CompilerCoreFrontendTests/Domain.swift
git rm -q Tests/CompilerCoreSemaTests/Sema/Domain.swift
git add Tests
git commit -q -m growth
output="$(python3 "$scripts/check_test_growth.py" HEAD^)"
[[ "$(wc -l <<< "$output" | tr -d ' ')" == 1 ]]
grep -F 'Net stdlib opt-in growth: +1' <<< "$output"

# No colon means the string/comment removal cannot expose an opt-in marker.
# Still handle markers concatenated by that removal when a colon is present.
python3 -B - "$scripts" <<'PY'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

with patch.object(growth.re, "sub", wraps=growth.re.sub) as strip:
    for line in ("", "let x = 42", '"includeStdlib true"', "// includeStdlib true", '""includeStdlib true'):
        assert growth.stdlib_opt_in_count(line) == 0, line
    assert strip.call_count == 0, strip.call_count

for line, expected in (
    ("includeStdlib: true", 1),
    ('include""Stdlib: true', 1),
    ('includeStdlib: t""rue', 1),
    ('"includeStdlib: true"', 0),
    ('// includeStdlib: true', 0),
    ('includeStdlib: false', 0),
    ('includeStdlib: true // includeStdlib: true', 1),
    ('includeStdlib: true; includeStdlib: true', 2),
):
    assert growth.stdlib_opt_in_count(line) == expected, line
print("PASS colon-free opt-in checks skip regex while preserving string-removal semantics")
PY

# The stripping expression only starts with literal " or //, so ordinary
# colon-bearing lines have nothing to strip. Preserve concatenation whenever
# an opener is present, even if the original marker is split by quoted text.
python3 -B - "$scripts" <<'PY'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

with patch.object(growth.re, "sub", wraps=growth.re.sub) as strip:
    for line, expected in (
        ("includeStdlib: true", 1), ("let item: Int = 1", 0),
        ("includeStdlib: true; includeStdlib: true", 2),
        ("π: includeStdlib: true / x", 1),
    ):
        assert growth.stdlib_opt_in_count(line) == expected, line
    assert strip.call_count == 0, strip.call_count
    for line, expected in (
        ('include""Stdlib: true', 1), ('includeStdlib: t""rue', 1),
        ('"includeStdlib: true"', 0), ('// includeStdlib: true', 0),
        ('"unfinished includeStdlib: true', 1),
        ("includeStdlib: true // ignored", 1),
    ):
        assert growth.stdlib_opt_in_count(line) == expected, line
    assert strip.call_count == 6, strip.call_count
print("PASS ordinary colon-bearing opt-in checks skip identity stripping")
PY

# Triple literal bodies must stop at the first exact delimiter even when the
# suffix fails; the run-based regex avoids per-character backtracking storage.
python3 -B - "$scripts" <<'PYTEST'
import itertools
import random
import re
import sys
import tracemalloc

sys.path.insert(0, sys.argv[1])
import check_test_growth as growth

chunk = r'(?:[^"]*"(?!""))*[^"]*'
reference_body = r'(?:(?!""")[\s\S])*'
reference = tuple(re.compile(pattern.pattern.replace(chunk, reference_body), pattern.flags)
                  for pattern in growth.INLINE_WRAPPERS)

def wrapper(kotlin, expected, *, variable=False, suffix=""):
    opening = '@Test func sample() throws {\n'
    if variable:
        return opening + ' let source = """' + kotlin + '"""\n try assertKotlinOutput(source, expected: ' + expected + ')\n}\n' + suffix
    return opening + ' try assertKotlinOutput("""' + kotlin + '""", expected: ' + expected + ')\n}\n' + suffix

def captures(patterns, source):
    return [[(match.span(), match.groupdict(), match[0]) for match in pattern.finditer(source)] for pattern in patterns]

for size in range(7):
    for parts in itertools.product(('a', '"', '\n'), repeat=size):
        payload = "".join(parts)
        for variable in (False, True):
            for source in (wrapper(payload, '"""' + payload + '"""', variable=variable),
                           wrapper(payload, '"ordinary"', variable=variable),
                           wrapper(payload, '"""' + payload + '"""', variable=variable).replace("expected:", "bad:"),
                           wrapper(payload, '"""' + payload + '"""', variable=variable)[:-5]):
                assert captures(growth.INLINE_WRAPPERS, source) == captures(reference, source), repr(source)

rng = random.Random(29)
pieces = ['a', '"', '""', '"""', '\\', '\n', '\r', 'π🚋', ' ', '//', 'fun main() {}', '}']
for _ in range(3000):
    kotlin = "".join(rng.choices(pieces, k=rng.randrange(60)))
    expected = '"""' + "".join(rng.choices(pieces, k=rng.randrange(30))) + '"""'
    source = wrapper(kotlin, expected, variable=rng.choice((False, True)), suffix=wrapper("next", '""'))
    assert captures(growth.INLINE_WRAPPERS, source) == captures(reference, source), repr(source)

# Input is allocated before tracing. A long nonquote run requires only a
# small fixed regex workspace, even when the first delimiter's suffix fails.
for source in (wrapper("x" * 200000, '"ok"'),
               wrapper("x" * 200000, '"ok"').replace("expected:", "bad:"),
               wrapper("ok", '"""' + "x" * 200000 + '"""'),
               '@Test func sample() throws {\n try assertKotlinOutput("""' + "x" * 200000):
    tracemalloc.start()
    list(growth.INLINE_WRAPPERS[0].finditer(source))
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    assert peak < 4 * 1024 * 1024, peak
print("PASS triple literal matching preserves first delimiter and bounds nonquote-run regex allocation")
PYTEST

# Git C-quotes paths with non-ASCII bytes, quotes, backslashes, or control
# characters. Exercise the public CLI against real commits, not a fabricated
# patch header, and ensure decoded control characters cannot add log lines.
python3 -B - "$scripts" <<'PYTEST'
from pathlib import Path
import subprocess
import sys
import tempfile

script = Path(sys.argv[1]) / "check_test_growth.py"
with tempfile.TemporaryDirectory() as temp:
    repo = Path(temp)
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=repo, text=True)
    def put(name, content):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")
    def advisory(base):
        return subprocess.check_output([sys.executable, str(script), base], cwd=repo, text=True)

    git("init", "-q")
    git("config", "user.email", "test@example.invalid")
    git("config", "user.name", "Test fixture")
    git("config", "commit.gpgsign", "false")
    git("config", "core.quotePath", "true")
    git("commit", "-q", "--allow-empty", "-m", "base")
    base = git("rev-parse", "HEAD").strip()
    ordinary = "Tests/CompilerCoreTests/ASCII.swift"
    unicode_src = "Tests/CompilerCoreTests/日本語.swift"
    spaced = "Tests/CompilerCoreTests/has space.swift"
    pin = "Tests/CompilerCoreKIRLoweringTests/tab\tname.swift"
    wrapper = 'Tests/CompilerBackendTests/quote"slash\\.swift'
    plain_case = "Scripts/diff_cases/ordinary.kt"
    unicode_case = "Scripts/diff_cases/日本語.kt"
    control_case = "Scripts/diff_cases/line\n::error::fixture.kt"
    separator_case = "Scripts/diff_cases/line\u2028separator.kt"

    for path in (ordinary, unicode_src, spaced,
                 "Tests/CompilerCoreTests/Fixtures/日本語.swift"):
        put(path, "let ctx = fixture(includeStdlib: true)\n")
    put(pin, '#expect(callees.contains("kk_simple"))\n')
    put(wrapper, '@Test func pure() throws {\n let source = try diffCaseSource("pure.kt")\n'
                 ' try assertKotlinOutput(source, expected: "ok")\n}\n')
    for path in (plain_case, unicode_case, control_case, separator_case):
        put(path, "fun main() { println(1) }\n")
    git("add", "Tests", "Scripts")
    git("commit", "-qm", "add fixtures")
    patch = git("diff", "--unified=0", base, "HEAD")
    assert '+++ "b/' in patch and '+ b/' in patch, patch

    output = advisory(base)
    lines = output.splitlines()
    assert len(lines) == 7, output
    assert sum("Net stdlib opt-in growth: +3" in line for line in lines) == 1, output
    assert any(line.startswith(pin.replace("\t", "\\t") + ":1: warning: Positive runtime-symbol") for line in lines), output
    assert any(line.startswith(wrapper + ":1: warning: New simple stdout-only") for line in lines), output
    for path in (plain_case, unicode_case, control_case.replace("\n", "\\n"),
                 separator_case.replace("\u2028", "\\u2028")):
        assert any(line.startswith(path + ":1: warning: New small ordinary") for line in lines), (path, output)
    assert not any(line.startswith("::error::") for line in lines), output
    assert not advisory("HEAD")

    # Override only the diff command; repository configuration is untouched.
    git("config", "core.quotePath", "false")
    assert advisory(base) == output
    assert git("config", "core.quotePath").strip() == "false"

    # Pure rename has no new coverage and a quoted removed opt-in must balance
    # a different unquoted addition, not show a spurious net increase.
    git("mv", wrapper, "Tests/CompilerBackendTests/移動.swift")
    git("commit", "-qm", "rename")
    assert not advisory("HEAD^")
    git("rm", unicode_src)
    put("Tests/CompilerCoreTests/replacement.swift",
        "let different = fixture(includeStdlib: true)\n")
    git("add", "Tests")
    git("commit", "-qm", "replace")
    assert not advisory("HEAD^")
print("PASS Git quoted advisory paths preserve counts, source reads, exclusions, renames and safe logs")
PYTEST

# Git hunk coordinates are LF-delimited, even when source contains Unicode
# separators or a bare CR. A CRLF source wrapper still matches normally.
python3 -B - "$scripts" <<'PYTEST'
from pathlib import Path
import subprocess
import sys
import tempfile

scripts = Path(sys.argv[1])
sys.path.insert(0, str(scripts))
import check_test_growth as growth

with tempfile.TemporaryDirectory() as temp:
    repo = Path(temp)
    def git(*args):
        return subprocess.check_output(["git", *args], cwd=repo).decode("utf-8")
    def put(name, text):
        path = repo / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(text.encode("utf-8"))

    git("init", "-q")
    git("config", "user.email", "test@example.invalid")
    git("config", "user.name", "Test fixture")
    git("config", "commit.gpgsign", "false")
    git("config", "core.autocrlf", "false")
    pin = 'Tests/CompilerCoreKIRLoweringTests/Pin "日本".swift'
    wrapper = 'Tests/CompilerBackendTests/Wrapper Ω.swift'
    # These are physical Git lines; use literal separator/control characters
    # inside harmless comment text. Long comments also cross the chunk size.
    old_comment = "// old\u2028 // retained before deletion"
    new_comment = "// " + "x" * 70000 + "\u2028 // separator\r // bare CR\u2029 // paragraph"
    old_opt_in = "let old = fixture(includeStdlib: true)"
    new_pin = '#expect(callees.contains("kk_simple"))'
    put(pin, old_comment + "\n" + old_opt_in + "\n")
    git("add", "Tests")
    git("commit", "-qm", "base")
    base = git("rev-parse", "HEAD").strip()
    put(pin, new_comment + "\n" + new_pin + "\n")
    wrapper_lines = ["// before\u2028 // separator-safe\r // bare CR", "@Test", "func pure() throws {",
                     ' let source = try diffCaseSource("pure.kt")', ' try assertKotlinOutput(source, expected: "ok")', "}"]
    put(wrapper, "\r\n".join(wrapper_lines) + "\r\n")
    # Balance the removed opt-in. The advisory should neither report a net
    # increase nor miss the two real additions due to shifted line numbers.
    put("Tests/CompilerCoreTests/Replacement.swift", "let new = fixture(includeStdlib: true)\n")
    git("add", "Tests")
    git("commit", "-qm", "physical source lines")
    diff = git("-c", "core.quotePath=true", "diff", "--unified=0", base, "HEAD")
    assert "@@ -1,2 +1,2 @@" in diff and "@@ -0,0 +1,6 @@" in diff
    rows = list(growth.changed_lines(diff))
    assert [row for row in rows if row[1] == pin] == [
        ("-", pin, 1, old_comment), ("-", pin, 2, old_opt_in),
        ("+", pin, 1, new_comment), ("+", pin, 2, new_pin),
    ], [(sign, path, line) for sign, path, line, _ in rows]
    assert [row for row in rows if row[1] == wrapper] == [
        ("+", wrapper, i + 1, text) for i, text in enumerate(wrapper_lines)
    ]
    output = subprocess.check_output([sys.executable, str(scripts / "check_test_growth.py"), base], cwd=repo, text=True)
    lines = output.splitlines()
    assert len(lines) == 2, output
    assert any(line.startswith(pin + ":2: warning: Positive runtime-symbol") for line in lines), output
    assert any(line.startswith(wrapper + ":2: warning: New simple stdout-only") for line in lines), output
print("PASS real Git LF hunk coordinates preserve Unicode/control source content, CRLF wrappers and quoted paths")
PYTEST
