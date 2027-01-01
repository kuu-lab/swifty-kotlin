#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

python3 - "$script_dir/compare_native_codegen_benchmarks.py" "$scratch" <<'PY'
import copy
import json
import os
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

# The explicitly partitioned serial schedule is not the comparator baseline.
partitioned = copy.deepcopy(baseline)
partitioned["codegen_serial_partitions"] = True
write(before, partitioned, summary(9000))
assert "not the monolithic same-compiler baseline" in run().stderr
write(before, dict(baseline, codegen_serial_partitions=False), summary(9000))
assert run().returncode == 0
write(before, baseline, summary(9000))

# Distinct receipts/caches must also have distinct phase log identities.
# Copied equal bytes are still legitimate separate files; the pair is not
# intended to prove that independently recorded content is authentic.
serial_log = before.parent / "stderr.log"
capped_log = after.parent / "stderr.log"
saved_log = capped_log.read_bytes()
for kind in ("symlink", "hardlink"):
    capped_log.unlink()
    if kind == "symlink":
        capped_log.symlink_to(serial_log)
    else:
        os.link(serial_log, capped_log)
    rejected = run()
    assert rejected.returncode != 0 and not rejected.stdout, (kind, rejected)
    assert "reused phase log" in rejected.stderr, rejected.stderr
    # Existing earlier validation retains its diagnostic priority.
    before.write_text(json.dumps(dict(baseline, receipt_stage="started")))
    earlier = run()
    assert earlier.returncode != 0 and "incomplete or changed-input producer receipt" in earlier.stderr, earlier
    before.write_text(json.dumps(baseline))
capped_log.unlink()
capped_log.write_bytes(serial_log.read_bytes())
assert not serial_log.samefile(capped_log)
copied = run()
assert copied.returncode == 0, copied.stderr
assert json.loads(copied.stdout)["top_level_phase_seconds"]["TOTAL"]["change_percent"] == 0
capped_log.write_bytes(saved_log)
accepted = run()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, accepted.stderr

# Single-pair fresh cache identity must match the aggregate check.
# Distinct archived (absent) paths were already accepted above.
serial_cache = before.parent / "runtime-cache"
capped_cache = after.parent / "runtime-cache"
serial_cache.mkdir()
capped_cache.symlink_to(serial_cache, target_is_directory=True)
rejected = run()
assert rejected.returncode != 0 and not rejected.stdout, rejected.stdout
assert "distinct fresh caches required (aliased paths)" in rejected.stderr, rejected.stderr
# Earlier diagnostic order is unchanged even when paths alias.
write(before, dict(baseline, receipt_stage="started"), summary(9000))
rejected = run()
assert rejected.returncode != 0 and "incomplete or changed-input producer receipt" in rejected.stderr
write(before, baseline, summary(9000))
capped_cache.unlink()
serial_cache.rmdir()
# Two archived lexical spellings of the same cache are still aliases,
# even with no underlying filesystem entry.
changed = copy.deepcopy(candidate)
alias_output = before.parent / "not-present" / ".." / "KSwiftKStdlib.kklib"
changed["argv"][-1] = str(alias_output)
changed["artifact_identity"]["path"] = str(alias_output / "manifest.json")
changed["runtime_cache"]["path"] = str(alias_output.parent / "runtime-cache")
write(after, changed, summary(7000))
rejected = run()
assert rejected.returncode != 0 and not rejected.stdout
assert "distinct fresh caches required (aliased paths)" in rejected.stderr, rejected.stderr
write(after, candidate, summary(7000))
# The existing literal duplicate guard retains its original wording.
changed = copy.deepcopy(candidate)
changed["argv"][-1] = baseline["argv"][-1]
changed["artifact_identity"]["path"] = baseline["artifact_identity"]["path"]
changed["runtime_cache"]["path"] = baseline["runtime_cache"]["path"]
write(after, changed, summary(7000))
rejected = run()
assert rejected.returncode != 0 and rejected.stderr.rstrip().endswith("distinct fresh caches required"), rejected.stderr
write(after, candidate, summary(7000))
# A shared inode can have distinct resolved names. Use hardlinked
# placeholder files to exercise this identity branch portably; no claim
# that these placeholders are valid runtime cache directories.
serial_cache.write_text("identity fixture")
os.link(serial_cache, capped_cache)
rejected = run()
assert rejected.returncode != 0 and not rejected.stdout
assert "distinct fresh caches required (aliased paths)" in rejected.stderr, rejected.stderr
serial_cache.unlink()
capped_cache.unlink()
# Existing separate live or archived cache paths remain valid.
serial_cache.mkdir()
capped_cache.mkdir()
accepted = run()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == report
serial_cache.rmdir()
capped_cache.rmdir()
accepted = run()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == report
print("PASS distinct fresh cache path identities for single-pair comparisons")

# Duplicate decoded object names make even a last-value-valid receipt ambiguous.
for path in (before, after):
    raw = path.read_text()
    for duplicate in (
        '"success": false, ',
        r'"\u0073uccess": false, ',
    ):
        path.write_text("{" + duplicate + raw[1:])
        rejected = run()
        assert rejected.returncode != 0 and not rejected.stdout, rejected.stdout
        assert "duplicate Native producer receipt key" in rejected.stderr, rejected.stderr
    path.write_text(raw.replace('"provenance": {', '"provenance": {"package_dirty": true, ', 1))
    rejected = run()
    assert rejected.returncode != 0 and not rejected.stdout, rejected.stdout
    assert "duplicate Native producer receipt key" in rejected.stderr, rejected.stderr
    path.write_text(raw)
accepted = run()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, accepted.stderr

# The single-pair comparator must enforce the finalized/unchanged-input
# contract already enforced by the aggregate consumer. Existing legacy
# receipts omit these fields; valid explicit values are equivalent.
for side in ("serial", "capped"):
    for key, value in (("receipt_stage", "started"), ("receipt_stage", None),
                       ("input_identity_unchanged", False), ("input_identity_unchanged", None),
                       ("input_identity_unchanged", 1)):
        first, second = copy.deepcopy(baseline), copy.deepcopy(candidate)
        (first if side == "serial" else second)[key] = value
        write(before, first, summary(9000))
        write(after, second, summary(7000))
        rejected = run()
        assert rejected.returncode != 0 and rejected.stdout == "", (side, key, value, rejected.stdout)
        assert "incomplete or changed-input producer receipt" in rejected.stderr, rejected.stderr

for first, second in (
    (dict(baseline, receipt_stage="finalized", input_identity_unchanged=True), candidate),
    (baseline, dict(candidate, receipt_stage="finalized", input_identity_unchanged=True)),
    (dict(baseline, receipt_stage="finalized", input_identity_unchanged=True),
     dict(candidate, receipt_stage="finalized", input_identity_unchanged=True)),
):
    write(before, first, summary(9000))
    write(after, second, summary(7000))
    accepted = run()
    assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, accepted.stderr

# Producer argparse emits only O0...O3 and the boolean store_true value.
# Even a self-consistent argv cannot turn impossible controls into a
# matched producer observation.
def with_controls(receipt, opt, sema):
    value = copy.deepcopy(receipt)
    value["opt"] = opt
    value["sema_serial"] = sema
    value["argv"][2] = "-" + opt
    if sema:
        value["argv"][7:7] = ["-Xfrontend", "sema-serial"]
    return value

for opt, sema, message in (
    ("O999", False, "invalid producer optimization level"),
    ("", False, "invalid producer optimization level"),
    ("O0", 0, "invalid producer sema_serial"),
    ("O0", 1, "invalid producer sema_serial"),
    ("O0", "false", "invalid producer sema_serial"),
    ("O0", None, "invalid producer sema_serial"),
):
    write(before, with_controls(baseline, opt, sema), summary(9000))
    write(after, with_controls(candidate, opt, sema), summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and not rejected.stdout and message in rejected.stderr, (opt, sema, rejected.stdout, rejected.stderr)
# Python equality must not treat a boolean and a JSON integer as identical.
write(before, with_controls(baseline, "O0", False), summary(9000))
write(after, with_controls(candidate, "O0", 0), summary(7000))
rejected = run()
assert rejected.returncode != 0 and "invalid producer sema_serial" in rejected.stderr
# The now-merged cache-alias diagnostic also takes precedence.
serial_cache.mkdir()
capped_cache.symlink_to(serial_cache, target_is_directory=True)
write(before, with_controls(baseline, "O999", False), summary(9000))
write(after, with_controls(candidate, "O999", False), summary(7000))
rejected = run()
assert rejected.returncode != 0 and "distinct fresh caches required (aliased paths)" in rejected.stderr
capped_cache.unlink()
serial_cache.rmdir()
# Existing finalization and report controls take precedence.
write(before, dict(with_controls(baseline, "O999", False), receipt_stage="started"), summary(9000))
write(after, with_controls(candidate, "O999", False), summary(7000))
rejected = run()
assert rejected.returncode != 0 and "incomplete or changed-input producer receipt" in rejected.stderr
for opt in ("O0", "O1", "O2", "O3"):
    for sema in (False, True):
        write(before, with_controls(baseline, opt, sema), summary(9000))
        write(after, with_controls(candidate, opt, sema), summary(7000))
        accepted = run()
        assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, (opt, sema, accepted.stderr)
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))
print("PASS producer optimization/boolean control contract")

# The Native recorder refuses non-Native targets before invoking the producer.
# Even if every supplied target and argv field agrees, the pair cannot be valid.
def with_target(receipt, target):
    value = copy.deepcopy(receipt)
    value["target"] = target
    index = value["argv"].index("--stdlib-only")
    value["argv"][index:index] = ["--target", target]
    return value

for target in ("wasm32-unknown-wasi", "wasm32-unknown-js", "WASM64-unknown-WASI", "jvm", 7):
    write(before, with_target(baseline, target), summary(9000))
    write(after, with_target(candidate, target), summary(7000))
    rejected = run()
    assert rejected.returncode == 1 and not rejected.stdout, (target, rejected)
    assert "invalid producer Native target" in rejected.stderr, (target, rejected.stderr)
    assert "Traceback" not in rejected.stderr
# Retain the earlier physical log identity and receipt finalization diagnostics.
write(before, with_target(baseline, "jvm"), summary(9000))
write(after, with_target(candidate, "jvm"), summary(7000))
capped_log.unlink()
os.link(serial_log, capped_log)
rejected = run()
assert rejected.returncode != 0 and "reused phase log file/directory identity" in rejected.stderr
capped_log.unlink()
write(after, with_target(candidate, "jvm"), summary(7000))
write(before, dict(with_target(baseline, "jvm"), receipt_stage="started"), summary(9000))
rejected = run()
assert rejected.returncode != 0 and "incomplete or changed-input producer receipt" in rejected.stderr
for target in ("x86_64-unknown-linux-gnu", "arm64-apple-macosx"):
    write(before, with_target(baseline, target), summary(9000))
    write(after, with_target(candidate, target), summary(7000))
    accepted = run()
    assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, accepted.stderr
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))
accepted = run()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == report, accepted.stderr
print("PASS producer Native target contract and earlier diagnostic precedence")

# If a contradictory receipt also violates an existing checker, retain
# that earlier diagnostic rather than moving the new guard ahead of it.
first = dict(baseline, wall_seconds=1e-300, receipt_stage="started")
second = dict(candidate, wall_seconds=1e300, input_identity_unchanged=False)
write(before, first, summary(9000))
write(after, second, summary(7000))
rejected = run()
assert rejected.returncode != 0 and rejected.stdout == ""
assert "non-finite benchmark change percentage: wall_seconds" in rejected.stderr, rejected.stderr
write(before, dict(baseline, receipt_stage="started"), summary(9000) + summary(9000))
write(after, candidate, summary(7000))
rejected = run()
assert rejected.returncode != 0 and rejected.stdout == ""
assert "expected exactly one phase summary" in rejected.stderr, rejected.stderr
write(before, baseline, summary(9000))
write(after, dict(candidate, input_identity_unchanged=False, opt="O2"), summary(7000))
rejected = run()
assert rejected.returncode != 0 and rejected.stdout == ""
assert "argv, artifact, or fresh cache disagree" in rejected.stderr, rejected.stderr
write(before, baseline, summary(9000))
write(after, candidate, summary(7000))
print("PASS explicit finalization and unchanged-input controls, legacy defaults and error priority")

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

# Python bool and integral float equality must not stand in for actual
# integer receipt fields. Preserve the existing diagnostics and legacy serial default.
for side, key, value in [
    ("serial", "schema", True), ("serial", "schema", 1.0),
    ("capped", "schema", True), ("capped", "schema", 1.0),
    ("serial", "exit_code", False), ("serial", "exit_code", 0.0),
    ("capped", "exit_code", False), ("capped", "exit_code", 0.0),
    ("serial", "codegen_jobs_effective", True), ("serial", "codegen_jobs_effective", 1.0),
    ("capped", "codegen_jobs_effective", 2.0),
]:
    first, second = copy.deepcopy(baseline), copy.deepcopy(candidate)
    (first if side == "serial" else second)[key] = value
    write(before, first, summary(9000))
    write(after, second, summary(7000))
    rejected = run()
    assert rejected.returncode != 0 and rejected.stdout == "", (side, key, value, rejected.stdout)
    expected = ("not a successful timed Native producer" if key != "codegen_jobs_effective"
                else "baseline must be uncapped serial Codegen" if side == "serial"
                else "expected an explicit parallel worker cap greater than one")
    assert expected in rejected.stderr, rejected.stderr

legacy_before = copy.deepcopy(baseline)
del legacy_before["codegen_jobs_effective"]
write(before, legacy_before, summary(9000))
write(after, candidate, summary(7000))
assert run().returncode == 0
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

# Decimal syntax can still overflow float conversion to infinity.
overflow = "9" * 310 + ".00"
nonfinite = summary(7000).replace("7000.00", overflow).replace("7800.00", overflow)
write(after, candidate, nonfinite)
rejected = run()
assert rejected.returncode != 0 and rejected.stdout == "", (rejected.returncode, rejected.stdout)
assert "non-finite Native phase timing" in rejected.stderr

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
# The parser should keep exact splitlines semantics without allocating every
# line in a warning-heavy stderr file.
from unittest.mock import patch
sys.path.insert(0, str(script.parent))
from compare_native_codegen_benchmarks import read_phases

class ObservedLog(str):
    split_calls = 0

    def splitlines(self, *args, **kwargs):
        self.split_calls += 1
        return super().splitlines(*args, **kwargs)

log = ObservedLog(("warning: payload\n" * 10000) + summary(7000) + "tail\n")
fake_path = scratch / "fake"
fake_path.touch()
with patch.object(Path, "read_text", return_value=log):
    assert read_phases(fake_path)["TOTAL"] == 7.8
assert log.split_calls == 0, log.split_calls

phase_log = scratch / "phase.log"
marker = "===== Phase Timing Summary ====="
for separator in ("\n", "\r", "\r\n", "\v", "\f", "\x1c", "\x1d", "\x1e", "\x85", "\u2028", "\u2029"):
    phase_log.write_text(("prefix" + marker + separator
                         + summary(7000).replace("\n", separator)))
    assert read_phases(phase_log)["TOTAL"] == 7.8, repr(separator)
    phase_log.write_text(summary(7000).replace("\n", separator) + marker)
    try:
        read_phases(phase_log)
    except ValueError as exc:
        assert str(exc) == "expected exactly one phase summary"
    else:
        raise AssertionError("duplicate marker accepted after TOTAL")

# A nonempty row must end in the original fullmatch's literal percent.
# Include non-LF Unicode separators, malformed percent rows, nested rows,
# empty rows, valid trailing rows and a long irrelevant diagnostic.
import re
import random
import tracemalloc
rng = random.Random(24871)
regex = re.compile(r"(\S.*?)\s+(\d+\.\d+)\s+\d+\.\d+%")
ignored = ["", "warning: trailing % ", "  nested 1.0 2.0%", "Lex 1.0 2.0",
           "Lex 1.0 2.0% suffix", "%", "warnings without percent"]
for _ in range(2000):
    line = "".join(rng.choice("Lex012. %\t\u2003é") for _ in range(rng.randrange(80)))
    if regex.fullmatch(line) is None:
        ignored.append(line)
base_summary = summary(7000)
for separator in ("\n", "\r\n", "\v", "\x85", "\u2028"):
    # summary() starts with an unrelated prefix, so insert after exact marker.
    marker_end = base_summary.index(marker) + len(marker)
    text = (base_summary[:marker_end] + "\n" + "\n".join(ignored)
            + base_summary[marker_end:]).replace("\n", separator)
    phase_log.write_text(text)
    assert read_phases(phase_log)["TOTAL"] == 7.8
# Observe allocation after the complete log has been decoded.
marker_end = base_summary.index(marker) + len(marker)
diagnostic = "warning: " + "x " * 100000 + "end"
text = base_summary[:marker_end] + "\n" + diagnostic + base_summary[marker_end:]
with patch.object(Path, "read_text", return_value=text):
    tracemalloc.start()
    assert read_phases(phase_log)["TOTAL"] == 7.8
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
assert peak < 65536, peak
# Marker cardinality has priority over duplicate phase rows, even if the
# duplicate marker is after the first summary's TOTAL.
phase_log.write_text(marker + "\nLex 1.00 1.00%\nLex 1.00 1.00%\n" + summary(7000))
try:
    read_phases(phase_log)
except ValueError as exc:
    assert str(exc) == "expected exactly one phase summary"
else:
    raise AssertionError("duplicate marker/phase accepted")

# Reading the whole log must still detect malformed UTF-8 after valid TOTAL
# and retain the whole-file byte offset.
raw = summary(7000).encode() + b"x\n" * 10000
phase_log.write_bytes(raw + bytes([255]))
try:
    read_phases(phase_log)
except UnicodeDecodeError as exc:
    assert exc.start == len(raw) and exc.end == len(raw) + 1
else:
    raise AssertionError("invalid trailing UTF-8 accepted")

print("Matched Native Codegen benchmark comparison tests passed")
PY
