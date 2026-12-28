#!/usr/bin/env bash
# Inventory and singleton validation use the same ordered import list.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
from unittest.mock import patch
sys.path.insert(0, "Scripts")
import merge_lean_domains as planner

def source(name, text):
    return planner.Source(f"ParserProofs/{name}.lean", text, False)

def singleton(value):
    return planner.Bin([value], value.stem)

first = source("First", "import Init\nimport ParserProofs.Second\nimport Init\ndef first := 1\n")
second = source("Second", "def second := 2\n")
left = source("MergeLeft", "namespace Alpha\ndef left := 1\nend Alpha\n")
right = source("MergeRight", "namespace Beta\ndef right := 2\nend Beta\n")
merged = planner.Bin([left, right], "MergeBoth")
bins = [singleton(first), singleton(second), merged]
mapping = planner.module_map_for(bins)
rendered = {merged.rel: planner.render(merged, mapping)}
assert first.imports == ["Init", "ParserProofs.Second", "Init"]
with patch.object(planner, "import_mods", wraps=planner.import_mods) as scan:
    planner.check_plan([first, second, left, right], bins, mapping, rendered)
    assert [call.args[0] for call in scan.call_args_list] == [rendered[merged.rel]], scan.call_args_list

# Missing singleton imports must still fail in the original source order,
# even though their stored import list avoids a second tokenization.
missing = source("Missing", "import ParserProofs.AbsentFirst\nimport ParserProofs.AbsentSecond\ndef missing := 0\n")
def expect_missing(sources, bins, rendered, diagnostic):
    try:
        planner.check_plan(sources, bins, planner.module_map_for(bins), rendered)
    except SystemExit as error:
        assert str(error) == diagnostic, error
    else:
        raise AssertionError("missing import accepted")
expect_missing([missing], [singleton(missing)], {},
               "ParserProofs/Missing.lean imports missing module ParserProofs.AbsentFirst")
# Rendered merged output can introduce a missing import without changing its
# declaration payload. It must still be scanned, not taken from a donor list.
changed = {merged.rel: "import ParserProofs.AbsentRendered\n" + rendered[merged.rel]}
expect_missing([first, second, left, right], bins, changed,
               "ParserProofs/MergeBoth.lean imports missing module ParserProofs.AbsentRendered")
print("Lean domain singleton imports reused; missing and rendered imports still checked")
PY
