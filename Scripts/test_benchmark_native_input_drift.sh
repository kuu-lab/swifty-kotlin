#!/usr/bin/env bash
# A successful compiler must not certify a benchmark against changed inputs.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/repo" "$tmp/resources"
git -C "$tmp/repo" init -q
git -C "$tmp/repo" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture
head=$(git -C "$tmp/repo" rev-parse HEAD)
printf source > "$tmp/resources/source.kt"
printf lean > "$tmp/lean"
printf llvm > "$tmp/llvm"
printf fixture > "$tmp/fixture.kt"
cat > "$tmp/compiler" <<'PY'
#!/usr/bin/env python3
import os,pathlib,sys
args=sys.argv[1:]
out=pathlib.Path(args[args.index("-o")+1])
out.write_text("KIR")
target=os.environ.get("MUTATE_TARGET")
if target:
    path=pathlib.Path(target)
    if os.environ.get("REMOVE_INPUT")=="1":
        path.unlink()
    else:
        with path.open("ab") as f:
            f.write(b"\n")
print("===== Phase Timing Summary =====",file=sys.stderr)
PY
chmod +x "$tmp/compiler"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8 --fixture "$tmp/fixture.kt")
benchmark() { python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" "$@"; }
unset MUTATE_TARGET REMOVE_INPUT
benchmark --output-dir "$tmp/healthy"
# A declared resource directory read failure must stop before starting the
# compiler. Inject scandir so this works even under privileged CI.
mkdir "$tmp/resources/Hidden"
printf hidden > "$tmp/resources/Hidden/hidden.kt"
python3 - "$script_dir/benchmark_native_stdlib.py" "$tmp/resources/Hidden" "${common[@]}" --output-dir "$tmp/denied-source" <<'PYDENIED'
import errno, os, pathlib, runpy, sys
from unittest.mock import patch
script, blocked, *args = sys.argv[1:]
blocked = pathlib.Path(blocked)
real_scandir = os.scandir
def denied(path):
    if pathlib.Path(path) == blocked:
        raise PermissionError(errno.EACCES, "injected resource traversal denial", str(blocked))
    return real_scandir(path)
sys.path.insert(0, str(pathlib.Path(script).parent))
sys.argv = [script, *args]
with patch("os.scandir", side_effect=denied):
    try:
        runpy.run_path(script, run_name="__main__")
    except SystemExit as error:
        status = error.code
assert status == 1, f"incomplete resource identity accepted: exit {status}"
assert not pathlib.Path(args[args.index("--output-dir") + 1]).exists(), "compiler output created"
PYDENIED
rm -rf "$tmp/resources/Hidden"
for name in compiler source lean llvm fixture; do
    case "$name" in
        compiler) target="$tmp/compiler" ;;
        source) target="$tmp/resources/source.kt" ;;
        lean) target="$tmp/lean" ;;
        llvm) target="$tmp/llvm" ;;
        fixture) target="$tmp/fixture.kt" ;;
    esac
    cp "$target" "$tmp/original"
    rc=0
    MUTATE_TARGET="$target" benchmark --output-dir "$tmp/changed-$name" || rc=$?
    if [[ ${1:-} == old-witness ]]; then [[ "$rc" == 0 ]]; else [[ "$rc" == 1 ]]; fi
    cp "$tmp/original" "$target"
done
rc=0
REMOVE_INPUT=1 MUTATE_TARGET="$tmp/lean" benchmark --output-dir "$tmp/removed-lean" || rc=$?
if [[ ${1:-} == old-witness ]]; then
    [[ "$rc" == 0 ]]
    echo 'Old recorder accepted five changed and one removed declared input'
    exit
fi
[[ "$rc" == 1 ]]
python3 - "$tmp" <<'PY'
import json,pathlib,sys
root=pathlib.Path(sys.argv[1])
def receipt(name):
    return json.loads((root/name/"receipt.json").read_text())
assert receipt("healthy")["success"] and receipt("healthy")["input_identity_unchanged"]
for case,identity in {"changed-compiler":"compiler","changed-source":"declared_stdlib_resources",
        "changed-lean":"declared_lean_library","changed-llvm":"llvm_library_override",
        "changed-fixture":"fixture","removed-lean":"declared_lean_library"}.items():
    r=receipt(case)
    assert r["exit_code"] == 0 and r["artifact_present"] and not r["success"]
    assert r["input_identity_unchanged"] is False and r["changed_declared_inputs"] == [identity]
PY
echo 'Native benchmark declared input changes rejected'

# Exact original resource identity framing and component ordering, including
# roots with lexical "..", and preservation of symlink/encoding error order.
python3 - "$tmp" "$script_dir" <<'PYPATH'
import hashlib, os, pathlib, sys
from unittest.mock import patch
sys.path.insert(0, sys.argv[2])
from benchmark_native_stdlib import tree_identity
os.chdir(sys.argv[1])
root=pathlib.Path("resource-paths")
root.mkdir()
for name, data in (("a/z", b"z"), ("a!/v", b"!"), ("a-/x", b"x"),
                   ("é", b"utf8"), ("line\nbreak", b"nl")):
    path=root/name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
(root/"empty").mkdir()

def reference(path):
    digest=hashlib.sha256()
    count=0
    for entry in sorted(path.rglob("*")):
        if entry.is_symlink():
            raise ValueError(f"resource tree contains a symlink: {entry}")
        if not entry.is_file():
            continue
        relative=entry.relative_to(path).as_posix().encode("utf-8")
        digest.update(len(relative).to_bytes(8,"big"))
        digest.update(relative)
        digest.update(hashlib.sha256(entry.read_bytes()).digest())
        count+=1
    if not count:
        raise ValueError("empty stdlib resource tree")
    return {"path":str(path),"sha256":digest.hexdigest(),"files":count}

def outcome(fn):
    try:
        return fn()
    except (ValueError, OSError) as error:
        return type(error), str(error)

for path in (root, root.absolute(), root/".."/root.name):
    expected=reference(path)
    assert expected["files"]==5
    original=pathlib.Path.relative_to
    calls=[0]
    def observed(path, *args, **kwargs):
        calls[0]+=1
        return original(path, *args, **kwargs)
    with patch.object(pathlib.Path,"relative_to",observed):
        assert tree_identity(path)==expected
    if os.sep=="/":
        assert calls[0]==0, calls

(root/"!link").symlink_to("a/z")
(root/"zlink").symlink_to("a/z")
if sys.platform=="linux":
    raw=root/os.fsdecode(b"raw-\xff")
    raw.write_bytes(b"raw")
assert outcome(lambda: tree_identity(root))==outcome(lambda: reference(root))
(root/"!link").unlink()
assert outcome(lambda: tree_identity(root))==outcome(lambda: reference(root))
(root/"zlink").unlink()
if sys.platform=="linux":
    assert outcome(lambda: tree_identity(root))==outcome(lambda: reference(root))
    raw.unlink()
empty=root/"empty"
assert outcome(lambda: tree_identity(empty))==outcome(lambda: reference(empty))
for missing in (root/"absent", root/"a/z"):
    assert outcome(lambda: tree_identity(missing))==outcome(lambda: reference(missing))
# The previous identity skips nonregular, nonsymlink leaf objects.
os.mkfifo(root/"fifo")
assert tree_identity(root)==reference(root)
(root/"fifo").unlink()
# A symlink used as the explicit root retains its original lexical identity.
pathlib.Path("resource-root-link").symlink_to(root, target_is_directory=True)
link=pathlib.Path("resource-root-link")
assert tree_identity(link)==reference(link)
print("PASS exact resource component order, lexical roots, symlink/encoding error precedence and no redundant relative conversion")
PYPATH
