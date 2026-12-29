#!/usr/bin/env python3
"""Hydrate exact verification objects in a dedicated bare repository."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys

OID = re.compile(r"(?:[0-9a-f]{40}|[0-9a-f]{64})\Z")
LOCK_NAME = "kswiftk-verification-git.lock"


def object_id(value):
    if not OID.fullmatch(value):
        raise argparse.ArgumentTypeError("expected a full lowercase Git object ID")
    return value


def nonnegative(value):
    number = int(value)
    if number < 0:
        raise argparse.ArgumentTypeError("expected a nonnegative integer")
    return number


def unique_manifest_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"duplicate manifest key: {key}")
        result[key] = value
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path, help="existing dedicated bare repository")
    parser.add_argument("--oid", action="append", default=[], type=object_id)
    parser.add_argument("--manifest", type=Path, help="audit_cumulative_pr_stack.py JSON manifest")
    parser.add_argument("--fetch-remote", help="configured remote; omit to check local availability only")
    parser.add_argument("--minimum-free-mib", default=4096, type=nonnegative)
    parser.add_argument("--timeout", default=120, type=nonnegative, help="limit each Git command in seconds")
    args = parser.parse_args()
    if args.timeout == 0:
        parser.error("--timeout must be positive")
    if args.fetch_remote and not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._/-]*", args.fetch_remote):
        parser.error("--fetch-remote must be a configured remote name")
    pins = []
    if args.manifest:
        try:
            manifest = json.loads(args.manifest.read_text(encoding="utf-8"),
                                  object_pairs_hook=unique_manifest_keys)
            pins.append(manifest["master"])
            nodes = manifest["nodes"]
            if not isinstance(nodes, list) or not nodes:
                raise ValueError("nodes must be a nonempty list")
            for node in nodes:
                pins.extend(node[key] for key in ("parent_head", "head", "merge_base"))
            if not all(isinstance(oid, str) and OID.fullmatch(oid) for oid in pins):
                raise ValueError("manifest pins must be full lowercase object IDs")
        except (OSError, ValueError, TypeError, KeyError) as error:
            parser.error(f"invalid audit manifest: {error}")
    manifest_pins = list(dict.fromkeys(pins))
    pins.extend(args.oid)
    if not pins:
        parser.error("provide --manifest or at least one --oid")
    if len({len(oid) for oid in pins}) != 1:
        parser.error("all object IDs must use the same Git hash format")

    env = os.environ.copy()
    for key in list(env):
        if key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_COMMON_DIR", "GIT_INDEX_FILE",
                   "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_QUARANTINE_PATH",
                   "GIT_NAMESPACE", "GIT_SHALLOW_FILE", "GIT_GRAFT_FILE",
                   "GIT_REPLACE_REF_BASE", "GIT_CONFIG", "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS"):
            env.pop(key, None)
        elif key.startswith(("GIT_CONFIG_KEY_", "GIT_CONFIG_VALUE_")):
            env.pop(key, None)
    env.update(GIT_NO_LAZY_FETCH="1", GIT_NO_REPLACE_OBJECTS="1",
               GIT_TERMINAL_PROMPT="0", GIT_OPTIONAL_LOCKS="0")
    repo = args.repo.resolve()
    requested = list(dict.fromkeys(pins))
    report = {"requested": requested, "fetched": []}

    def git(*command, fetch=False, input_text=None):
        command_env = env.copy()
        if not fetch:
            # Fail closed on partial repositories even if Git is too old
            # to honor GIT_NO_LAZY_FETCH.
            command_env["GIT_ALLOW_PROTOCOL"] = ""
        argv = ["git", "-C", str(repo), "-c", "gc.auto=0", "-c", "maintenance.auto=false",
                *command]
        if fetch:
            # Fetch may launch transport/upload-pack children. Own just this
            # session so a timeout stops its group, not unrelated processes.
            with subprocess.Popen(argv, env=command_env, text=True,
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                  start_new_session=True) as child:
                try:
                    stdout, stderr = child.communicate(timeout=args.timeout)
                except subprocess.TimeoutExpired:
                    # Do not poll/reap the leader before signalling: even an
                    # exited but unreaped leader reserves the owned group ID.
                    # If it was already reaped, never signal a recycled ID.
                    if child.returncode is None:
                        try:
                            os.killpg(child.pid, signal.SIGKILL)
                        except ProcessLookupError:
                            pass
                    # The context closes the pipes and reaps the direct Git
                    # process. No unbounded drain of inherited pipes.
                    raise
                result = subprocess.CompletedProcess(argv, child.returncode, stdout, stderr)
        else:
            result = subprocess.run(argv, env=command_env, input=input_text, text=True,
                                    capture_output=True, timeout=args.timeout, check=False)
        if result.returncode:
            raise RuntimeError(f"git {command[0]} failed ({result.returncode}): {result.stderr.strip()}")
        return result.stdout

    def disk_guard():
        free = shutil.disk_usage(repo).free
        if free < args.minimum_free_mib * 1024 * 1024:
            raise RuntimeError("bare repository free space below --minimum-free-mib")

    def inspect(oids):
        rows = git("cat-file", "--batch-check=%(objectname) %(objecttype)",
                   input_text="\n".join(oids) + "\n").splitlines()
        if len(rows) != len(oids):
            raise RuntimeError("unexpected git cat-file row count")
        result = {}
        for oid, row in zip(oids, rows):
            parts = row.split()
            if len(parts) != 2 or parts[0] != oid or parts[1] not in (
                "commit", "tree", "blob", "tag", "missing"
            ):
                raise RuntimeError("unexpected git cat-file response: " + row)
            result[oid] = parts[1]
        return result

    def check_manifest_commit_types(objects):
        # The audit consumer expects commits for every manifest pin. Raw
        # --oid requests still permit trees, blobs and tags.
        for oid in manifest_pins:
            kind = objects[oid]
            if kind not in ("commit", "missing"):
                raise RuntimeError(f"audit manifest pin {oid}: expected commit, found {kind}")

    try:
        if git("rev-parse", "--is-bare-repository").strip() != "true":
            raise RuntimeError("--repo must be an existing bare repository")
        if Path(git("rev-parse", "--absolute-git-dir").strip()).resolve() != repo:
            raise RuntimeError("--repo must be the bare Git directory itself")
        disk_guard()
        # Coordinate participating callers, not arbitrary external Git commands.
        fd = os.open(repo / LOCK_NAME, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "r+") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise RuntimeError("another verification Git operation holds the repository lock") from None
            before = inspect(requested)
            need = [oid for oid, kind in before.items() if kind == "missing"]
            report.update(objects=before, missing=need)
            check_manifest_commit_types(before)
            if need and args.fetch_remote:
                if args.fetch_remote not in git("remote").splitlines():
                    raise RuntimeError("--fetch-remote is not a configured remote name")
                disk_guard()
                # SHA-only refspecs, no destination, no configured refmap,
                # no FETCH_HEAD, tags, recursive submodules, or auto GC.
                git("fetch", "--no-tags", "--no-write-fetch-head", "--no-recurse-submodules",
                    "--no-auto-gc", "--refmap=", args.fetch_remote, *need, fetch=True)
                report["fetched"] = need
                disk_guard()
                after = inspect(requested)
                report.update(objects=after, missing=[oid for oid, kind in after.items() if kind == "missing"])
                check_manifest_commit_types(after)
        report["status"] = "missing" if report["missing"] else "ready"
        print(json.dumps(report, indent=2))
        return int(bool(report["missing"]))
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as error:
        report.update(status="error", error=str(error))
        print(json.dumps(report, indent=2))
        return 2


if __name__ == "__main__":
    sys.exit(main())
