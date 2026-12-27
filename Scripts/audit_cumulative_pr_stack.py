#!/usr/bin/env python3
"""Read-only-ref audit of pinned PR dependency stacks.

Input (from authenticated PR metadata or verified local Git objects):
  {"master":"<full commit SHA>", "master_ref":"refs/heads/master",
   "nodes":[{"id":123,"parent":null,"parent_head":"<master SHA>",
             "head":"<PR SHA>","merge_base":"<true merge-base SHA>"},
            {"id":124,"parent":123,"parent_head":"<PR 123 SHA>",
             "head":"<PR SHA>","merge_base":"<true merge-base SHA>"}]}
Nodes need not be ordered. Optional head_ref per node and master_ref
must be fully qualified local refs; their exact values are checked before
and after the audit. For a shallow repository only, allow_shallow_base=true
permits a caller-authenticated merge_base when local history cannot prove
it. The audit does not intentionally change refs, tracked worktree files,
the index, PRs, or queues. Git may write detached merge trees/commits to its
object database, and merge-tree commands that time out can leave untracked
.merge_file_* scratch files. Configured local merge drivers can write files;
the audit cannot constrain arbitrary driver side effects. Run with --repo
pointing to a dedicated disposable audit repository, not a shared developer
worktree. Never delete files merely because they match a scratch-name pattern.
All Git transports are disabled.
Exit 0: clean; 1: conflict/blocked; 2: invalid or unknown.
"""

import argparse
import json
import os
import re
import signal
import subprocess
import sys
from pathlib import Path


class AuditError(Exception):
    pass


class Git:
    def __init__(self, repo: Path, timeout: int):
        self.repo = repo
        self.timeout = timeout
        self.env = dict(os.environ, GIT_NO_LAZY_FETCH="1", GIT_OPTIONAL_LOCKS="0",
                        GIT_TERMINAL_PROMPT="0", GIT_NO_REPLACE_OBJECTS="1",
                        GIT_ALLOW_PROTOCOL="", LC_ALL="C",
                        GIT_AUTHOR_NAME="Cumulative stack audit",
                        GIT_AUTHOR_EMAIL="stack-audit@example.invalid",
                        GIT_COMMITTER_NAME="Cumulative stack audit",
                        GIT_COMMITTER_EMAIL="stack-audit@example.invalid",
                        GIT_AUTHOR_DATE="2000-01-01T00:00:00+00:00",
                        GIT_COMMITTER_DATE="2000-01-01T00:00:00+00:00")
        # Pin provenance to the selected repository, not the caller's Git
        # routing or command-config overrides. Preserve ordinary repo config.
        for name in tuple(self.env):
            if name in {
                "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
                "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES",
                "GIT_QUARANTINE_PATH", "GIT_NAMESPACE", "GIT_SHALLOW_FILE",
                "GIT_GRAFT_FILE", "GIT_REPLACE_REF_BASE", "GIT_CONFIG",
                "GIT_CONFIG_COUNT", "GIT_CONFIG_PARAMETERS", "GIT_CONFIG_GLOBAL",
                "GIT_CONFIG_SYSTEM", "GIT_CONFIG_NOSYSTEM",
                "GIT_PROTOCOL_FROM_USER", "GIT_DEFAULT_HASH",
            } or name.startswith(("GIT_CONFIG_KEY_", "GIT_CONFIG_VALUE_")):
                self.env.pop(name, None)
        object_format = self.run("rev-parse", "--show-object-format").stdout.strip()
        lengths = {b"sha1": 40, b"sha256": 64}
        if object_format not in lengths:
            raise AuditError("unsupported Git object format")
        self.sha_pattern = re.compile(r"[0-9a-f]{" + str(lengths[object_format]) + r"}")
        self.shallow = self.run("rev-parse", "--is-shallow-repository").stdout.strip() == b"true"

    def run(self, *args, allowed=(0,), stdin=None):
        try:
            argv = ["git", "-C", str(self.repo), "-c", "commit.gpgSign=false",
                    "-c", "gc.auto=0", "-c", "maintenance.auto=false", *args]
            if os.name != "posix":
                result = subprocess.run(
                    argv, input=stdin, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                    env=self.env, timeout=self.timeout, check=False)
            else:
                # A local merge-tree can launch a configured merge driver.
                # Own this Git session so a timeout stops only its group.
                with subprocess.Popen(
                    argv, stdin=subprocess.PIPE if stdin is not None else None,
                    stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                    env=self.env, start_new_session=True,
                ) as child:
                    try:
                        stdout, stderr = child.communicate(input=stdin, timeout=self.timeout)
                    except subprocess.TimeoutExpired:
                        # Do not poll/reap before signalling: the unreaped
                        # leader reserves the group ID even if it exited.
                        if child.returncode is None:
                            try:
                                os.killpg(child.pid, signal.SIGKILL)
                            except ProcessLookupError:
                                pass
                        # Close pipes and reap the direct child without
                        # waiting for a drain of inherited output handles.
                        raise
                    except BaseException:
                        child.kill()
                        raise
                    result = subprocess.CompletedProcess(argv, child.returncode, stdout, stderr)
        except (OSError, subprocess.TimeoutExpired) as error:
            raise AuditError(f"git {args[0]}: {error}") from error
        if result.returncode not in allowed:
            err = result.stderr.decode(errors="replace").strip()
            raise AuditError(f"git {args[0]} exited {result.returncode}: {err}")
        return result

    def exact_sha(self, value, label, kind="commit"):
        if not isinstance(value, str) or not self.sha_pattern.fullmatch(value):
            raise AuditError(f"{label}: expected full lowercase {kind} SHA")
        actual_type = self.run("cat-file", "-t", value).stdout.strip().decode()
        if actual_type != kind:
            raise AuditError(f"{label}: expected {kind}, found {actual_type}")
        return value

    def check_ref(self, ref, expected, label):
        if ref is None:
            return
        if not isinstance(ref, str) or not ref.startswith(("refs/heads/", "refs/remotes/")):
            raise AuditError(f"{label}: expected full local branch ref")
        self.run("check-ref-format", ref)
        actual = self.run("rev-parse", "--verify", "--end-of-options", ref + "^{commit}").stdout.strip().decode()
        if actual != expected:
            raise AuditError(f"{label}: ref moved: expected {expected}, actual {actual}")

    def verify_base(self, parent_head, head, base, allow_shallow):
        result = self.run("merge-base", "--all", parent_head, head, allowed=(0, 1))
        actual = result.stdout.decode().splitlines()
        if result.returncode == 0 and actual == [base]:
            return "local-verified"
        if result.returncode == 1 and not actual and self.shallow and allow_shallow:
            return "caller-verified-shallow"
        raise AuditError(f"merge base mismatch or unavailable: expected {base}, actual {actual}")

    def merge(self, base, parent, head):
        result = self.run("merge-tree", "--write-tree", "--no-messages", "-z",
                          f"--merge-base={base}", parent, head, allowed=(0, 1))
        fields = result.stdout.split(b"\0")
        if not fields or not fields[0]:
            raise AuditError("merge-tree did not emit a tree")
        tree = self.exact_sha(fields[0].decode(), "merge-tree result", kind="tree")
        conflicts = {}
        for field in fields[1:]:
            if not field:
                continue
            match = re.fullmatch(rb"([0-7]{6}) ([0-9a-f]+) ([123])\t(.*)", field, flags=re.S)
            if not match:
                raise AuditError("unexpected merge-tree output")
            mode, oid, stage, path = match.groups()
            oid = oid.decode()
            if not self.sha_pattern.fullmatch(oid):
                raise AuditError("invalid merge-tree stage object")
            # Preserve tabs, newlines and non-UTF-8 path bytes losslessly.
            path = os.fsdecode(path)
            stages = conflicts.setdefault(path, {})
            if stage.decode() in stages:
                raise AuditError("duplicate merge-tree stage")
            stages[stage.decode()] = {"mode": mode.decode(), "oid": oid}
        if (result.returncode == 0) != (not conflicts):
            raise AuditError("merge-tree status and conflict entries disagree")
        return {"status": "clean" if result.returncode == 0 else "conflict",
                "tree": tree, "conflicts": conflicts}

    def detached(self, tree, previous, head):
        args = ["commit-tree", tree, "-p", previous]
        if head != previous:
            args.extend(["-p", head])
        oid = self.run(*args, stdin=b"Cumulative PR stack projection\n").stdout.strip().decode()
        return self.exact_sha(oid, "detached projection")


def read_manifest(path):
    def unique_keys(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                raise AuditError(f"duplicate manifest key: {key}")
            result[key] = value
        return result

    try:
        return json.loads(Path(path).read_text(encoding="utf-8"), object_pairs_hook=unique_keys)
    except (OSError, UnicodeError, json.JSONDecodeError) as error:
        raise AuditError(f"manifest: {error}") from error


def node_id(value):
    return (type(value) is int and value > 0) or (isinstance(value, str) and bool(value))


def validate(git, manifest):
    if not isinstance(manifest, dict) or set(manifest) - {"master", "master_ref", "nodes", "allow_shallow_base"}:
        raise AuditError("invalid manifest fields")
    # Parent/head/base pins repeat throughout a stack. A successful exact
    # commit-type check is immutable for this full object ID; reuse it
    # only within this validation. Never cache refs or merge-base results.
    verified_pins = set()

    def exact_commit(value, label):
        if isinstance(value, str) and value in verified_pins:
            return value
        sha = git.exact_sha(value, label)
        verified_pins.add(sha)
        return sha

    master = exact_commit(manifest.get("master"), "master")
    allow_shallow = manifest.get("allow_shallow_base", False)
    if type(allow_shallow) is not bool:
        raise AuditError("allow_shallow_base must be boolean")
    items = manifest.get("nodes")
    if not isinstance(items, list) or not items:
        raise AuditError("nodes must be a nonempty list")
    by_id = {}
    for item in items:
        if (not isinstance(item, dict)
                or not {"id", "parent", "parent_head", "head", "merge_base"} <= set(item)
                or set(item) - {"id", "parent", "parent_head", "head", "merge_base", "head_ref"}):
            raise AuditError("invalid node fields")
        ident = item["id"]
        parent = item["parent"]
        if not node_id(ident) or ident in by_id or (parent is not None and not node_id(parent)):
            raise AuditError("invalid or duplicate node id/parent")
        for field in ("parent_head", "head", "merge_base"):
            exact_commit(item[field], f"node {ident} {field}")
        by_id[ident] = item
    # Validate every edge and local base before writing any projected objects.
    verified = {}
    for ident, item in by_id.items():
        parent = item["parent"]
        if parent is not None and parent not in by_id:
            raise AuditError(f"node {ident}: unknown parent {parent}")
        expected = master if parent is None else by_id[parent]["head"]
        if item["parent_head"] != expected:
            raise AuditError(f"node {ident}: parent_head does not match pinned parent")
        verified[ident] = git.verify_base(expected, item["head"], item["merge_base"], allow_shallow)
    ordered = []
    pending = dict(by_id)
    while pending:
        ready = [ident for ident, item in pending.items()
                 if item["parent"] is None or item["parent"] not in pending]
        if not ready:
            raise AuditError("node dependency cycle")
        for ident in ready:
            ordered.append(pending.pop(ident))
    return master, ordered, verified


def check_refs(git, manifest, master, nodes):
    git.check_ref(manifest.get("master_ref"), master, "master")
    for item in nodes:
        git.check_ref(item.get("head_ref"), item["head"], f"node {item['id']}")


def audit(git, manifest):
    master, nodes, verified = validate(git, manifest)
    check_refs(git, manifest, master, nodes)
    report = {"master": master, "status": "clean", "nodes": []}
    done = {}
    for item in nodes:
        ident, parent = item["id"], item["parent"]
        head, base, direct_parent = item["head"], item["merge_base"], item["parent_head"]
        direct = git.merge(base, direct_parent, head)
        row = {"id": ident, "parent": parent, "head": head,
               "parent_head": direct_parent, "merge_base": base,
               "base_evidence": verified[ident], "direct": direct}
        if parent is not None and done[parent]["cumulative"]["status"] != "clean":
            row["cumulative"] = {"status": "blocked", "blocked_by": parent}
        else:
            cumulative_parent = master if parent is None else done[parent]["cumulative"]["projected_commit"]
            cumulative = dict(direct) if cumulative_parent == direct_parent else git.merge(base, cumulative_parent, head)
            cumulative["parent"] = cumulative_parent
            if cumulative["status"] == "clean":
                cumulative["projected_commit"] = git.detached(cumulative["tree"], cumulative_parent, head)
            row["cumulative"] = cumulative
        done[ident] = row
        report["nodes"].append(row)
        if row["direct"]["status"] != "clean" or row["cumulative"]["status"] != "clean":
            report["status"] = "conflict"
    check_refs(git, manifest, master, nodes)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=Path("."),
                        help="dedicated disposable audit repository (default: current directory)")
    parser.add_argument("--manifest", required=True)
    parser.add_argument("--git-timeout", type=int, default=60)
    args = parser.parse_args()
    try:
        if args.git_timeout <= 0:
            raise AuditError("git timeout must be positive")
        report = audit(Git(args.repo, args.git_timeout), read_manifest(args.manifest))
    except (AuditError, UnicodeError) as error:
        print(json.dumps({"status": "error", "error": str(error)}, ensure_ascii=True))
        return 2
    print(json.dumps(report, indent=2, ensure_ascii=True))
    return 0 if report["status"] == "clean" else 1


if __name__ == "__main__":
    sys.exit(main())
