#!/usr/bin/env python3
"""Lifecycle and exact donor checks for the manual-only CAS pair experiment."""

import json
import os
from pathlib import Path
import re
import shutil
import stat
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


def lifecycle(operation, mode, env, cwd):
    require(mode in {"restore", "cold"}, "invalid arm mode")
    workspace, build, cas, marker = workspace_paths(env, cwd)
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
            if operation in {"measure-start", "measure-before-tests"}:
                # OSError may include an arbitrary filename in its message.
                code = error.errno if isinstance(error.errno, int) else "unknown"
                raise ValueError(f"CAS layout telemetry failed (errno={code})") from None
            raise
    else:
        raise ValueError("invalid experiment invocation")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, OSError, TypeError, ValueError) as error:
        sys.exit(f"CAS experiment: {error}")
