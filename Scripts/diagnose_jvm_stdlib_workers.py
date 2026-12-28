#!/usr/bin/env python3
"""Compare ordinary untimed JVM stdlib producers on one release compiler."""

import argparse
from collections import deque
import json
import os
from pathlib import Path
import platform
import re
import signal
import subprocess
import sys
import time

from benchmark_native_stdlib import file_identity, tree_identity


TERMINATION_GRACE_SECONDS = 10


def capture(command, stdout_path, stderr_path, env, timeout):
    started = time.monotonic()
    result = {"argv": [str(value) for value in command], "stdout": stdout_path.name,
              "stderr": stderr_path.name, "exit_code": None, "timed_out": False}
    with stdout_path.open("wb") as stdout, stderr_path.open("wb") as stderr:
        try:
            with subprocess.Popen(command, stdout=stdout, stderr=stderr, env=env,
                                  start_new_session=True) as child:
                try:
                    result["exit_code"] = child.wait(timeout=timeout)
                except subprocess.TimeoutExpired:
                    result["timed_out"] = True
                    try:
                        os.killpg(child.pid, signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                    else:
                        # start_new_session gives this capture its own process
                        # group. Keep its leader unreaped during the grace
                        # period: even if it exits promptly, descendants may
                        # survive TERM, and its PID must not be recycled before
                        # we finish signalling that group.
                        try:
                            time.sleep(TERMINATION_GRACE_SECONDS)
                        finally:
                            try:
                                os.killpg(child.pid, signal.SIGKILL)
                            except ProcessLookupError:
                                pass
                    result["exit_code"] = child.wait()
        except OSError as error:
            result["launch_error"] = str(error)
    result["wall_seconds"] = time.monotonic() - started
    return result


def passed(result):
    return result["exit_code"] == 0 and not result["timed_out"]


def trial(compiler, validator, output, jobs, env, producer_timeout=300, validator_timeout=120):
    output.mkdir()
    jar = output / "kswiftk-stdlib.jar"
    cache = output / "runtime-cache"
    cache.mkdir()
    trial_env = {**env, "KSWIFTK_RUNTIME_CACHE_DIR": str(cache)}
    # The only CLI difference between the two trials is jobs and output path.
    producer = capture([str(compiler), "--stdlib-only", "-Xfrontend", f"jobs={jobs}",
                        "--emit", "jar", "-o", str(jar)],
                       output / "producer.stdout.log", output / "producer.stderr.log",
                       trial_env, producer_timeout)
    # Each arm has its own output directory. Do not validate an external
    # artifact through a symlink instead of that arm's produced local JAR.
    artifact_symlink = jar.is_symlink()
    result = {"jobs": jobs, "phase_timing": False, "producer": producer,
              "artifact_present": not artifact_symlink and jar.is_file(),
              "validator": None, "success": False}
    if artifact_symlink:
        result["artifact_error"] = "producer output is a symlink; expected a local stdlib jar"
    if passed(producer) and result["artifact_present"]:
        result["artifact_identity"] = file_identity(jar)
        result["validator"] = capture([sys.executable, str(validator), str(jar)],
                                      output / "validator.stdout.log", output / "validator.stderr.log",
                                      trial_env, validator_timeout)
        result["success"] = passed(result["validator"])
    (output / "receipt.json").write_text(json.dumps(result, indent=2) + "\n")
    return result


def failure_excerpt(path, limit=8, width=500):
    """Prefer diagnostic records to a warning-heavy log tail; keep output bounded."""
    errors = deque(maxlen=limit)
    tail = deque(maxlen=limit)
    pattern = re.compile(r"\b(?:fatal error|error(?: KSWIFTK-[A-Z0-9-]+)?):|\bFAIL(?:ED)?(?:[: ])|^Traceback", re.IGNORECASE)
    try:
        with path.open(encoding="utf-8", errors="replace") as stream:
            for line in stream:
                line = line.strip()
                if not line:
                    continue
                # Keep control characters out of the workflow console.
                if not line.isprintable():
                    line = "".join(char if char.isprintable() else " " for char in line)
                abbreviated = line[:width] + ("…" if len(line) > width else "")
                tail.append(abbreviated)
                if pattern.search(line):
                    errors.append(abbreviated)
    except OSError as error:
        return [f"log unavailable: {error}"]
    return list(errors or tail)


def print_trial_failure(result, output):
    """Expose the failing stage without discarding its full artifact logs."""
    producer = result["producer"]
    if not passed(producer):
        stage, record = "producer", producer
    elif "artifact_error" in result:
        print(f"  {result['artifact_error']}", flush=True)
        return
    elif not result["artifact_present"]:
        print("  producer exited successfully but emitted no stdlib jar", flush=True)
        return
    else:
        stage, record = "validator", result["validator"]
    if record is None:
        print(f"  {stage} was not executed", flush=True)
        return
    print(f"  {stage} failure: exit={record['exit_code']}, "
          f"timed_out={record['timed_out']}", flush=True)
    if "launch_error" in record:
        print(f"  {stage} launch error: {record['launch_error']}", flush=True)
    for channel in ("stderr", "stdout"):
        path = output / record[channel]
        for line in failure_excerpt(path):
            print(f"  {stage} {channel}: {line}", flush=True)


def run(compiler, validator, output, provenance, env, producer_timeout=300):
    output.mkdir(parents=False, exist_ok=False)
    receipt = {"schema": 1, "provenance": provenance, "trials": [], "success": False}
    # Run the second arm even when the first crashes. Preserve both signal
    # statuses instead of accepting a successful serial arm as a workaround.
    for jobs in (1, 4):
        result = trial(compiler, validator, output / f"jobs{jobs}", jobs, env, producer_timeout)
        receipt["trials"].append(result)
        print(f"JVM stdlib jobs={jobs}: producer exit={result['producer']['exit_code']}, "
              f"timed_out={result['producer']['timed_out']}, validated={result['success']}", flush=True)
        (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
        if not result["success"]:
            print_trial_failure(result, output / f"jobs{jobs}")
    receipt["success"] = all(result["success"] for result in receipt["trials"])
    (output / "receipt.json").write_text(json.dumps(receipt, indent=2) + "\n")
    return 0 if receipt["success"] else 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release-bin-dir", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--archive-sha256", required=True,
                        help="SHA256 verified during release artifact extraction")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9a-f]{64}", args.archive_sha256):
        parser.error("expected a verified SHA256")
    release = args.release_bin_dir.resolve(strict=True)
    compiler = release / "kswiftc"
    roots = [release / name for name in ("KSwiftK_CompilerCore.resources", "CompilerCore_CompilerCore.resources")]
    roots = [root for root in roots if (root / "Stdlib").is_dir()
             and (root / "LeanParserResources/liblean_parser.so").is_file()]
    if len(roots) != 1 or not os.access(compiler, os.X_OK):
        parser.error("expected executable release compiler and one matching resource root")
    root = roots[0]
    package = Path(__file__).resolve().parent.parent
    revision = subprocess.check_output(["git", "-C", str(package), "rev-parse", "HEAD"], text=True).strip()
    if os.environ.get("GITHUB_SHA") not in (None, revision):
        parser.error("checkout does not match workflow SHA")
    provenance = {"compiler": file_identity(compiler), "compiler_revision": revision,
                  "verified_release_archive_sha256": args.archive_sha256,
                  "declared_stdlib_resources": tree_identity(root / "Stdlib"),
                  "declared_lean_library": file_identity(root / "LeanParserResources/liblean_parser.so"),
                  "host": {"system": platform.system(), "release": platform.release(),
                           "architecture": platform.machine(), "logical_cpus": os.cpu_count(),
                           "affinity_cpus": len(os.sched_getaffinity(0)) if hasattr(os, "sched_getaffinity") else None,
                           "image_os": os.getenv("ImageOS"), "image_version": os.getenv("ImageVersion")}}
    shared_lean = root / "LeanParserResources/libleanshared.so"
    if shared_lean.is_file():
        provenance["declared_lean_shared"] = file_identity(shared_lean)
    return run(compiler, package / "Scripts/validate_jvm_stdlib.py", args.output_dir,
               provenance, os.environ.copy())


if __name__ == "__main__":
    sys.exit(main())
