#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

python3 - "$script_dir/compare_native_codegen_benchmarks.py" "$scratch" <<'PY'
import copy
import json
from pathlib import Path
import subprocess
import sys

script, scratch = map(Path, sys.argv[1:])
sha = "a" * 64
revision = "b" * 40
provenance = {
    "compiler": {"path": "/inputs/kswiftc", "sha256": sha},
    "compiler_revision": revision, "compiler_build": "release",
    "package_head": revision, "package_dirty": False, "package_root": "/inputs",
    "declared_stdlib_resources": {"path": "/inputs/Stdlib", "files": 10, "sha256": sha},
    "declared_lean_library": {"path": "/inputs/lean", "sha256": sha},
    "llvm_library_override": {"path": "/inputs/llvm", "sha256": sha},
}
common = {
    "schema": 1, "mode": "stdlib-producer", "provenance": provenance,
    "host": {"os": "Darwin", "release": "test", "arch": "arm64", "logical_cpus": 8},
    "profile": "full", "target": "compiler-host-default", "jobs": 8,
    "frontend_jobs_mode": "explicit", "incremental": False, "opt": "O0",
    "sema_serial": False, "phase_timing": True, "phase_summary_present": True,
    "success": True, "exit_code": 0, "artifact_present": True,
    "stderr": "stderr.log", "stdout": "stdout.log", "compiler_environment_controls": {},
    "wall_seconds": 10, "user_cpu_seconds": 9, "system_cpu_seconds": 1, "peak_rss_bytes": 100,
}


def receipt(name, parallel):
    directory = scratch / name
    directory.mkdir()
    output = directory / "KSwiftKStdlib.kklib"
    r = copy.deepcopy(common)
    r.update({
        "codegen_parallel": parallel, "codegen_jobs_requested": 2 if parallel else None,
        "codegen_jobs_effective": 2 if parallel else 1,
        "runtime_cache": {"mode": "fresh", "path": str(directory / "runtime-cache")},
        "artifact_identity": {"path": str(output / "manifest.json"), "sha256": sha},
        "argv": [provenance["compiler"]["path"], "--no-incremental", "-O0",
                 "-Xfrontend", "jobs=8", "-Xfrontend", "time-phases"]
                + (["-Xfrontend", "codegen-parallel", "-Xfrontend", "codegen-jobs=2"] if parallel else [])
                + ["--stdlib-only", "--profile", "full", "--emit", "library", "-o", str(output)],
    })
    if parallel:
        r.update({"wall_seconds": 8, "user_cpu_seconds": 10, "peak_rss_bytes": 150})
    return directory / "receipt.json", r


def summary(codegen):
    return (
        "unrelated log\n===== Phase Timing Summary =====\nPhase Time (ms) %\n---\n"
        + "".join(f"{phase}   100.00   1.0%\n"
                  for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Link"])
        + f"Codegen   {codegen:.2f}   90.0%\n  nested overlap  99999.00  200.0%\n"
        + f"---\nTOTAL   {codegen + 800:.2f}   100.0%\n"
    )


def write(path, data, log):
    path.write_text(json.dumps(data))
    (path.parent / "stderr.log").write_text(log)


before, baseline = receipt("serial", False)
after, candidate = receipt("capped", True)
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))


def run(first=before, second=after):
    return subprocess.run([sys.executable, str(script), str(first), str(second)],
                          capture_output=True, text=True)


result = run()
assert result.returncode == 0, result.stderr
report = json.loads(result.stdout)
assert report["frontend_jobs"] == 8 and report["codegen_jobs_effective"] == 2
assert report["product_equivalence_verified"] is False
assert abs(report["process"]["wall_seconds"]["change_percent"] + 20) < 1e-8
assert report["process"]["peak_rss_bytes"]["change_percent"] == 50
assert report["top_level_phase_seconds"]["Codegen"]["serial"] == 9
assert "nested overlap" not in report["top_level_phase_seconds"]
assert report["top_level_phase_seconds"]["TOTAL"]["capped"] == 7.8

# Finite operands can overflow either division or percentage multiplication.
for first, second in [(1e-300, 1e300), (1.0, 1e307)]:
    modified_before, modified_after = copy.deepcopy(baseline), copy.deepcopy(candidate)
    modified_before["wall_seconds"], modified_after["wall_seconds"] = first, second
    write(before, modified_before, summary(9000))
    write(after, modified_after, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (rejected.returncode, rejected.stdout)
    assert "non-finite benchmark change percentage: wall_seconds" in rejected.stderr

# The same arithmetic is used for finite phase values. Keep totals consistent.
for small, small_total, large in [
    ("0." + "0" * 299 + "1", "800.00", "9" * 300 + ".00"),
    ("1.00", "801.00", "9" * 308 + ".00"),
]:
    write(before, baseline, summary(9000).replace("9000.00", small).replace("9800.00", small_total))
    write(after, candidate, summary(7000).replace("7000.00", large).replace("7800.00", large))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (rejected.returncode, rejected.stdout)
    assert "non-finite benchmark change percentage: Codegen" in rejected.stderr

# The existing null policy for a zero baseline is unchanged for both domains.
zero_before = copy.deepcopy(baseline)
zero_before["user_cpu_seconds"] = 0
write(before, zero_before, summary(0))
write(after, candidate, summary(7000))
accepted = run()
assert accepted.returncode == 0, accepted.stderr
zero_report = json.loads(accepted.stdout)
assert zero_report["process"]["user_cpu_seconds"]["change_percent"] is None
assert zero_report["top_level_phase_seconds"]["Codegen"]["change_percent"] is None
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))

# Same logical CPU count does not imply the same allowed Linux CPU set.
linux_before, linux_after = copy.deepcopy(baseline), copy.deepcopy(candidate)
linux_host = {"os": "Linux", "release": "test", "arch": "x86_64", "logical_cpus": 8}
linux_before["host"] = dict(linux_host, cpu_affinity=[2, 3])
linux_after["host"] = dict(linux_host, cpu_affinity=[2, 3])
write(before, linux_before, summary(9000))
write(after, linux_after, summary(7000))
assert run().returncode == 0
for mask in ([4, 5], [3, 2], [2, 2], [True, 3], [-1, 3], [], None, "2,3"):
    modified = copy.deepcopy(linux_after)
    modified["host"]["cpu_affinity"] = mask
    write(after, modified, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (mask, rejected.stdout)
# Both legacy Linux receipts are ambiguous, even when their host fields agree.
linux_before["host"] = linux_after["host"] = linux_host
write(before, linux_before, summary(9000))
write(after, linux_after, summary(7000))
rejected = run()
assert rejected.returncode != 0 and rejected.stdout == "", rejected.stdout
assert "CPU affinity" in rejected.stderr
# Equal malformed masks must also be rejected, not merely compared for equality.
for mask in ([3, 2], [2, 2], [True, 3], [-1, 3], [], None, "2,3"):
    linux_before["host"] = dict(linux_host, cpu_affinity=mask)
    linux_after["host"] = dict(linux_host, cpu_affinity=mask)
    write(before, linux_before, summary(9000))
    write(after, linux_after, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (mask, rejected.stdout)
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))

# Fail closed on any missing timing, mismatched identity, changed control or
# invalid producer. Never print a partial comparison on rejection.
for key, value in [
    ("exit_code", 1), ("success", False), ("artifact_present", False),
    ("phase_summary_present", False), ("phase_timing", False),
    ("profile", "minimal"), ("opt", "O2"), ("jobs", 4),
    ("host", {"os": "Linux"}), ("compiler_environment_controls", {"KSWIFTK_STDLIB_JOBS": "2"}),
    ("compiler_environment_controls", {"KSWIFTK_STDLIB_JOBS": "non-numeric value set"}),
    ("codegen_jobs_requested", 0), ("codegen_jobs_effective", 8),
    ("wall_seconds", -1), ("peak_rss_bytes", None),
    ("runtime_cache", {"mode": "warm-explicit", "path": "/warm"}),
    ("argv", candidate["argv"][:-1]),
]:
    modified = copy.deepcopy(candidate)
    modified[key] = value
    write(after, modified, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (key, rejected.stdout)

for key, value in [
    ("compiler_build", "debug"), ("package_dirty", True), ("package_head", "c" * 40),
    ("declared_lean_library", {"path": "/inputs/lean", "sha256": "c" * 64}),
    ("llvm_library_override", {"path": "/inputs/llvm", "sha256": "c" * 64}),
]:
    modified = copy.deepcopy(candidate)
    modified["provenance"][key] = value
    write(after, modified, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (key, rejected.stdout)

for log in [
    "===== Phase Timing Summary =====\n",
    summary(7000).split("TOTAL")[0],
    summary(7000).replace("7800.00", "1.00"),
    summary(7000) + summary(7000),
]:
    write(after, candidate, log)
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", log

write(after, candidate, summary(7000))
assert run(before, before).returncode != 0
assert run(after, before).returncode != 0
assert run().returncode == 0
print("Matched Native Codegen benchmark comparison tests passed")
PY
