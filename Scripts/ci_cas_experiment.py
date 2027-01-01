#!/usr/bin/env python3
"""Lifecycle and exact donor checks for the manual-only CAS pair experiment."""

import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import time

GIB = 1 << 30
DONOR = {
    "id": 13061403928,
    "ref": "refs/heads/master",
    "key": "swift-compilation-cas-v1-Linux-X64-797e9db68f062d89779064dea898fc7d78d73da7c60f1f1b134287a86140ea12-0720f96ac216e698b430e16855000c8a6833e3ba",
    "version": "9e354421705bc57780ef7cc34c7ba091324d99c56df949565486c608451cb80b",
    "size_in_bytes": 94522645,
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def donor_key(prefix):
    require(DONOR["key"] == prefix + "0720f96ac216e698b430e16855000c8a6833e3ba",
            "runner/toolchain CAS compatibility prefix differs from pinned donor")
    return DONOR["key"]


def validate_donor(payload):
    members = payload.get("actions_caches")
    require(payload.get("total_count") == 1 and isinstance(members, list) and len(members) == 1,
            "expected exactly one pinned CAS cache entry")
    require(isinstance(members[0], dict) and all(members[0].get(k) == v for k, v in DONOR.items()),
            "pinned master CAS donor metadata differs")
    return DONOR


def workspace_paths(env, cwd):
    require(env.get("GITHUB_ACTIONS") == "true", "experiment requires an Actions runner")
    run = env.get("GITHUB_RUN_ID", "")
    attempt = env.get("GITHUB_RUN_ATTEMPT", "")
    require(re.fullmatch(r"[1-9][0-9]*", run) and re.fullmatch(r"[1-9][0-9]*", attempt),
            "invalid runner identity")
    workspace = Path(env["GITHUB_WORKSPACE"])
    temp = Path(env["RUNNER_TEMP"])
    require(workspace.is_absolute() and workspace.resolve(strict=True) == workspace == cwd,
            "expected exact, non-symlink Actions workspace")
    require(temp.is_absolute() and temp.resolve(strict=True) == temp and temp.is_dir()
            and temp != workspace and workspace not in temp.parents and temp not in workspace.parents,
            "expected separate non-symlink runner temp directory")
    build = workspace / ".build"
    cas = build / "out" / "CompilationCache.noindex"
    require(env.get("SWIFT_CAS_PATH") == str(cas), "unexpected CAS path")
    marker = temp / f"kswiftk-cas-pair-{run}-{attempt}.json"
    return workspace, build, cas, marker


def check_space(workspace, minimum, label):
    free = shutil.disk_usage(workspace).free
    print(f"CAS-PAIR disk {label}: available_bytes={free}", flush=True)
    require(free >= minimum * GIB, f"insufficient space at {label} ({minimum} GiB required)")


def directory_identity(path):
    info = path.lstat()
    require(stat.S_ISDIR(info.st_mode), f"expected non-symlink directory: {path.name}")
    return [info.st_dev, info.st_ino]


def owned(build, marker, mode):
    require(marker.is_file() and not marker.is_symlink(), "experiment build ownership marker missing")
    data = json.loads(marker.read_text())
    require(data == {"path": str(build), "identity": directory_identity(build), "mode": mode},
            "experiment build ownership differs")


def checked_cas(cas, build):
    # Do not follow symlinks to another tree when checking/deleting CAS.
    for path in (cas.parent, cas):
        if os.path.lexists(path):
            directory_identity(path)
            require(path.resolve() == path and build in path.parents, "CAS path escaped build")
    return cas.is_dir()


def populated(cas):
    def fail(error):
        raise error

    for root, _, files in os.walk(cas, followlinks=False, onerror=fail):
        for name in files:
            info = (Path(root) / name).lstat()
            if stat.S_ISREG(info.st_mode) and info.st_size > 0:
                return True
    return False



def cas_layout(cas, build):
    """Aggregate inode sizes only; do not read contents or report path names."""
    result = {"exists": checked_cas(cas, build), "regular_paths": 0,
              "unique_regular_files": 0, "hardlink_duplicates": 0,
              "ignored_symlinks": 0, "ignored_special_entries": 0,
              "logical_bytes": 0, "allocated_bytes": 0}
    if not result["exists"]:
        return result
    seen = set()

    def fail(error):
        raise error

    for root, dirs, files in os.walk(cas, followlinks=False, onerror=fail):
        for name in dirs[:]:
            info = (Path(root) / name).lstat()
            if not stat.S_ISDIR(info.st_mode):
                dirs.remove(name)
                result["ignored_symlinks" if stat.S_ISLNK(info.st_mode)
                       else "ignored_special_entries"] += 1
        for name in files:
            info = (Path(root) / name).lstat()
            if not stat.S_ISREG(info.st_mode):
                result["ignored_symlinks" if stat.S_ISLNK(info.st_mode)
                       else "ignored_special_entries"] += 1
                continue
            result["regular_paths"] += 1
            identity = (info.st_dev, info.st_ino)
            if identity in seen:
                result["hardlink_duplicates"] += 1
                continue
            seen.add(identity)
            result["unique_regular_files"] += 1
            result["logical_bytes"] += info.st_size
            result["allocated_bytes"] += info.st_blocks * 512
    return result


def report_cas_layout(cas, build, mode, phase):
    started = time.monotonic_ns()
    result = cas_layout(cas, build)
    result.update(mode=mode, phase=phase, elapsed_ns=time.monotonic_ns() - started)
    print("CAS-PAIR layout " + json.dumps(result, sort_keys=True), flush=True)


# The optional manual observer spans the cache action, build, tests and cleanup.
PEAK_INTERVAL_NS = 250_000_000
PEAK_MAX_GAP_NS = 5_000_000_000
PEAK_DEADLINE_NS = 90 * 60 * 1_000_000_000
PEAK_HANDSHAKE_SECONDS = 5


def observe_peak(workspace, stopped, ready, *, clock=time.monotonic_ns,
                 sleep=time.sleep, free=lambda path: shutil.disk_usage(path).free):
    initial = minimum = final = free(workspace)
    started = previous = clock()
    samples, max_gap = 1, 0
    ready()
    while True:
        sleep(PEAK_INTERVAL_NS / 1_000_000_000)
        final, now = free(workspace), clock()
        require(now >= previous and now - started <= PEAK_DEADLINE_NS,
                "disk sampler exceeded clock or lifetime bounds")
        max_gap = max(max_gap, now - previous)
        minimum, previous, samples = min(minimum, final), now, samples + 1
        if stopped():
            return {"initial_available_bytes": initial, "minimum_available_bytes": minimum,
                    "final_available_bytes": final, "observed_peak_consumption_bytes": initial - minimum,
                    "samples": samples, "interval_ns": PEAK_INTERVAL_NS, "max_gap_ns": max_gap,
                    "elapsed_ns": previous - started}


def validate_peak(result):
    fields = {"initial_available_bytes", "minimum_available_bytes", "final_available_bytes",
              "observed_peak_consumption_bytes", "samples", "interval_ns", "max_gap_ns", "elapsed_ns"}
    require(isinstance(result, dict) and set(result) == fields and
            all(type(v) is int and v >= 0 for v in result.values()), "invalid disk sampler result")
    initial, minimum = result["initial_available_bytes"], result["minimum_available_bytes"]
    require(minimum <= min(initial, result["final_available_bytes"]) and
            result["observed_peak_consumption_bytes"] == initial - minimum and
            result["samples"] >= 2 and result["interval_ns"] == PEAK_INTERVAL_NS and
            0 < result["max_gap_ns"] <= PEAK_MAX_GAP_NS and
            result["max_gap_ns"] <= result["elapsed_ns"] <= PEAK_DEADLINE_NS and
            result["elapsed_ns"] <= (result["samples"] - 1) * result["max_gap_ns"],
            "incomplete or inconsistent disk sample coverage")


def peak_marker(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return False
    require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid(), "invalid disk sampler marker")
    return True


def wait_peak(path, *, alive=lambda: True, clock=time.monotonic, sleep=time.sleep):
    deadline = clock() + PEAK_HANDSHAKE_SECONDS
    while not peak_marker(path):
        require(alive() and clock() < deadline, "disk sampler handshake failed or timed out")
        sleep(0.05)


def peak_lifecycle(operation, mode, workspace, marker):
    root = marker.with_name(f"{marker.stem}-peak-{mode}")
    if operation == "peak-start":
        root.mkdir(mode=0o700)  # exclusive; never reuse a previous observer
    info = root.lstat()
    require(stat.S_ISDIR(info.st_mode) and root.resolve(strict=True) == root and
            info.st_uid == os.getuid() and stat.S_IMODE(info.st_mode) == 0o700,
            "disk sampler requires private runner directory")
    ready, stop, result_path = (root / name for name in ("ready", "stop", "result.json"))
    if operation == "peak-start":
        child = subprocess.Popen([sys.executable, "-B", str(Path(__file__).resolve()), "peak-observe", mode],
                                 cwd=workspace, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                 stderr=subprocess.DEVNULL, start_new_session=True)
        try:
            wait_peak(ready, alive=lambda: child.poll() is None)
        except (OSError, ValueError):
            # Stop by sentinel, never signal a potentially reused PID. Observer also has a deadline.
            if not peak_marker(stop):
                stop.touch(exist_ok=False)
            raise
        return child
    if operation == "peak-observe":
        result = observe_peak(workspace, lambda: peak_marker(stop), lambda: ready.touch(exist_ok=False))
        validate_peak(result)
        pending = root / "result.tmp"
        with pending.open("x") as stream:
            json.dump(result, stream)
        pending.rename(result_path)
    elif operation == "peak-finish":
        require(peak_marker(ready), "disk sampler never completed startup")
        if not peak_marker(stop):
            stop.touch(exist_ok=False)
        wait_peak(result_path)
        with os.fdopen(os.open(result_path, os.O_RDONLY | os.O_NOFOLLOW)) as stream:
            result = json.load(stream)
        validate_peak(result)
        print("CAS-PAIR disk highwater " + json.dumps({"mode": mode, **result}, sort_keys=True), flush=True)
    else:
        raise ValueError("invalid disk sampler operation")


def lifecycle(operation, mode, env, cwd):
    require(mode in {"restore", "cold"}, "invalid arm mode")
    workspace, build, cas, marker = workspace_paths(env, cwd)
    if operation.startswith("peak-"):
        return peak_lifecycle(operation, mode, workspace, marker)
    if operation == "start":
        require(not os.path.lexists(marker) and not os.path.lexists(build),
                "arm must start with no previous build or ownership marker")
        check_space(workspace, 60, f"{mode}-before")
        build.mkdir()
        with marker.open("x") as stream:
            json.dump({"path": str(build), "identity": directory_identity(build), "mode": mode}, stream)
        return
    owned(build, marker, mode)
    if operation == "check-start":
        exists = checked_cas(cas, build)
        if mode == "restore":
            require(exists and populated(cas), "restore arm has no populated CAS")
        else:
            require(not exists or not any(cas.iterdir()), "cold arm CAS is not empty")
        check_space(workspace, 16, f"{mode}-after-restore-or-empty")
    elif operation == "measure-start":
        report_cas_layout(cas, build, mode, "post-restore-or-empty")
    elif operation == "measure-before-tests":
        # This is the normal CI publisher's stage, but experiments never publish.
        report_cas_layout(cas, build, mode, "after-build-before-cleanup")
    elif operation == "before-tests":
        check_space(workspace, 16, f"{mode}-after-build")
        if checked_cas(cas, build):
            shutil.rmtree(cas)
    elif operation == "finish":
        checked_cas(cas, build)
        shutil.rmtree(build)
        marker.unlink()
        require(not os.path.lexists(build), "owned build cleanup incomplete")
        check_space(workspace, 16, f"{mode}-after-cleanup")
    else:
        raise ValueError("unknown experiment lifecycle operation")


def main():
    operation, *args = sys.argv[1:]
    if operation == "donor-key" and len(args) == 1:
        print(donor_key(args[0]))
    elif operation == "validate-donor" and not args:
        print(json.dumps(validate_donor(json.load(sys.stdin)), sort_keys=True))
    elif len(args) == 1:
        try:
            lifecycle(operation, args[0], os.environ, Path.cwd())
        except OSError as error:
            if operation.startswith("peak-") or operation in {"measure-start", "measure-before-tests"}:
                # OSError may include an arbitrary filename.
                code = error.errno if isinstance(error.errno, int) else "unknown"
                name = "disk sampler" if operation.startswith("peak-") else "layout telemetry"
                raise ValueError(f"CAS {name} failed (errno={code})") from None
            raise
    else:
        raise ValueError("invalid experiment invocation")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, OSError, TypeError, ValueError) as error:
        sys.exit(f"CAS experiment: {error}")
