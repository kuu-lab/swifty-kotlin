#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

# A dedicated, disposable audit repository owns the merge-driver fixture.
# Do not clean untracked paths in a caller's shared worktree.
python3 - "$scripts/audit_cumulative_pr_stack.py" "$scratch" <<'PY'
import json
import os
from pathlib import Path
import shlex
import subprocess
import sys
import time

audit, scratch = map(Path, sys.argv[1:])
repo = scratch / "dedicated-audit"
repo.mkdir()

def git(*args):
    return subprocess.check_output(["git", "-C", str(repo), *args])

git("init", "-q", "-b", "master")
git("config", "user.name", "Audit boundary test")
git("config", "user.email", "audit-boundary@example.invalid")
git("config", "commit.gpgSign", "false")
driver = scratch / "local-merge-driver"
started = scratch / "driver-started"
driver.write_text("#!/bin/sh\nprintf started > " + shlex.quote(str(started)) + "\nexit 0\n")
driver.chmod(0o755)
git("config", "merge.fixture.driver", shlex.quote(str(driver)))
(repo / ".gitattributes").write_text("file merge=fixture\n")
(repo / "file").write_text("base\n")
git("add", ".")
git("commit", "-qm", "base")
base = git("rev-parse", "HEAD").decode().strip()
(repo / "file").write_text("left\n")
git("commit", "-qam", "left")
left = git("rev-parse", "HEAD").decode().strip()
git("checkout", "-q", "--detach", base)
(repo / "file").write_text("right\n")
git("commit", "-qam", "right")
right = git("rev-parse", "HEAD").decode().strip()
manifest = scratch / "manifest.json"
manifest.write_text(json.dumps({"master": left, "nodes": [
    {"id": 1, "parent": None, "parent_head": left, "head": right, "merge_base": base}
]}))

preexisting = {".merge_file_user-kept": b"user-owned scratch-like name\n",
               "unrelated": b"unrelated untracked file\n"}
for name, data in preexisting.items():
    (repo / name).write_bytes(data)
refs = git("show-ref")
status = git("status", "--porcelain", "--untracked-files=no")
tracked = {name: (repo / name).read_bytes() for name in (".git/index", ".gitattributes", "file")}

def invoke(seconds):
    return subprocess.run([sys.executable, str(audit), "--repo", str(repo),
                           "--manifest", str(manifest), "--git-timeout", str(seconds)],
                          capture_output=True, text=True, timeout=15)

def check_unchanged():
    assert git("show-ref") == refs
    assert git("status", "--porcelain", "--untracked-files=no") == status
    assert all((repo / name).read_bytes() == data for name, data in tracked.items())
    assert all((repo / name).read_bytes() == data for name, data in preexisting.items())
    paths = {os.fsdecode(x) for x in git("ls-files", "--others", "--exclude-standard", "-z").split(b"\0") if x}
    assert set(preexisting) <= paths
    extra = paths - preexisting.keys()
    assert all(path.startswith(".merge_file_") for path in extra), extra
    return extra

normal = invoke(10)
assert normal.returncode == 0 and json.loads(normal.stdout)["status"] == "clean", normal
assert started.exists(), "normal audit must really invoke the local driver"
check_unchanged()

started.unlink()
# A finite driver bounds the old implementation too. This test is not a
# process-group termination test; that is the independent timeout fix.
driver.write_text("#!/bin/sh\nprintf started > " + shlex.quote(str(started)) + "\nsleep 3\nexit 1\n")
timed = invoke(2)
assert timed.returncode == 2, timed
report = json.loads(timed.stdout)
assert report["status"] == "error" and "git merge-tree" in report["error"] and "timed out" in report["error"], report
assert started.exists(), "timed audit must really invoke the local driver"
# The old implementation may leave the finite driver alive. Let it finish
# in this isolated fixture before cleaning up the fixture root.
time.sleep(4)
extra = check_unchanged()
# Git versions/driver implementations may differ on whether scratch
# survives. The operational warning is required regardless; never demand
# residue or delete arbitrary preexisting files to make this test pass.
print(f"PASS dedicated repository normal/timeout boundary; observed {len(extra)} Git scratch files")

import re
help_raw = subprocess.check_output([sys.executable, str(audit), "--help"], text=True)
# argparse may wrap already-hyphenated terms across a line boundary.
help_text = " ".join(re.sub(r"(?<=\w)-\n\s*(?=\w)", "-", help_raw).split())
for required in (
    "merge-tree commands that time out can leave untracked .merge_file_* scratch files",
    "the audit cannot constrain arbitrary driver side effects",
    "pointing to a dedicated disposable audit repository, not a shared developer worktree",
    "Never delete files merely because they match a scratch-name pattern",
):
    assert required in help_text, f"missing operational warning: {required}"
assert "No ref, worktree, index, PR, or queue is changed" not in help_text
print("PASS audit help documents scratch residue and dedicated isolation")
PY
