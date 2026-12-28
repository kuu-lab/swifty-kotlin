#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 - "$SCRIPT_DIR/prepare_verification_git_objects.py" <<'PY'
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time

script = sys.argv[1]
with tempfile.TemporaryDirectory() as td:
    root = Path(td)
    source, bare, trace = root / "source", root / "objects.git", root / "git.trace"
    def git(repo, *args):
        return subprocess.check_output(["git", "-C", str(repo), *args], text=True).strip()
    def refs(repo):
        return git(repo, "for-each-ref", "--format=%(refname) %(objectname)")
    def fetch_head():
        path = bare / "FETCH_HEAD"
        return path.read_bytes() if path.exists() else None
    subprocess.run(["git", "init", "-q", "-b", "main", str(source)], check=True)
    git(source, "config", "user.name", "Fixture")
    git(source, "config", "user.email", "fixture@example.invalid")
    def commit(name):
        (source / name).write_text(name + "\n")
        git(source, "add", name)
        git(source, "commit", "-qm", name)
        return git(source, "rev-parse", "HEAD")
    anchor = commit("anchor")
    subprocess.run(["git", "clone", "-q", "--bare", "--no-hardlinks", str(source), str(bare)], check=True)
    one, two, three = commit("one"), commit("two"), commit("three")
    git(source, "tag", "-a", "fixture-tag", "-m", "fixture tag", two)
    tag = git(source, "rev-parse", "refs/tags/fixture-tag")
    old_refs, old_source_refs = refs(bare), refs(source)
    old_fetch_head, old_config = fetch_head(), (bare / "config").read_bytes()
    def run(oids, *extra, repo=bare, status=0, min_free="0"):
        env = dict(os.environ, GIT_TRACE=str(trace))
        trace.unlink(missing_ok=True)
        command = [sys.executable, script, "--repo", str(repo), "--minimum-free-mib", min_free]
        for oid in oids:
            command += ["--oid", oid]
        result = subprocess.run(command+list(extra), env=env, text=True, capture_output=True)
        assert result.returncode == status, (result.returncode, result.stdout, result.stderr)
        data = json.loads(result.stdout)
        log = trace.read_text() if trace.exists() else ""
        assert "built-in: git maintenance run" not in log and "built-in: git repack" not in log, log
        return data, log
    data, log = run([anchor, one, two, one], status=1)
    assert data["requested"] == [anchor, one, two]
    assert data["missing"] == [one, two] and data["fetched"] == []
    assert "built-in: git fetch" not in log
    manifest = root / "stack.json"
    manifest.write_text(json.dumps({"master": anchor, "nodes": [
        {"id": 1, "parent": None, "parent_head": anchor, "head": one, "merge_base": anchor},
        {"id": 2, "parent": 1, "parent_head": one, "head": two, "merge_base": one}]}))
    # Audit and preparation must reject duplicate decoded keys before any
    # Git operation (including otherwise valid missing commit acquisition).
    valid_manifest = manifest.read_text()
    for malformed, field in (
        (valid_manifest.replace('"master":', '"master": "' + anchor + '", "master":', 1), "master"),
        (valid_manifest.replace('"master":', '"master": "' + anchor + '", "m\\u0061ster":', 1), "master"),
        (valid_manifest.replace('"head":', '"head": "' + anchor + '", "head":', 1), "head"),
        (valid_manifest.replace('"parent":', '"parent": null, "p\\u0061rent":', 1), "parent"),
    ):
        manifest.write_text(malformed)
        trace.unlink(missing_ok=True)
        result = subprocess.run([sys.executable, script, "--repo", str(bare),
                                 "--minimum-free-mib", "0", "--manifest", str(manifest),
                                 "--fetch-remote", "origin"], text=True, capture_output=True,
                                env=dict(os.environ, GIT_TRACE=str(trace)))
        assert result.returncode == 2 and f"duplicate manifest key: {field}" in result.stderr, result
        assert not trace.exists() and not result.stdout
        assert subprocess.run(["git", "-C", str(bare), "cat-file", "-e", one],
                              capture_output=True).returncode != 0
    # The actual audit consumer requires a nonempty list of nodes.
    # Preparation must not claim readiness (or fetch raw missing pins)
    # for an invalid container, even when its master commit is available.
    audit = Path(script).with_name("audit_cumulative_pr_stack.py")
    failures = []
    for nodes in ([], {}, "", {"node": {}}, "not a list", None, True):
        manifest.write_text(json.dumps({"master": anchor, "nodes": nodes}))
        consumer = subprocess.run([sys.executable, str(audit), "--repo", str(bare),
                                   "--manifest", str(manifest)], text=True, capture_output=True)
        assert consumer.returncode == 2 and json.loads(consumer.stdout)["error"] == "nodes must be a nonempty list", consumer
        trace.unlink(missing_ok=True)
        result = subprocess.run([sys.executable, script, "--repo", str(bare),
                                 "--minimum-free-mib", "0", "--manifest", str(manifest),
                                 "--fetch-remote", "origin"], text=True, capture_output=True,
                                env=dict(os.environ, GIT_TRACE=str(trace)))
        if not (result.returncode == 2 and "nodes must be a nonempty list" in result.stderr
                and not trace.exists() and not result.stdout):
            failures.append((nodes, result.returncode, result.stdout, result.stderr))
    assert not failures, failures
    manifest.write_text(json.dumps({"master": anchor, "nodes": []}))
    trace.unlink(missing_ok=True)
    result = subprocess.run([sys.executable, script, "--repo", str(bare),
                             "--minimum-free-mib", "0", "--manifest", str(manifest),
                             "--oid", one, "--fetch-remote", "origin"], text=True, capture_output=True,
                            env=dict(os.environ, GIT_TRACE=str(trace)))
    assert result.returncode == 2 and "nodes must be a nonempty list" in result.stderr, result
    assert not trace.exists() and not result.stdout
    assert subprocess.run(["git", "-C", str(bare), "cat-file", "-e", one],
                          capture_output=True).returncode != 0
    # Escaped spelling of a unique key is still ordinary valid JSON.
    manifest.write_text(valid_manifest.replace('"master":', '"m\\u0061ster":', 1))
    data, _ = run([], "--manifest", str(manifest), status=1)
    assert data["requested"] == [anchor, one, two]
    manifest.write_text(valid_manifest)
    data, _ = run([], "--manifest", str(manifest), status=1)
    assert data["requested"] == [anchor, one, two]
    data, log = run([one], "--manifest", str(manifest), "--fetch-remote", "origin")
    assert data["status"] == "ready" and data["fetched"] == [one, two]
    assert log.count("built-in: git fetch") == 1, log
    assert log.count("built-in: git cat-file") == 2, log
    assert refs(bare) == old_refs and refs(source) == old_source_refs
    assert fetch_head() == old_fetch_head and (bare / "config").read_bytes() == old_config
    tree = git(bare, "rev-parse", two + "^{tree}")
    blob = git(bare, "rev-parse", two + ":two")
    data, log = run([two, tree, blob], "--fetch-remote", "origin")
    assert data["objects"] == {two: "commit", tree: "tree", blob: "blob"}
    assert data["fetched"] == [] and "built-in: git fetch" not in log
    assert log.count("built-in: git cat-file") == 1, log
    # Generic requests retain all four object kinds, including a tag.
    data, log = run([tag], "--fetch-remote", "origin")
    assert data["objects"] == {tag: "tag"}
    good_manifest = manifest.read_text()
    data, log = run([tree, blob, tag], "--manifest", str(manifest))
    assert data["status"] == "ready" and data["objects"][tree] == "tree"
    assert data["objects"][blob] == "blob" and data["objects"][tag] == "tag"
    assert log.count("built-in: git cat-file") == 1
    # Every audit field is commit-only, even if its OID is also a raw request.
    for field, kind, wrong in (
        ("master", "blob", blob),
        ("parent_head", "tree", tree),
        ("head", "tag", tag),
        ("merge_base", "blob", blob),
    ):
        malformed = json.loads(good_manifest)
        target = malformed if field == "master" else malformed["nodes"][0]
        target[field] = wrong
        manifest.write_text(json.dumps(malformed))
        data, log = run([wrong, three], "--manifest", str(manifest), "--fetch-remote", "origin", status=2)
        assert data["status"] == "error" and f"expected commit, found {kind}" in data["error"], data
        assert data["objects"][wrong] == kind and three in data["missing"]
        assert data["fetched"] == [] and "built-in: git fetch" not in log
        assert log.count("built-in: git cat-file") == 1
    # A previously missing pin must also be checked after acquisition.
    absent_blob = git(source, "rev-parse", three + ":three")
    malformed = json.loads(good_manifest)
    malformed["nodes"][0]["head"] = absent_blob
    manifest.write_text(json.dumps(malformed))
    data, log = run([], "--manifest", str(manifest), status=1)
    assert data["missing"] == [absent_blob]
    data, log = run([], "--manifest", str(manifest), "--fetch-remote", "origin", status=2)
    assert data["fetched"] == [absent_blob] and data["objects"][absent_blob] == "blob", data
    assert "expected commit, found blob" in data["error"] and data["missing"] == []
    assert log.count("built-in: git fetch") == 1 and log.count("built-in: git cat-file") == 2
    # Restore valid manifest; the detached fetched object remains available.
    manifest.write_text(good_manifest)
    data, log = run([absent_blob], "--manifest", str(manifest))
    assert data["status"] == "ready" and data["objects"][absent_blob] == "blob"
    assert "built-in: git fetch" not in log and log.count("built-in: git cat-file") == 1
    data, log = run(["0" * len(anchor)], "--fetch-remote", "nonexistent", status=2)
    assert "configured remote" in data["error"] and "built-in: git fetch" not in log
    data, log = run([anchor], status=2, min_free="9999999999999")
    assert "free space" in data["error"] and "built-in: git fetch" not in log
    data, _ = run([anchor], repo=source, status=2)
    assert "bare repository" in data["error"]
    with (bare / "kswiftk-verification-git.lock").open("r+") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data, log = run([one], status=2)
        assert "lock" in data["error"] and "built-in: git fetch" not in log
    assert refs(bare) == old_refs and refs(source) == old_source_refs
    assert fetch_head() == old_fetch_head and (bare / "config").read_bytes() == old_config
    # Actual configured local upload-pack children must not outlive their
    # fetch timeout. Use a finite worker so even the old-red run is bounded.
    timeout_bare = root / "timeout.git"
    subprocess.run(["git", "clone", "-q", "--bare", "--no-hardlinks",
                    str(source), str(timeout_bare)], check=True)
    pending = commit("timeout-target")
    upload = root / "timed-upload-pack"
    upload.write_text("""#!/usr/bin/env python3
import json
import os
from pathlib import Path
import time
Path(os.environ["STARTED"]).write_text(json.dumps({
    "group": os.getpgrp(), "session": os.getsid(0),
}))
if os.environ["MODE"] == "early-exit" and os.fork():
    os.write(1, b"garbage\\n")
    os._exit(9)
time.sleep(4)
Path(os.environ["COMPLETED"]).write_text("finished")
""")
    upload.chmod(0o755)
    git(timeout_bare, "config", "remote.origin.uploadpack", str(upload))
    timeout_config = (timeout_bare / "config").read_bytes()
    timeout_refs = refs(timeout_bare)
    timeout_fetch_head = timeout_bare / "FETCH_HEAD"
    for mode in ("running", "early-exit"):
        started, completed = root / ("started-" + mode), root / ("completed-" + mode)
        env = dict(os.environ, STARTED=str(started), COMPLETED=str(completed), MODE=mode)
        result = subprocess.run(
            [sys.executable, script, "--repo", str(timeout_bare), "--minimum-free-mib", "0",
             "--timeout", "2", "--oid", pending, "--fetch-remote", "origin"],
            env=env, capture_output=True, text=True, timeout=15)
        assert result.returncode == 2 and not result.stderr, result
        data = json.loads(result.stdout)
        assert data["status"] == "error" and "timed out after 2 seconds" in data["error"], data
        assert data["fetched"] == [] and data["missing"] == [pending]
        assert started.exists(), "local upload-pack must have started"
        # The finite worker would write its completion marker after four
        # seconds. Wait past that deadline even on old-red, so no fixture
        # child is left using the temporary repository on assertion failure.
        time.sleep(4.5)
        assert not completed.exists(), ("upload-pack survived timeout", mode)
        identity = json.loads(started.read_text())
        assert identity["group"] == identity["session"] != os.getpgrp(), identity
        assert refs(timeout_bare) == timeout_refs
        assert not timeout_fetch_head.exists()
        assert (timeout_bare / "config").read_bytes() == timeout_config
        # The lock is released and ordinary local inspection still works.
        data, log = run([pending], repo=timeout_bare, status=1)
        assert data["missing"] == [pending] and "built-in: git fetch" not in log
print("verification Git object preparation: PASS")
PY
