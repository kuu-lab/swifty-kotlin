#!/usr/bin/env python3
"""Compare successful, otherwise identical serial/capped Native producer receipts.

Use receipts from benchmark_native_stdlib.py on the same physical host, with
explicit --jobs, --llvm-library and fresh runtime caches. The second invocation
must add --codegen-parallel --codegen-jobs N and change only its output directory.
This reports one A/B observation; it does not verify product equivalence, host
load, the dynamic loader, or establish a causal speedup. Repeat matched runs and
verify both produced archives with the same Kotlin oracle separately.
Linux receipts must include the observed inherited CPU affinity; regenerate
older Linux receipts without it. Affinity does not establish CPU quota or load.
"""

import argparse
import errno
import hashlib
import json
import math
import os
from pathlib import Path
import re
import stat
import sys


def check(condition, message):
    if not condition:
        raise ValueError(message)


def digest(value):
    return isinstance(value, str) and re.fullmatch(r"[0-9a-f]{64}", value)


def require_regular_input(path):
    mode = path.stat().st_mode
    if stat.S_ISDIR(mode):
        # Preserve the diagnostic of the original open/read operation.
        raise IsADirectoryError(errno.EISDIR, os.strerror(errno.EISDIR), str(path))
    check(stat.S_ISREG(mode), f"Native benchmark input must be a regular file: {path}")


def read_phases(path):
    require_regular_input(path)
    text = path.read_text()
    marker = "===== Phase Timing Summary ====="
    # Match exactly the boundaries recognized by str.splitlines(), without
    # allocating every warning or tail line. Read/decode the full log first.
    line_breaks = "\n\r\v\f\x1c\x1d\x1e\x85\u2028\u2029"
    marker_count, marker_end, pos = 0, 0, 0
    while (start := text.find(marker, pos)) >= 0:
        end = start + len(marker)
        if ((start == 0 or text[start - 1] in line_breaks)
                and (end == len(text) or text[end] in line_breaks)):
            marker_count += 1
            marker_end = end
        pos = start + 1
    check(marker_count == 1, "expected exactly one phase summary")
    rows = {}
    for logical_line in re.compile(r"[^\n\r\v\f\x1c-\x1e\x85\u2028\u2029]+").finditer(text, marker_end):
        # The nonempty logical line must end with the regex's literal %.
        # Skip unrelated diagnostics before copying or matching their text.
        if text[logical_line.end() - 1] != "%":
            continue
        line = logical_line[0]
        # Keep top-level rows only: nested/accumulated measurements can overlap.
        match = re.fullmatch(r"(\S.*?)\s+(\d+\.\d+)\s+\d+\.\d+%", line)
        if match is None:
            continue
        name, millis = match.groups()
        check(name not in rows, "duplicate phase: " + name)
        rows[name] = float(millis) / 1000
        if name == "TOTAL":
            break
    required = {"LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR",
                "Lowerings", "Codegen", "Link", "TOTAL"}
    check(required <= rows.keys(), "incomplete Native phase summary")
    check(all(math.isfinite(value) for value in rows.values()), "non-finite Native phase timing")
    check(rows["TOTAL"] > 0 and math.isclose(
        sum(value for name, value in rows.items() if name != "TOTAL"),
        rows["TOTAL"], abs_tol=len(rows) * 0.00001
    ), "Native phase total does not match top-level rows")
    return rows


def _unique_receipt_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate Native producer receipt key: {key!r}")
        result[key] = value
    return result


def decode_receipt(data):
    return json.loads(data, object_pairs_hook=_unique_receipt_object)


def load(path, parallel):
    require_regular_input(path)
    receipt = decode_receipt(path.read_text())
    check(type(receipt["schema"]) is int and receipt["schema"] == 1
          and receipt["mode"] == "stdlib-producer"
          and receipt["success"] is True and type(receipt["exit_code"]) is int and receipt["exit_code"] == 0
          and receipt["artifact_present"] is True and receipt["phase_summary_present"] is True
          and receipt["phase_timing"] is True, "not a successful timed Native producer")
    check(receipt["frontend_jobs_mode"] == "explicit" and receipt["incremental"] is False,
          "explicit frontend jobs and no incremental compilation required")
    check(receipt["runtime_cache"]["mode"] == "fresh", "fresh runtime cache required")
    check(receipt["profile"] == "full", "full stdlib profile required")
    host = receipt["host"]
    check(host["os"] in ("Darwin", "Linux") and host["release"] and host["arch"]
          and type(host["logical_cpus"]) is int and host["logical_cpus"] > 0,
          "incomplete host identity")
    if host["os"] == "Linux":
        affinity = host.get("cpu_affinity")
        check(isinstance(affinity, list) and affinity
              and all(type(cpu) is int and cpu >= 0 for cpu in affinity)
              and affinity == sorted(set(affinity)),
              "missing or invalid Linux CPU affinity; record new receipts")
    controls = receipt["compiler_environment_controls"]
    check(isinstance(controls, dict) and all(
        isinstance(value, str) and re.fullmatch(r"[0-9]{1,10}", value)
        for value in controls.values()
    ), "ambiguous compiler environment controls")
    provenance = receipt["provenance"]
    check(provenance["package_dirty"] is False
          and re.fullmatch(r"[0-9a-f]{40}", provenance["compiler_revision"])
          and provenance["package_head"] == provenance["compiler_revision"]
          and provenance["compiler_build"] and provenance["package_root"],
          "package must be clean and revision must match compiler")
    for name in ("compiler", "declared_stdlib_resources", "declared_lean_library",
                 "llvm_library_override"):
        check(provenance[name]["path"] and digest(provenance[name]["sha256"]),
              "missing declared identity: " + name)
    artifact_digest = receipt["artifact_identity"]["sha256"]
    check(digest(artifact_digest), "missing artifact identity")
    # Older receipts did not distinguish an existing empty output file.
    check(artifact_digest != hashlib.sha256(b"").hexdigest()
          and receipt.get("artifact_nonempty", True) is True,
          "empty benchmark artifact")
    jobs = receipt["jobs"]
    check(type(jobs) is int and jobs > 1, "expected more than one explicit frontend worker")
    cap = receipt.get("codegen_jobs_requested")
    check(receipt.get("codegen_serial_partitions", False) is False,
          "serial library partitions are not the monolithic same-compiler baseline")
    check(receipt["codegen_parallel"] is parallel, "expected serial baseline then parallel candidate")
    if parallel:
        check(type(cap) is int and cap > 1
              and type(receipt["codegen_jobs_effective"]) is int
              and receipt["codegen_jobs_effective"] == min(jobs, cap),
              "expected an explicit parallel worker cap greater than one")
    else:
        check(cap is None and type(receipt.get("codegen_jobs_effective", 1)) is int
              and receipt.get("codegen_jobs_effective", 1) == 1,
              "baseline must be uncapped serial Codegen")
    argv = [provenance["compiler"]["path"], "--no-incremental",
            "-" + receipt["opt"], "-Xfrontend", f"jobs={jobs}",
            "-Xfrontend", "time-phases"]
    if receipt["sema_serial"]:
        argv += ["-Xfrontend", "sema-serial"]
    if parallel:
        argv += ["-Xfrontend", "codegen-parallel", "-Xfrontend", f"codegen-jobs={cap}"]
    if receipt["target"] != "compiler-host-default":
        argv += ["--target", receipt["target"]]
    argv += ["--stdlib-only", "--profile", "full", "--emit", "library", "-o"]
    output = Path(receipt["argv"][-1])
    check(receipt["argv"] == argv + [str(output)]
          and output.name == "KSwiftKStdlib.kklib"
          and receipt["artifact_identity"]["path"] == str(output / "manifest.json")
          and receipt["runtime_cache"]["path"] == str(output.parent / "runtime-cache"),
          "argv, artifact, or fresh cache disagree with recorded controls")
    check(receipt["stderr"] == "stderr.log", "unexpected stderr path")
    metrics = {}
    for key in ("wall_seconds", "user_cpu_seconds", "system_cpu_seconds", "peak_rss_bytes"):
        value = receipt[key]
        check(type(value) in (int, float) and math.isfinite(value)
              and value >= 0 and (value > 0 or key.endswith("cpu_seconds")),
              "invalid process metric: " + key)
        metrics[key] = value
    phases = read_phases(path.parent / "stderr.log")
    return receipt, metrics, phases


def compare(baseline_path, candidate_path):
    check(baseline_path.resolve() != candidate_path.resolve(), "distinct receipts required")
    baseline, before, before_phases = load(baseline_path, False)
    candidate, after, after_phases = load(candidate_path, True)
    for key in ("provenance", "host", "profile", "target", "jobs", "opt", "sema_serial",
                "compiler_environment_controls"):
        check(baseline[key] == candidate[key], "mismatched input/control: " + key)
    check(baseline["runtime_cache"]["path"] != candidate["runtime_cache"]["path"],
          "distinct fresh caches required")
    check(before_phases.keys() == after_phases.keys(), "different top-level phase sets")

    def rows(first, second):
        result = {}
        for key, value in first.items():
            change = (second[key] / value - 1) * 100 if value else None
            check(change is None or math.isfinite(change),
                  "non-finite benchmark change percentage: " + key)
            result[key] = {"serial": value, "capped": second[key], "change_percent": change}
        return result

    report = {
        "comparison": "one matched recorded observation; not a causal speedup",
        "frontend_jobs": baseline["jobs"],
        "codegen_jobs_requested": candidate["codegen_jobs_requested"],
        "codegen_jobs_effective": candidate["codegen_jobs_effective"],
        "process": rows(before, after),
        "top_level_phase_seconds": rows(before_phases, after_phases),
        "product_equivalence_verified": False,
    }
    # Apply the aggregate verifier's existing finalization/input contract
    # to single-pair comparisons too. Check after all previous validations
    # (including report arithmetic) to retain their error precedence.
    # Older receipts may omit these fields, but explicit contradictions
    # must not produce a matched measurement.
    for receipt in (baseline, candidate):
        check(receipt.get("receipt_stage", "finalized") == "finalized"
              and receipt.get("input_identity_unchanged", True) is True,
              "incomplete or changed-input producer receipt")
    # Match the aggregate verifier's identity checks even for a single
    # pair. Archived paths need not exist, but lexical/physical aliases
    # of one fresh cache cannot represent two independent observations.
    serial_cache = Path(baseline["runtime_cache"]["path"])
    capped_cache = Path(candidate["runtime_cache"]["path"])
    try:
        aliased = (serial_cache.resolve() == capped_cache.resolve()
                   or (serial_cache.exists() and capped_cache.exists()
                       and serial_cache.samefile(capped_cache)))
    except RuntimeError as error:
        raise ValueError(f"unable to resolve fresh cache paths: {error}") from error
    check(not aliased, "distinct fresh caches required (aliased paths)")
    # These controls are fixed by the producer CLI, not arbitrary receipt
    # values. Check after existing validations to keep their diagnostics.
    for receipt in (baseline, candidate):
        check(receipt["opt"] in ("O0", "O1", "O2", "O3"),
              "invalid producer optimization level")
        check(type(receipt["sema_serial"]) is bool,
              "invalid producer sema_serial")
    # The aggregate verifier already reserves each phase log by resolved
    # path and inode. A single pair must not reuse one physical log either.
    serial_log = baseline_path.parent / "stderr.log"
    capped_log = candidate_path.parent / "stderr.log"
    try:
        resolved_serial, resolved_capped = serial_log.resolve(), capped_log.resolve()
    except RuntimeError as error:
        raise ValueError(f"unable to resolve phase log paths: {error}") from error
    check(resolved_serial != resolved_capped, f"reused phase log path: {resolved_capped}")
    check(not serial_log.samefile(capped_log),
          f"reused phase log file/directory identity: {resolved_capped}")
    # Match the recorder's explicit Native backend guard. Validate only after
    # every previous check so malformed receipts retain their original errors.
    for receipt in (baseline, candidate):
        target = receipt["target"]
        check(isinstance(target, str)
              and not any(name in target.lower() for name in ("wasm", "jvm")),
              "invalid producer Native target")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("serial_receipt", type=Path)
    parser.add_argument("capped_receipt", type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(compare(args.serial_receipt, args.capped_receipt), indent=2))
    except (ValueError, OSError, KeyError, TypeError, IndexError) as error:
        print(f"compare_native_codegen_benchmarks: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
