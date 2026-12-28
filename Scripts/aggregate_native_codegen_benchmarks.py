#!/usr/bin/env python3
"""Aggregate independent matched Native producer observations, not causal gains."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import statistics
import sys

sys.dont_write_bytecode = True
from compare_native_codegen_benchmarks import check, compare, decode_receipt, require_regular_input


CONTROL_KEYS = ("provenance", "host", "profile", "target", "jobs", "opt",
                "sema_serial", "compiler_environment_controls")


def file_digest(path):
    require_regular_input(path)
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def input_snapshot(path):
    path = path.resolve(strict=True)
    stderr = path.parent / "stderr.log"
    require_regular_input(path)
    raw = path.read_bytes()
    receipt = decode_receipt(raw)
    return path, receipt, {
        "receipt_sha256": hashlib.sha256(raw).hexdigest(),
        "stderr_sha256": file_digest(stderr),
    }


def claim_unique(path, seen, label):
    # Resolve available aliases and reject hardlinks as well as lexical reuse.
    path = path.resolve()
    check(path not in seen["paths"], f"reused {label} path: {path}")
    seen["paths"].add(path)
    if path.exists():
        info = path.stat()
        identity = (info.st_dev, info.st_ino)
        check(identity not in seen["inodes"], f"reused {label} file/directory identity: {path}")
        seen["inodes"].add(identity)
    return path


def claim_trial(path, receipt, snapshot, seen):
    claim_unique(path, seen["receipt"], "receipt")
    claim_unique(path.parent / "stderr.log", seen["stderr"], "phase log")
    artifact = Path(receipt["argv"][-1])
    cache = Path(receipt["runtime_cache"]["path"])
    check(artifact.is_absolute() and cache.is_absolute(),
          "recorded output and cache paths must be absolute")
    # The single-pair validator checks the output/cache relationship. Reserve
    # both identities across *all* legs, including archived receipt copies.
    output_dir = artifact.parent.resolve()
    check(not any(output_dir.is_relative_to(old) or old.is_relative_to(output_dir)
                  for old in seen["output"]["paths"]),
          f"overlapping recorded output directories: {output_dir}")
    claim_unique(output_dir, seen["output"], "output directory")
    cache_path = claim_unique(cache, seen["cache"], "fresh runtime cache")
    check(not any(cache_path.is_relative_to(old) or old.is_relative_to(cache_path)
                  for old in seen["cache"]["paths"] if old != cache_path),
          f"overlapping recorded fresh runtime caches: {cache_path}")
    return {
        "receipt": str(path),
        **snapshot,
        "recorded_output_directory": str(artifact.parent),
        "recorded_runtime_cache": str(cache),
    }


def summary(values):
    present = [value for value in values if value is not None]
    check(all(type(value) in (int, float) and math.isfinite(value) for value in present),
          "nonfinite trial metric")
    if not present:
        return {"count": 0, "median": None, "min": None, "max": None}
    median = statistics.median(present)
    check(math.isfinite(median), "nonfinite trial median")
    return {"count": len(present), "median": median, "min": min(present), "max": max(present)}


def summarize_section(reports, name):
    keys = reports[0][name].keys()
    check(all(report[name].keys() == keys for report in reports),
          "different metric/phase sets across pairs: " + name)
    return {key: {
        column: summary([report[name][key][column] for report in reports])
        for column in ("serial", "capped", "change_percent")
    } for key in keys}


def aggregate(pairs):
    check(len(pairs) >= 3, "at least three completed matched pairs required")
    seen = {name: {"paths": set(), "inodes": set()}
            for name in ("receipt", "stderr", "output", "cache")}
    reports = []
    trials = []
    baseline_controls = None
    previous_order = None
    for order, serial_arg, capped_arg in pairs:
        check(order in ("serial-first", "capped-first"), "invalid declared pair order")
        check(previous_order != order, "declare alternating serial-first/capped-first pair order")
        previous_order = order
        serial, before, before_snapshot = input_snapshot(Path(serial_arg))
        capped, after, after_snapshot = input_snapshot(Path(capped_arg))
        # Reuse the existing strict single-pair validator without weakening
        # its provenance, cache, timing, argv, resource or phase checks.
        report = compare(serial, capped)
        for receipt in (before, after):
            check(receipt.get("receipt_stage", "finalized") == "finalized"
                  and receipt.get("input_identity_unchanged", True) is True,
                  "incomplete or changed-input producer receipt")
        for path, snapshot in ((serial, before_snapshot), (capped, after_snapshot)):
            check(file_digest(path) == snapshot["receipt_sha256"]
                  and file_digest(path.parent / "stderr.log") == snapshot["stderr_sha256"],
                  f"receipt or phase log changed during validation: {path}")
        controls = {key: before[key] for key in CONTROL_KEYS}
        controls.update({key: after[key] for key in ("codegen_jobs_requested", "codegen_jobs_effective")})
        if baseline_controls is None:
            baseline_controls = controls
        else:
            for key, value in controls.items():
                check(value == baseline_controls[key], "mismatched across-pair input/control: " + key)
        trials.append({
            "declared_order": order,
            "serial": claim_trial(serial, before, before_snapshot, seen),
            "capped": claim_trial(capped, after, after_snapshot, seen),
        })
        reports.append(report)

    return {
        "comparison": "aggregate of matched recorded observations; not a causal speedup",
        "ordering": "caller-declared alternating order; actual chronology and host load not verified",
        "pairs": len(reports),
        "frontend_jobs": reports[0]["frontend_jobs"],
        "codegen_jobs_requested": reports[0]["codegen_jobs_requested"],
        "codegen_jobs_effective": reports[0]["codegen_jobs_effective"],
        "process": summarize_section(reports, "process"),
        "top_level_phase_seconds": summarize_section(reports, "top_level_phase_seconds"),
        "trials": trials,
        "product_equivalence_verified": False,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pair", nargs=3, action="append", required=True,
                        metavar=("ORDER", "SERIAL_RECEIPT", "CAPPED_RECEIPT"),
                        help="declare run order (serial-first/capped-first), then always serial and capped receipt")
    args = parser.parse_args()
    try:
        print(json.dumps(aggregate(args.pair), indent=2, allow_nan=False))
    except (ValueError, OSError, KeyError, TypeError, IndexError, OverflowError, RuntimeError) as error:
        print(f"aggregate_native_codegen_benchmarks: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
