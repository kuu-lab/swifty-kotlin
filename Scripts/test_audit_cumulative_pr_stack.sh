#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
audit="$scripts/audit_cumulative_pr_stack.py"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
repo="$scratch/repo"
git init -q -b master "$repo"
git -C "$repo" config user.name 'Stack audit test'
git -C "$repo" config user.email 'stack-audit@example.invalid'
git -C "$repo" config commit.gpgSign false
commit() {
    git -C "$repo" add .
    git -C "$repo" commit -qm "$1"
    git -C "$repo" rev-parse HEAD
}
printf 'throwing old ABI\n' > "$repo/abi row.txt"
printf 'base\n' > "$repo/root.txt"
printf 'base\n' > "$repo/sibling.txt"
printf 'base\n' > "$repo/grand.txt"
base="$(commit base)"
git -C "$repo" checkout -qb pr-root
printf 'root change\n' > "$repo/root.txt"
root="$(commit root)"
git -C "$repo" checkout -qb pr-child
printf 'throwing new ABI and outThrown\n' > "$repo/abi row.txt"
child="$(commit child)"
git -C "$repo" checkout -qb pr-grand
printf 'grand change\n' > "$repo/grand.txt"
grand="$(commit grand)"
git -C "$repo" checkout -qb pr-sibling "$root"
printf 'sibling change\n' > "$repo/sibling.txt"
sibling="$(commit sibling)"
git -C "$repo" checkout -q master
printf 'nonthrowing old ABI\n' > "$repo/abi row.txt"
master="$(commit master)"
make_manifest() {
    python3 - "$scratch/manifest.json" "$1" "$base" "$root" "$child" "$grand" "$sibling" <<'PY'
import json
import sys
path, master, base, root, child, grand, sibling = sys.argv[1:]
nodes = [
    {"id": 3, "parent": 2, "parent_head": child, "head": grand,
     "merge_base": child, "head_ref": "refs/heads/pr-grand"},
    {"id": 4, "parent": 1, "parent_head": root, "head": sibling,
     "merge_base": root, "head_ref": "refs/heads/pr-sibling"},
    {"id": 2, "parent": 1, "parent_head": root, "head": child,
     "merge_base": root, "head_ref": "refs/heads/pr-child"},
    {"id": 1, "parent": None, "parent_head": master, "head": root,
     "merge_base": base, "head_ref": "refs/heads/pr-root"},
]
with open(path, "w") as dst:
    json.dump({"master": master, "master_ref": "refs/heads/master", "nodes": nodes}, dst)
PY
}
run_audit() {
    local expected="$1" output="$2" code=0
    python3 "$audit" --repo "$repo" --manifest "$scratch/manifest.json" > "$output" || code=$?
    if [[ "$code" != "$expected" ]]; then
        cat "$output"
        echo "Expected exit $expected, got $code" >&2
        exit 1
    fi
}
make_manifest "$master"
# Repeated exact commit pins need only one successful type check per
# validation; a separate invocation must not inherit any cached result.
python3 -B - "$scripts" "$repo" "$scratch/manifest.json" <<'PYMEMO'
import json
from pathlib import Path
import sys
sys.path.insert(0, sys.argv[1])
import audit_cumulative_pr_stack as audit

class CountGit(audit.Git):
    def __init__(self, *args):
        self.checked = []
        super().__init__(*args)
    def run(self, *args, **kwargs):
        if args[:2] == ("cat-file", "-t"):
            self.checked.append(args[2])
        return super().run(*args, **kwargs)

manifest = json.loads(Path(sys.argv[3]).read_text())
git = CountGit(Path(sys.argv[2]), 60)
pins = {manifest["master"], *(item[field] for item in manifest["nodes"]
                              for field in ("parent_head", "head", "merge_base"))}
first = audit.validate(git, manifest)
assert set(git.checked) == pins and len(git.checked) == len(pins), git.checked
git.checked.clear()
assert audit.validate(git, manifest) == first
assert set(git.checked) == pins and len(git.checked) == len(pins), git.checked
print("PASS one successful type check per exact commit pin and validation")
PYMEMO
snapshot_files() {
    python3 - "$repo" <<'PY_SNAPSHOT'
import hashlib, pathlib, sys
root = pathlib.Path(sys.argv[1])
for name in (".git/index", "abi row.txt", "root.txt", "sibling.txt", "grand.txt"):
    print(name, hashlib.sha256((root / name).read_bytes()).hexdigest())
PY_SNAPSHOT
}
git -C "$repo" show-ref > "$scratch/refs-before"
git -C "$repo" status --porcelain > "$scratch/status-before"
snapshot_files > "$scratch/files-before"
run_audit 1 "$scratch/conflict.json"
run_audit 1 "$scratch/repeat.json"
cmp "$scratch/conflict.json" "$scratch/repeat.json"
python3 - "$scratch/conflict.json" "$repo" "$master" <<'PY'
import json
import subprocess
import sys
p, repo, master = sys.argv[1:]
report = json.load(open(p))
assert report["status"] == "conflict" and report["master"] == master
rows = {row["id"]: row for row in report["nodes"]}
assert set(rows) == {1, 2, 3, 4}
assert all(row["direct"]["status"] == "clean" for row in rows.values())
assert rows[1]["cumulative"]["status"] == "clean"
assert rows[2]["cumulative"]["status"] == "conflict"
assert set(rows[2]["cumulative"]["conflicts"]) == {"abi row.txt"}
assert set(rows[2]["cumulative"]["conflicts"]["abi row.txt"]) == {"1", "2", "3"}
assert rows[3]["cumulative"] == {"status": "blocked", "blocked_by": 2}
assert rows[4]["cumulative"]["status"] == "clean"
projection = rows[4]["cumulative"]["projected_commit"]
def show(path):
    return subprocess.check_output(["git", "-C", repo, "show", projection + ":" + path], text=True)
assert show("root.txt") == "root change\n"
assert show("sibling.txt") == "sibling change\n"
assert show("abi row.txt") == "nonthrowing old ABI\n"
assert rows[2]["cumulative"]["parent"] == rows[1]["cumulative"]["projected_commit"]
print("PASS exact direct-clean/cumulative-conflict, blocked descendant, clean sibling and deterministic projection")
PY
git -C "$repo" show-ref > "$scratch/refs-after"
snapshot_files > "$scratch/files-after"
git -C "$repo" status --porcelain > "$scratch/status-after"
cmp "$scratch/refs-before" "$scratch/refs-after"
cmp "$scratch/status-before" "$scratch/status-after"
cmp "$scratch/files-before" "$scratch/files-after"
echo 'PASS original refs/index/worktree unchanged'
# A replacement commit changes the apparent master tree and ancestry.
# The exact pinned audit must ignore it, even when inherited env overrides
# Git routing and config. The fixture's replace ref itself remains untouched.
git -C "$repo" replace "$master" "$root"
git -C "$repo" show-ref > "$scratch/replace-before"
(
    export GIT_OBJECT_DIRECTORY="$scratch/nonexistent-objects"
    export GIT_ALTERNATE_OBJECT_DIRECTORIES="$scratch/nonexistent-alternates"
    export GIT_QUARANTINE_PATH="$scratch/nonexistent-quarantine"
    export GIT_DIR="$scratch/nonexistent-git" GIT_WORK_TREE="$scratch"
    export GIT_NO_REPLACE_OBJECTS=0 GIT_NO_LAZY_FETCH=0 GIT_ALLOW_PROTOCOL=all
    export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.bare GIT_CONFIG_VALUE_0=true
    export GIT_CONFIG_GLOBAL="$scratch/nonexistent-config"
    run_audit 1 "$scratch/inherited-override.json"
)
cmp "$scratch/conflict.json" "$scratch/inherited-override.json"
git -C "$repo" show-ref > "$scratch/replace-after"
cmp "$scratch/replace-before" "$scratch/replace-after"
git -C "$repo" replace -d "$master" >/dev/null
echo 'PASS inherited Git routing/config and replace ref ignored'
printf 'throwing old ABI\n' > "$repo/abi row.txt"
master2="$(commit 'master restores original ABI row')"
run_audit 2 "$scratch/stale.json"
grep -q 'ref moved' "$scratch/stale.json"
make_manifest "$master2"
run_audit 0 "$scratch/clean.json"
python3 - "$scratch/clean.json" "$repo" "$master2" <<'PY'
import json, subprocess, sys
p, repo, master = sys.argv[1:]
d = json.load(open(p))
assert d["status"] == "clean" and d["master"] == master
rows = {r["id"]: r for r in d["nodes"]}
assert all(r["cumulative"]["status"] == "clean" for r in rows.values())
projection = rows[3]["cumulative"]["projected_commit"]
def show(path):
    return subprocess.check_output(["git", "-C", repo, "show", projection + ":" + path], text=True)
assert show("abi row.txt") == "throwing new ABI and outThrown\n"
assert show("grand.txt") == "grand change\n"
assert show("sibling.txt") == "base\n"
print("PASS stale pinned master rejected; re-pinned master produces clean projection")
PY
cp "$scratch/manifest.json" "$scratch/good.json"
for mutation in unknown missing-parent stale-parent duplicate bad-base cycle unknown-field; do
    python3 - "$scratch/good.json" "$scratch/manifest.json" "$mutation" <<'PY'
import json, sys
source, dest, mutation = sys.argv[1:]
d = json.load(open(source))
if mutation == "unknown":
    d["nodes"][0]["head"] = "0" * len(d["master"])
elif mutation == "missing-parent":
    d["nodes"][0]["parent"] = 999
elif mutation == "stale-parent":
    d["nodes"][0]["parent_head"] = d["master"]
elif mutation == "duplicate":
    d["nodes"].append(d["nodes"][0])
elif mutation == "bad-base":
    d["nodes"][0]["merge_base"] = d["nodes"][0]["head"]
elif mutation == "cycle":
    # A self-edge must not recurse or publish a fake clean projection.
    d["nodes"][0]["parent"] = 3
    d["nodes"][0]["parent_head"] = d["nodes"][0]["head"]
    d["nodes"][0]["merge_base"] = d["nodes"][0]["head"]
elif mutation == "unknown-field":
    d["unexpected"] = True
with open(dest, "w") as fp:
    json.dump(d, fp)
PY
    run_audit 2 "$scratch/invalid-$mutation.json"
    python3 - "$scratch/invalid-$mutation.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["status"] == "error" and "nodes" not in d
PY
done
printf '{"master": "one", "master": "two"}' > "$scratch/manifest.json"
run_audit 2 "$scratch/duplicate-key.json"
grep -q 'duplicate manifest key' "$scratch/duplicate-key.json"
echo 'PASS malformed manifest, unknown object, wrong base, duplicate and cyclic graph fail closed'
