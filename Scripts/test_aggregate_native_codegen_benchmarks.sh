#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
python3 - "$scripts/aggregate_native_codegen_benchmarks.py" "$tmp" <<'PY'
import copy
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

script, tmp = map(Path, sys.argv[1:])
tmp = tmp.resolve()
sha = "a" * 64
rev = "b" * 40
provenance = {
    "compiler": {"path": "/inputs/kswiftc", "sha256": sha},
    "compiler_revision": rev, "compiler_build": "release",
    "package_head": rev, "package_dirty": False, "package_root": "/inputs",
    "declared_stdlib_resources": {"path": "/inputs/Stdlib", "files": 10, "sha256": sha},
    "declared_lean_library": {"path": "/inputs/lean", "sha256": sha},
    "llvm_library_override": {"path": "/inputs/llvm", "sha256": sha},
}


def write(path, receipt, log):
    path.write_text(json.dumps(receipt))
    (path.parent/"stderr.log").write_text(log)


def make_receipt(directory, parallel, wall, codegen, cpu):
    directory.mkdir()
    output = directory/"KSwiftKStdlib.kklib"
    cache = directory/"runtime-cache"
    cache.mkdir()
    receipt = {
        "schema": 1, "mode": "stdlib-producer", "provenance": provenance,
        "host": {"os": "Linux", "release": "test", "arch": "x86_64",
                 "logical_cpus": 8, "cpu_affinity": [0, 1, 2, 3]},
        "profile": "full", "target": "compiler-host-default", "jobs": 8,
        "frontend_jobs_mode": "explicit", "incremental": False, "opt": "O0",
        "sema_serial": False, "phase_timing": True, "phase_summary_present": True,
        "receipt_stage": "finalized", "input_identity_unchanged": True,
        "success": True, "exit_code": 0, "artifact_present": True, "artifact_nonempty": True,
        "stderr": "stderr.log", "stdout": "stdout.log", "compiler_environment_controls": {},
        "wall_seconds": wall, "user_cpu_seconds": cpu, "system_cpu_seconds": 1, "peak_rss_bytes": 100,
        "codegen_parallel": parallel, "codegen_jobs_requested": 2 if parallel else None,
        "codegen_jobs_effective": 2 if parallel else 1,
        "runtime_cache": {"mode": "fresh", "path": str(cache)},
        "artifact_identity": {"path": str(output/"manifest.json"), "sha256": sha},
        "argv": [provenance["compiler"]["path"], "--no-incremental", "-O0",
                 "-Xfrontend", "jobs=8", "-Xfrontend", "time-phases"]
                + (["-Xfrontend", "codegen-parallel", "-Xfrontend", "codegen-jobs=2"] if parallel else [])
                + ["--stdlib-only", "--profile", "full", "--emit", "library", "-o", str(output)],
    }
    log = ("===== Phase Timing Summary =====\n"
           + "".join(f"{phase}   100.00   1.0%\n" for phase in
                     ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Link"])
           + f"Codegen   {codegen:.2f}   90.0%\n  nested overlap  99999.00  200.0%\n"
           + f"TOTAL   {codegen+800:.2f}   100.0%\n")
    path = directory/"receipt.json"
    write(path, receipt, log)
    return path


pairs = []
for i, (serial, capped, first_cpu) in enumerate([(10,8,0),(20,30,10),(40,20,20)]):
    a = make_receipt(tmp/f"a{i}", False, serial, serial*900, first_cpu)
    b = make_receipt(tmp/f"b{i}", True, capped, capped*900, 5)
    pairs.append(("serial-first" if i%2==0 else "capped-first", a, b))


def invoke(observations=pairs):
    argv = [sys.executable, str(script)]
    for order, a, b in observations:
        argv += ["--pair", order, str(a), str(b)]
    return subprocess.run(argv, capture_output=True, text=True)


def reject(title, observations=pairs, expected=None):
    proc = invoke(observations)
    assert proc.returncode != 0 and not proc.stdout, (title, proc.stdout, proc.stderr)
    if expected is not None:
        assert expected in proc.stderr, (title, proc.stderr)
    print("PASS rejected "+title)


result = invoke()
assert result.returncode == 0, result.stderr
r = json.loads(result.stdout)
assert r["pairs"]==3 and r["frontend_jobs"]==8 and r["codegen_jobs_effective"]==2
assert r["product_equivalence_verified"] is False
assert "caller-declared" in r["ordering"]
wall = r["process"]["wall_seconds"]
assert wall["serial"]=={"count":3,"median":20,"min":10,"max":40}
assert wall["capped"]=={"count":3,"median":20,"min":8,"max":30}
assert abs(wall["change_percent"]["median"]+20)<1e-8
assert wall["change_percent"]["min"]==-50 and wall["change_percent"]["max"]==50
# The paired change median differs from the ratio of medians (which is zero).
assert r["process"]["user_cpu_seconds"]["change_percent"]["count"]==2
assert r["top_level_phase_seconds"]["Codegen"]["serial"]["median"]==18
assert "nested overlap" not in r["top_level_phase_seconds"]
for trial, pair in zip(r["trials"], pairs):
    assert trial["declared_order"]==pair[0]
    for label, p in zip(("serial","capped"),pair[1:]):
        assert trial[label]["receipt_sha256"]==hashlib.sha256(p.read_bytes()).hexdigest()
        assert trial[label]["stderr_sha256"]==hashlib.sha256((p.parent/"stderr.log").read_bytes()).hexdigest()
print("PASS exact matched medians, ranges, paired changes, zero denominator count, receipt identities")
# Every receipt must have unambiguous decoded object names, even when
# the final value of the repeated name would otherwise validate.
for path in (pairs[0][1], pairs[-1][2]):
    raw = path.read_text()
    for duplicate in ('"success": false, ', r'"\u0073uccess": false, '):
        path.write_text("{" + duplicate + raw[1:])
        reject("duplicate receipt field", expected="duplicate Native producer receipt key")
    path.write_text(raw.replace('"provenance": {', '"provenance": {"package_dirty": true, ', 1))
    reject("duplicate nested receipt field", expected="duplicate Native producer receipt key")
    path.write_text(raw)
accepted = invoke()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == r, accepted.stderr
reject("fewer than three", pairs[:2], "at least three")
# An aggregate must not certify three otherwise matched impossible producer controls.
originals = {p: p.read_bytes() for pair in pairs for p in pair[1:]}
for opt, sema, message in (("O999", False, "invalid producer optimization level"),
                            ("O0", 0, "invalid producer sema_serial"),
                            ("O0", "false", "invalid producer sema_serial")):
    for path, raw in originals.items():
        data = json.loads(raw)
        data["opt"] = opt
        data["sema_serial"] = sema
        data["argv"][2] = "-" + opt
        if sema:
            data["argv"][7:7] = ["-Xfrontend", "sema-serial"]
        path.write_text(json.dumps(data))
    reject("impossible producer control", expected=message)
for path, raw in originals.items():
    path.write_bytes(raw)
accepted = invoke()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == r, accepted.stderr

# A consistent target/argv contradiction is still not a Native producer.
for target in ("wasm32-unknown-wasi", "wasm32-unknown-js", "WASM64-unknown-WASI", "jvm", 7,
               "x86_64-unknown-linux-gnu", "arm64-apple-macosx"):
    for path, raw in originals.items():
        data = json.loads(raw)
        data["target"] = target
        index = data["argv"].index("--stdlib-only")
        data["argv"][index:index] = ["--target", target]
        path.write_text(json.dumps(data))
    if target in ("x86_64-unknown-linux-gnu", "arm64-apple-macosx"):
        valid = invoke()
        assert valid.returncode == 0, valid.stderr
        report = json.loads(valid.stdout)
        assert report["pairs"] == r["pairs"] and report["process"] == r["process"]
        assert report["top_level_phase_seconds"] == r["top_level_phase_seconds"]
    else:
        reject("non-Native or non-string producer target", expected="invalid producer Native target")
for path, raw in originals.items():
    path.write_bytes(raw)
accepted = invoke()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == r, accepted.stderr

reject("declared nonalternation", [(pairs[0][0], *pairs[0][1:]), (pairs[0][0], *pairs[1][1:]), pairs[2]], "alternating")
reject("invalid declared order", [("unknown", *pairs[0][1:]),*pairs[1:]],"invalid declared")
reject("duplicate receipt", [pairs[0],pairs[1],("serial-first",pairs[0][1],pairs[2][2])], "reused receipt")
reject("swapped roles", [("serial-first",pairs[0][2],pairs[0][1]),*pairs[1:]])
# Distinct receipt files but copied contents retain their recorded output/cache.
copied = tmp/"copied"
shutil.copytree(pairs[0][1].parent, copied, symlinks=True)
reject("copied recorded output", [pairs[0],pairs[1],("serial-first",copied/"receipt.json",pairs[2][2])], "output")
# Aliases within a single pair must also fail (before cross-pair claims).
same_pair_cache = pairs[0][2].parent / "runtime-cache"
same_pair_cache.rmdir()
same_pair_cache.symlink_to(pairs[0][1].parent / "runtime-cache", target_is_directory=True)
reject("aliased same-pair fresh cache", expected="distinct fresh caches required (aliased paths)")
same_pair_cache.unlink()
same_pair_cache.mkdir()
# Distinct cache lexical paths referring to the same actual directory.
cache = pairs[2][1].parent/"runtime-cache"
cache.rmdir()
cache.symlink_to(pairs[0][1].parent/"runtime-cache", target_is_directory=True)
reject("aliased fresh cache", expected="reused fresh runtime cache")
cache.unlink()
cache.mkdir()
# Independent fresh caches must not overlap in either claim order.
outer = pairs[0][1].parent/"runtime-cache"
inner = outer/"nested"
inner.mkdir()
cache.rmdir()
cache.symlink_to(inner, target_is_directory=True)
reject("later cache nested under earlier cache", expected="overlapping recorded fresh runtime caches")
cache.unlink()
cache.mkdir()
inner.rmdir()

inner = cache/"nested"
inner.mkdir()
outer.rmdir()
outer.symlink_to(inner, target_is_directory=True)
reject("later cache contains earlier cache", expected="overlapping recorded fresh runtime caches")
outer.unlink()
outer.mkdir()
inner.rmdir()
accepted = invoke()
assert accepted.returncode == 0 and json.loads(accepted.stdout) == r, accepted.stderr
log = pairs[2][1].parent/"stderr.log"
saved = log.read_text()
log.unlink()
os.link(pairs[0][1].parent/"stderr.log",log)
reject("hardlinked phase log", expected="reused phase log")
log.unlink()
log.write_text(saved)

a,b = pairs[2][1:]
ra,rb = json.loads(a.read_text()),json.loads(b.read_text())
la,lb = (a.parent/"stderr.log").read_text(),(b.parent/"stderr.log").read_text()
def reset():
    write(a,ra,la);write(b,rb,lb)
for key,value in [("success",False),("receipt_stage","started"),("input_identity_unchanged",False),
                  ("wall_seconds",None),("exit_code",1)]:
    changed=copy.deepcopy(rb);changed[key]=value
    write(b,changed,lb)
    reject("incomplete "+key)
    reset()
write(b,rb,lb.split("TOTAL")[0])
reject("incomplete timing summary")
reset()
changed_a,changed_b=copy.deepcopy(ra),copy.deepcopy(rb)
for changed in (changed_a,changed_b):
    changed["host"]["cpu_affinity"]=[0,1]
write(a,changed_a,la);write(b,changed_b,lb)
reject("different affinity across otherwise matched pairs", expected="mismatched across-pair input/control")
reset()
changed=copy.deepcopy(rb)
changed["codegen_jobs_requested"]=changed["codegen_jobs_effective"]=3
changed["argv"]=[x.replace("codegen-jobs=2","codegen-jobs=3") for x in changed["argv"]]
write(b,changed,lb)
reject("different cap across otherwise matched pairs", expected="mismatched across-pair input/control")
reset()
# An otherwise valid pair with a different top-level phase set.
for p,r0,l0 in ((a,ra,la),(b,rb,lb)):
    modified=l0.split("TOTAL")[0]+"ExtraPhase   100.00   1.0%\n"
    total=float(l0.split("TOTAL")[1].split()[0])+100
    write(p,r0,modified+f"TOTAL   {total:.2f}   100.0%\n")
reject("different phase set across otherwise matched pairs", expected="different metric/phase sets")
reset()
assert invoke().returncode==0
print("PASS all original three observations still compare")

# Both comparison CLIs read receipt and phase-log files. A named pipe must
# fail before any read rather than block the verifier. The child process is
# the owned Python CLI only; subprocess.run kills and waits on timeout.
pair_script = script.parent/"compare_native_codegen_benchmarks.py"
pair_argv = [sys.executable, str(pair_script), str(pairs[0][1]), str(pairs[0][2])]
aggregate_argv = [sys.executable, str(script)]
for order, a, b in pairs:
    aggregate_argv += ["--pair", order, str(a), str(b)]

def checked(argv):
    try:
        return subprocess.run(argv, capture_output=True, text=True, timeout=5)
    except subprocess.TimeoutExpired:
        raise AssertionError("comparison blocked reading a non-regular input") from None

for label, argv, paths in (
    ("pair", pair_argv, pairs[0][1:]),
    ("aggregate", aggregate_argv, (pairs[0][1], pairs[-1][2])),
):
    baseline = checked(argv)
    assert baseline.returncode == 0, baseline.stderr
    for path in paths:
        for target in (path, path.parent/"stderr.log"):
            moved = target.with_name(target.name + ".regular")
            pipe = target.with_name(target.name + ".fifo")
            target.rename(moved)
            try:
                missing = checked(argv)
                assert missing.returncode == 1 and not missing.stdout, missing
                assert "No such file or directory" in missing.stderr, missing.stderr

                target.mkdir()
                directory = checked(argv)
                assert directory.returncode == 1 and not directory.stdout, directory
                assert "Is a directory" in directory.stderr, directory.stderr
                target.rmdir()

                os.mkfifo(target)
                direct = checked(argv)
                assert direct.returncode == 1 and not direct.stdout, direct
                assert "Native benchmark input must be a regular file" in direct.stderr, direct.stderr
                target.unlink()

                os.mkfifo(pipe)
                target.symlink_to(pipe)
                linked = checked(argv)
                assert linked.returncode == 1 and not linked.stdout, linked
                assert "Native benchmark input must be a regular file" in linked.stderr, linked.stderr
                target.unlink()
                pipe.unlink()

                target.symlink_to(moved)
                control = checked(argv)
                assert control.returncode == 0, control.stderr
                expected = json.loads(baseline.stdout)
                # The aggregate deliberately records the resolved receipt path.
                if label == "aggregate" and target == path:
                    for trial in expected["trials"]:
                        for leg in ("serial", "capped"):
                            if trial[leg]["receipt"] == str(target):
                                trial[leg]["receipt"] = str(moved)
                assert json.loads(control.stdout) == expected, (label, target)
                target.unlink()
            finally:
                if target.is_symlink():
                    target.unlink()
                elif target.is_dir():
                    target.rmdir()
                elif target.exists():
                    target.unlink()
                if pipe.exists():
                    pipe.unlink()
                moved.rename(target)
            restored = checked(argv)
            assert restored.returncode == 0 and restored.stdout == baseline.stdout, restored
print("PASS pair/aggregate receipt and phase-log regular-file validation, aliases and error controls")
PY
