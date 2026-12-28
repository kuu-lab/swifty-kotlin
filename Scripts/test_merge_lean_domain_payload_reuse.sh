#!/usr/bin/env bash
# Preserve exact payload validation while avoiding repeated singleton scans.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
python3 -B - <<'PY'
import sys
from unittest.mock import patch
sys.path.insert(0, "Scripts")
import merge_lean_domains as planner

def source(stem, text, runtime=False):
    directory = "ParserProofs/Runtime" if runtime else "ParserProofs"
    return planner.Source(f"{directory}/{stem}.lean", text, runtime)

def singleton(value, name=None):
    return planner.Bin([value], name or value.stem)

first = source("First", "def first := 1\n")
second = source("Second", "def second := 2\n")
left = source("MergeLeft", "namespace Alpha\ndef left := 3\nend Alpha\n")
right = source("MergeRight", "namespace Beta\ndef right := 4\nend Beta\n")
merged = planner.Bin([left, right], "MergeBoth")
sources = [first, second, left, right]
# Different output order, including a renamed singleton, retains the
# original payload stem and must not skip the recomputed rendered body.
bins = [singleton(second), merged, singleton(first, "Renamed")]
mapping = planner.module_map_for(bins)
rendered = {merged.rel: planner.render(merged, mapping)}
with patch.object(planner, "payload", wraps=planner.payload) as scan:
    planner.check_plan(sources, bins, mapping, rendered)
    assert [call.args for call in scan.call_args_list] == [
        (item.text, item.stem, False) for item in sources
    ] + [(rendered[merged.rel], merged.name, False)], scan.call_args_list

def expect_mismatch(sources, bins, rendered, expected):
    try:
        planner.check_plan(sources, bins, planner.module_map_for(bins), rendered)
    except SystemExit as error:
        assert str(error) == expected, error
    else:
        raise AssertionError("payload mismatch accepted")

# A rendered output change preserves the original missing/added diagnostics.
changed = {merged.rel: rendered[merged.rel].replace("def left := 3", "def changed := 9")}
expect_mismatch(sources, bins, changed,
                "payload mismatch missing=1 ['def left := 3'] added=1 ['def changed := 9']")
# A singleton absent from the source inventory retains the original scan.
with patch.object(planner, "payload", wraps=planner.payload) as scan:
    expect_mismatch([first], [singleton(second)], {},
                    "payload mismatch missing=1 ['def first := 1'] added=1 ['def second := 2']")
    assert (second.text, second.stem, False) in [call.args for call in scan.call_args_list]
# If a direct checker caller supplies a different runtime flag, use the
# original payload transform for that flag instead of the stored result.
runtime = source("Runtime", "-- @describe word\ndef run := 1\n", True)
changed_flag = singleton(runtime)
changed_flag.layer = "proof"
with patch.object(planner, "payload", wraps=planner.payload) as scan:
    expect_mismatch([runtime], [changed_flag], {},
                    "payload mismatch missing=1 ['-- @describe word ParserProofs.Runtime.Runtime.run'] "
                    "added=1 ['-- @describe word']")
    assert (runtime.text, runtime.stem, False) in [call.args for call in scan.call_args_list]
# Pop the stored counter at its use; even a duplicate bin must still compare
# all output payload, retaining the original added-line diagnostic.
expect_mismatch([first], [singleton(first), singleton(first)], {},
                "payload mismatch missing=0 [] added=1 ['def first := 1']")
print("Lean domain payload singleton scans reused; merged and fallback diagnostics preserved")
PY
