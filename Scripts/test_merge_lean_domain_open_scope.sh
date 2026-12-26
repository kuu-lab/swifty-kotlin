#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
sys.path.insert(0, "Scripts")
from merge_lean_domains import Source, Bin, build_plan, pack, project_deps, quotient_has_cycle, scan_decls
# Lean accepts implicitly closed namespaces/sections at EOF of a standalone
# module, but appending another source under an explicit wrapper leaks scope.
open_namespace = "namespace Alpha\ndef value := 1\n"
open_section = "section\nvariable (n : Nat)\ndef value := n\n"
balanced_a = "namespace Alpha\ndef value := 1\nend Alpha\n"
balanced_b = "namespace Beta\ndef value := 2\nend Beta\n"
assert scan_decls(open_namespace) is None
assert scan_decls(open_section) is None
assert scan_decls(balanced_a) == {(("Alpha",), "value")}
assert scan_decls(balanced_b) == {(("Beta",), "value")}
def source(name, text):
    return Source(f"ParserProofs/{name}.lean", text, False)
assert len(pack([source("AlphaOpen", open_namespace), source("Beta", balanced_b)], {})) == 2
assert len(pack([source("AlphaSection", open_section), source("Beta", balanced_b)], {})) == 2
assert len(pack([source("Alpha", balanced_a), source("Beta", balanced_b)], {})) == 1
# The real planner uses pack's namespace gate, including namespace prefixes,
# imports and unscannable declarations; these must never need a later ejection.
cohort = [
    source("DomainAlpha", balanced_a),
    source("DomainBeta", balanced_b),
    source("DomainDuplicate", balanced_a),
    source("DomainOpen", open_namespace),
    source("DomainPrefix", "namespace Alpha.Nested\ndef other := 3\nend Alpha.Nested\n"),
    source("DomainImport", "import Init\n" + balanced_b),
]
assert cohort[4].decls == {(("Alpha", "Nested"), "other")}
bins, notes = build_plan(cohort)
assert not notes, notes
actual = sorted(tuple(item.stem for item in bin.files) for bin in bins)
assert actual == [
    ("DomainAlpha", "DomainBeta"),
    ("DomainDuplicate",),
    ("DomainImport",),
    ("DomainOpen",),
    ("DomainPrefix",),
], actual
a, b = cohort[:2]
singletons = [Bin([a], a.stem), Bin([b], b.stem)]
assert not quotient_has_cycle(project_deps([a, b]), singletons)
assert quotient_has_cycle({a.module: {b.module}, b.module: {a.module}}, singletons)
assert not quotient_has_cycle({a.module: {b.module}, b.module: set()}, singletons)
print("Unclosed standalone Lean scopes stay isolated during domain merges")
PY
