#!/usr/bin/env bash
# Compare resolved directives without rescanning unchanged singleton sources.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
from unittest.mock import patch
sys.path.insert(0, "Scripts")
import merge_lean_domains as planner

def source(stem, text):
    return planner.Source(f"ParserProofs/Runtime/{stem}.lean", text, True)

first = source("First", "namespace First\n-- @describe word\ndef run := 1\nend First\n")
second = source("Second", "namespace Second\n-- @describe scalar\ndef run := 2\nend Second\n")
left = source("MergeLeft", "namespace MergeLeft\n-- @describe word\ndef run := 3\nend MergeLeft\n")
right = source("MergeRight", "namespace MergeRight\n-- @describe scalar\ndef run := 4\nend MergeRight\n")
merged = planner.Bin([left, right], "MergeBoth")
bins = [planner.Bin([first], first.stem), merged, planner.Bin([second], second.stem)]
sources = [first, second, left, right]
mapping = planner.module_map_for(bins)
rendered = {merged.rel: planner.render(merged, mapping)}
with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
    planner.check_plan(sources, bins, mapping, rendered)
    calls = [call.args for call in scan.call_args_list]
    assert calls.count((first.text, first.stem)) == 1, calls
    assert calls.count((second.text, second.stem)) == 1, calls
    assert calls.count((rendered[merged.rel], merged.name)) == 1, calls
    assert calls.index((first.text, first.stem)) < calls.index((second.text, second.stem))
# A different singleton stem changes its implicit directive name; the
# original verification must still reject that change with its diagnosis.
renamed = planner.Bin([first], "Renamed")
with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
    try:
        planner.check_plan([first], [renamed], planner.module_map_for([renamed]), {})
    except SystemExit as error:
        assert str(error) == ("resolved @describe set changed lost=['word ParserProofs.Runtime.First.run'] "
                              "gained=['word ParserProofs.Runtime.Renamed.run']"), error
    else:
        raise AssertionError("renamed implicit directive accepted")
    assert (first.text, "Renamed") in [call.args for call in scan.call_args_list]
# A singleton not present in the source inventory has no stored list.
# Even an empty source must retain the original fallback scan.
empty = source("Empty", "")
empty_bin = planner.Bin([empty], empty.stem)
with patch.object(planner, "describe_names", wraps=planner.describe_names) as scan:
    planner.check_plan([], [empty_bin], planner.module_map_for([empty_bin]), {})
    assert [call.args for call in scan.call_args_list] == [(empty.text, empty.stem)]
print("Lean runtime singleton describe lists reused; rendered and renamed paths still scanned")
PY
