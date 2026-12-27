#!/usr/bin/env bash
# Fake producer: prove snapshot identity, not kklib schema or runtime parity.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/repo" "$tmp/resources"
git -C "$tmp/repo" init -q
git -C "$tmp/repo" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture
head="$(git -C "$tmp/repo" rev-parse HEAD)"
printf source > "$tmp/resources/source.kt"
printf lean > "$tmp/lean"
printf llvm > "$tmp/llvm"
cat > "$tmp/compiler" <<'PY'
#!/usr/bin/env python3
import json, os, pathlib, sys
args = sys.argv[1:]
out = pathlib.Path(args[args.index("-o")+1])
assert "--stdlib-only" in args
out.mkdir()
(out/"inline-kir").mkdir()
(out/"empty-dir").mkdir()
(out/"manifest.json").write_text(json.dumps({
    "metadata":"metadata.bin", "inlineKIRDir":"inline-kir", "objects":["out.o"],
    "bundledMemberIndex":"bundled-members.bin", "bitcode":["out.bc"]
}))
if os.environ.get("FAKE_EMPTY_MANIFEST") == "1": (out/"manifest.json").write_bytes(b"")
(out/"metadata.bin").write_bytes(b"metadata")
(out/"inline-kir/f.kirbin").write_bytes(b"body")
(out/"bundled-members.bin").write_bytes(b"index")
(out/"out.o").write_bytes(os.environ.get("FAKE_OBJECT","object").encode())
(out/"out.bc").write_bytes(b"bitcode")
if os.environ.get("FAKE_LINK") == "1": (out/"link").symlink_to(out/"out.o")
if os.environ.get("FAKE_FIFO") == "1": os.mkfifo(out/"fifo")
print("===== Phase Timing Summary =====",file=sys.stderr)
for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Codegen", "Link"]:
    print(f"{phase}   100.00   11.1%", file=sys.stderr)
print("TOTAL   900.00   100.0%", file=sys.stderr)
PY
chmod +x "$tmp/compiler"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8)
benchmark() { python3 "$scripts/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$tmp/$1"; }
verify() { python3 "$scripts/verify_native_stdlib_artifact.py" "$tmp/$1/receipt.json"; }

benchmark good
python3 - "$tmp/good/receipt.json" <<'PY'
import hashlib,json,pathlib,sys
p=pathlib.Path(sys.argv[1]);r=json.loads(p.read_text())
assert r["success"] and r["exit_code"]==0 and r["product_validation"]=="not-run"
t=r["artifact_tree_identity"]
assert t["algorithm"]=="sha256-framed-type-path-content-v1"
assert t["files"]==6 and t["directories"]==2
assert t["manifest_sha256"]==r["artifact_identity"]["sha256"]
assert t["manifest_sha256"]==hashlib.sha256((p.parent/"KSwiftKStdlib.kklib/manifest.json").read_bytes()).hexdigest()
assert t["sha256"]!=t["manifest_sha256"] and len(t["sha256"])==64
PY
verify good | grep -F 'Product validation: not-run'
echo 'PASS full tree identity and existing manifest-only field'
cp -R "$tmp/good" "$tmp/copied"
verify copied
echo 'PASS byte-identical relocated tree and receipt'
# The producer never reports a successful nonempty artifact for an empty
# manifest. A receipt with self-consistent hashes cannot override that rule.
status=0
FAKE_EMPTY_MANIFEST=1 benchmark producer-empty || status=$?
[[ "$status" == 1 ]]
python3 - "$tmp/producer-empty/receipt.json" <<'PY'
import json,sys
with open(sys.argv[1]) as stream:
    receipt=json.load(stream)
assert receipt["exit_code"] == 0 and receipt["artifact_present"] is True
assert receipt["artifact_nonempty"] is False and receipt["success"] is False
PY
python3 - "$scripts" "$tmp" <<'PYEMPTY'
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys

scripts, root = map(Path, sys.argv[1:])
sys.path.insert(0, str(scripts))
from benchmark_native_stdlib import artifact_tree_identity

def verify(path):
    return subprocess.run([sys.executable, str(scripts/"verify_native_stdlib_artifact.py"), str(path)],
                          capture_output=True, text=True, timeout=5)

for folder, filename in (("empty-manifest", "manifest.json"), ("empty-other", "metadata.bin")):
    shutil.copytree(root/"good", root/folder)
    path = root/folder/"receipt.json"
    artifact = path.parent/"KSwiftKStdlib.kklib"
    (artifact/filename).write_bytes(b"")
    stale = verify(path)
    assert stale.returncode == 1 and not stale.stdout, stale
    assert "artifact tree identity changed or does not match the receipt" in stale.stderr, stale.stderr
    receipt = json.loads(path.read_text())
    actual = artifact_tree_identity(artifact)
    actual["path"] = receipt["artifact_tree_identity"]["path"]
    receipt["artifact_tree_identity"] = actual
    receipt["artifact_identity"]["sha256"] = actual["manifest_sha256"]
    assert receipt["success"] is True and receipt["artifact_nonempty"] is True
    path.write_text(json.dumps(receipt))
    checked = verify(path)
    if filename == "manifest.json":
        assert actual["manifest_sha256"] == hashlib.sha256(b"").hexdigest()
        assert checked.returncode == 1 and not checked.stdout, checked
        assert "artifact manifest is empty" in checked.stderr, checked.stderr
    else:
        # This is content-snapshot verification, not metadata schema parsing.
        assert checked.returncode == 0, checked.stderr
        assert "Product validation: not-run" in checked.stdout
PYEMPTY
echo 'PASS empty manifest rejected despite matching receipt; stale errors and other empty files preserved'
# Receipt discovery must never block waiting for a writer on a FIFO.
# Check the CLI directly with a portable bounded child wait.
python3 - "$scripts/verify_native_stdlib_artifact.py" "$tmp" <<'PYRECEIPT'
import os
from pathlib import Path
import subprocess
import sys

script, root = Path(sys.argv[1]), Path(sys.argv[2])
directory = root / "receipt-directory"
directory.mkdir()
fifo = root / "receipt-fifo"
os.mkfifo(fifo)
link = root / "receipt-link"
link.symlink_to(fifo)
regular_link = root / "receipt-regular-link"
regular_link.symlink_to(root / "good/receipt.json")
missing = root / "receipt-missing"
for path, expected in (
    (fifo, "receipt must be a regular file"),
    (link, "receipt must not be a symlink"),
    (regular_link, "receipt must not be a symlink"),
    (directory, "Is a directory"),
    (missing, "No such file or directory"),
):
    try:
        result = subprocess.run([sys.executable, str(script), str(path)],
                                capture_output=True, text=True, timeout=5)
    except subprocess.TimeoutExpired:
        raise AssertionError(f"verifier hung on {path.name}") from None
    assert result.returncode == 1 and not result.stdout, (path, result)
    assert expected in result.stderr, (path, result.stderr)
PYRECEIPT
echo 'PASS receipt FIFO rejected before read and existing path diagnostics retained'
reject_verify() {
    local name="$1" rc=0
    verify "$name" > "$tmp/verify.out" 2>&1 || rc=$?
    [[ "$rc" == 1 ]] || { echo "FAIL verifier accepted $name" >&2; cat "$tmp/verify.out" >&2; exit 1; }
    echo "PASS rejected $name"
}
# Copy the actual producer snapshot, changing only raw JSON field names.
# Ambiguous keys must never be reported as successful content verification.
python3 - "$tmp" <<'PYDUP'
from pathlib import Path
import json, re, shutil, sys
root = Path(sys.argv[1])
good = root / "good"
raw = (good / "receipt.json").read_bytes()
variants = (
    ("dup-schema", rb'"schema"\s*:\s*1', b'"schema":999,'),
    ("dup-equal-schema", rb'"schema"\s*:\s*1', b'"schema":1,'),
    ("dup-files", rb'"files"\s*:\s*6', b'"files":999,'),
    ("dup-tree", rb'"artifact_tree_identity"\s*:', b'"artifact_tree_identity":null,'),
    ("dup-escaped", rb'"schema"\s*:\s*1', b'"\\u0073chema":999,'),
    ("dup-stage", rb'"receipt_stage"\s*:', b'"receipt_stage":"started",'),
)
for name, pattern, prefix in variants:
    match = re.search(pattern, raw)
    assert match, name
    dst = root / name
    shutil.copytree(good, dst)
    (dst / "receipt.json").write_bytes(raw[:match.start()] + prefix + raw[match.start():])
# A unique escaped name and the existing optional stage default still
# express the same valid content snapshot. Unrelated unique fields stay
# permitted with the same verification scope.
for name, data in (
    ("unique-escaped", raw.replace(b'"schema"', b'"\\u0073chema"', 1)),
    ("optional-stage", None),
):
    dst = root / name
    shutil.copytree(good, dst)
    if data is None:
        receipt = json.loads(raw)
        receipt.pop("receipt_stage")
        receipt["unrelated_note"] = {"value": "ignored"}
        (dst / "receipt.json").write_text(json.dumps(receipt))
    else:
        assert data != raw
        (dst / "receipt.json").write_bytes(data)
PYDUP
for mode in dup-schema dup-equal-schema dup-files dup-tree dup-escaped dup-stage; do
    reject_verify "$mode"
    grep -F 'duplicate JSON object name in receipt' "$tmp/verify.out"
    if grep -Fq 'Verified artifact tree SHA-256' "$tmp/verify.out"; then
        echo "FAIL verifier emitted success for $mode" >&2
        exit 1
    fi
done
verify unique-escaped
verify optional-stage
echo 'PASS unique decoded receipt names in verified snapshots'
for mode in mutated deleted renamed empty-directory extra symlink special-file old-receipt manifest-receipt-mismatch started-receipt wrong-output-path; do
    cp -R "$tmp/good" "$tmp/$mode"
    artifact="$tmp/$mode/KSwiftKStdlib.kklib"
    case "$mode" in
      mutated) printf 'Body' > "$artifact/inline-kir/f.kirbin" ;; # same size, unchanged manifest
      deleted) rm "$artifact/metadata.bin" ;;
      renamed) mv "$artifact/out.o" "$artifact/out2.o" ;;
      empty-directory) rmdir "$artifact/empty-dir" ;;
      extra) printf extra > "$artifact/extra" ;;
      symlink) ln -s out.o "$artifact/linked" ;;
      special-file) mkfifo "$artifact/fifo" ;;
      old-receipt|manifest-receipt-mismatch|started-receipt|wrong-output-path)
        python3 - "$tmp/$mode/receipt.json" "$mode" <<'PY'
import json,pathlib,sys
p=pathlib.Path(sys.argv[1]);r=json.loads(p.read_text())
if sys.argv[2]=="old-receipt": r.pop("artifact_tree_identity")
elif sys.argv[2]=="started-receipt": r["receipt_stage"]="started"
elif sys.argv[2]=="wrong-output-path": r["argv"][-1]="/wrong/KSwiftKStdlib.kklib"
else: r["artifact_identity"]["sha256"]="0"*64
p.write_text(json.dumps(r))
PY
        ;;
    esac
    reject_verify "$mode"
done
# JSON booleans and integral floats must not masquerade as producer integers.
python3 - "$tmp" "$scripts" <<'PYINT'
import json,pathlib,shutil,sys
root=pathlib.Path(sys.argv[1])
sys.path.insert(0,sys.argv[2])
from benchmark_native_stdlib import artifact_tree_identity
good=root/"good"
for name, keys, value in (
    ("schema-bool", ("schema",), True),
    ("schema-float", ("schema",), 1.0),
    ("exit-bool", ("exit_code",), False),
    ("exit-float", ("exit_code",), 0.0),
    ("files-float", ("artifact_tree_identity","files"), 6.0),
    ("directories-float", ("artifact_tree_identity","directories"), 2.0),
):
    dst=root/name
    shutil.copytree(good,dst)
    p=dst/"receipt.json"
    receipt=json.loads(p.read_text())
    parent=receipt
    for key in keys[:-1]:
        parent=parent[key]
    parent[keys[-1]]=value
    p.write_text(json.dumps(receipt))
# A zero-directory snapshot is valid; bool False must not compare equal to it.
dst=root/"zero-directory"
shutil.copytree(good,dst)
artifact=dst/"KSwiftKStdlib.kklib"
shutil.rmtree(artifact/"inline-kir")
(artifact/"empty-dir").rmdir()
p=dst/"receipt.json"
receipt=json.loads(p.read_text())
original_path=receipt["artifact_tree_identity"]["path"]
receipt["artifact_tree_identity"]=artifact_tree_identity(artifact)
receipt["artifact_tree_identity"]["path"]=original_path
p.write_text(json.dumps(receipt))
shutil.copytree(dst,root/"directories-bool")
receipt["artifact_tree_identity"]["directories"]=False
(root/"directories-bool"/"receipt.json").write_text(json.dumps(receipt))
PYINT
verify zero-directory
for mode in schema-bool schema-float exit-bool exit-float files-float directories-float directories-bool; do
    reject_verify "$mode"
    if grep -Fq 'Verified artifact tree SHA-256' "$tmp/verify.out"; then
        echo "FAIL verifier emitted success for $mode" >&2
        exit 1
    fi
done
# Independent original framing/order oracle on a relative tree with unusual
# names, empty directories, and POSIX byte paths (including surrogateescape).
python3 - "$tmp" "$scripts" <<'PYPATH'
import hashlib, os, pathlib, stat, sys
from unittest.mock import patch
sys.path.insert(0,sys.argv[2])
from benchmark_native_stdlib import artifact_tree_identity
os.chdir(sys.argv[1])
root=pathlib.Path("byte-order")
root.mkdir()
entries = [("manifest.json", b"{}"), ("a!", b"!"), ("a/z", b"z"),
           ("a-/x", b"x"), ("é", b"utf8"), ("line\nbreak", b"newline"),
           ("empty", None)]
if sys.platform == "linux":
    entries.append((os.fsdecode(b"raw-\xff"), b"raw"))
for name, content in entries:
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    if content is None:
        path.mkdir()
    else:
        path.write_bytes(content)
def reference():
    paths = [pathlib.Path(directory) / name
             for directory, dirs, files in os.walk(root) for name in dirs + files]
    digest = hashlib.sha256()
    files = directories = 0
    for path in sorted(paths, key=lambda entry: os.fsencode(entry.relative_to(root))):
        relative = os.fsencode(path.relative_to(root).as_posix())
        if path.is_dir():
            digest.update(b"D")
            directories += 1
        else:
            digest.update(b"F")
            files += 1
        digest.update(len(relative).to_bytes(8, "big"))
        digest.update(relative)
        if path.is_file():
            digest.update(hashlib.sha256(path.read_bytes()).digest())
    return {"path":str(root), "algorithm":"sha256-framed-type-path-content-v1",
            "sha256":digest.hexdigest(), "files":files, "directories":directories,
            "manifest_sha256":hashlib.sha256(b"{}").hexdigest()}
expected = reference()
original = pathlib.Path.relative_to
calls = 0
def observed(path, *args, **kwargs):
    global calls
    calls += 1
    return original(path, *args, **kwargs)
with patch.object(pathlib.Path, "relative_to", observed):
    assert artifact_tree_identity(root) == expected
if os.sep == "/":
    assert calls == expected["files"] + expected["directories"], calls
# Byte ordering still decides first rejection, not traversal order/type.
(root / "bad-z").symlink_to("manifest.json")
os.mkfifo(root / "bad-a")
try:
    artifact_tree_identity(root)
except ValueError as error:
    assert str(error) == "stdlib artifact contains a special file: byte-order/bad-a"
else:
    raise AssertionError("accepted special file")
(root / "bad-a").unlink()
try:
    artifact_tree_identity(root)
except ValueError as error:
    assert str(error) == "stdlib artifact contains a symlink: byte-order/bad-z"
else:
    raise AssertionError("accepted symlink")
(root / "bad-z").unlink()
# The same file is still checked after its exact content has been read.
import benchmark_native_stdlib as producer
identity = producer.file_identity
def mutate(path):
    result = identity(path)
    if path == root / "a!":
        path.write_bytes(b"changed after read")
    return result
with patch.object(producer, "file_identity", mutate):
    try:
        artifact_tree_identity(root)
    except ValueError as error:
        assert str(error) == "stdlib artifact changed while hashing: byte-order/a!"
    else:
        raise AssertionError("accepted changed file")
print("PASS exact artifact byte order/framing, relative roots, mutation rejection and one path conversion per entry")
# An earlier file or directory can change after its own successful read.
# The receipt must not report the original partial tree as a completed snapshot.
import tempfile
for mutation in ("add", "modify-previous", "delete-previous", "rename-previous-dir"):
    with tempfile.TemporaryDirectory(dir=".") as owned:
        witness = pathlib.Path(owned)
        (witness / "manifest.json").write_bytes(b"{}")
        (witness / "a").write_bytes(b"abc")
        (witness / "z").write_bytes(b"z")
        (witness / "dir").mkdir()
        (witness / "dir" / "x").write_bytes(b"x")
        fired = []
        def mutate_earlier(path):
            result = identity(path)
            if path == witness / "z" and not fired:
                fired.append(mutation)
                if mutation == "add":
                    (witness / "dir" / "new").write_bytes(b"new")
                elif mutation == "modify-previous":
                    (witness / "a").write_bytes(b"changed")
                elif mutation == "delete-previous":
                    (witness / "a").unlink()
                else:
                    (witness / "dir").rename(witness / "other")
            return result
        before = artifact_tree_identity(witness)
        with patch.object(producer, "file_identity", mutate_earlier):
            try:
                artifact_tree_identity(witness)
            except ValueError as error:
                assert "stdlib artifact" in str(error) and "changed while hashing" in str(error), error
            else:
                raise AssertionError(f"accepted earlier artifact mutation: {mutation}")
        assert fired == [mutation]
        assert artifact_tree_identity(witness) != before, mutation
print("PASS artifact membership and already-read entry changes rejected before receipt")

PYPATH
FAKE_OBJECT=OBJECT benchmark other
verify other
# Same manifest bytes, distinct object bytes. Swapping the receipt is stale.
cp "$tmp/good/receipt.json" "$tmp/other/receipt.json"
reject_verify other
for mode in link fifo; do
    rc=0
    if [[ "$mode" == link ]]; then FAKE_LINK=1 benchmark "$mode" || rc=$?
    else FAKE_FIFO=1 benchmark "$mode" || rc=$?; fi
    [[ "$rc" == 1 ]]
    python3 - "$tmp/$mode/receipt.json" <<'PY'
import json,pathlib,sys
r=json.loads(pathlib.Path(sys.argv[1]).read_text())
assert r["exit_code"]==0 and not r["success"]
assert r["product_validation"]=="not-run"
assert "artifact_tree_identity" not in r and "artifact_identity_error" in r
assert r["wall_seconds"]>=0
PY
    echo "PASS producer rejected unhashable $mode and retained measurement receipt"
done

# Producer/release file identity hashes stream the entire payload without
# retaining a large pair of temporary read buffers.
python3 - "$tmp" "$scripts" <<'PYCHUNK'
import hashlib, os, pathlib, sys, tracemalloc
sys.path.insert(0,sys.argv[2])
from benchmark_native_stdlib import file_identity
root=pathlib.Path(sys.argv[1])/"chunk-boundaries"
root.mkdir()
chunk=256*1024
for size in (0,1,chunk-1,chunk,chunk+1,2*chunk+17,1024*1024+3):
    path=root/"data"
    data=(bytes(range(256))*((size+255)//256))[:size]
    path.write_bytes(data)
    sha256=hashlib.sha256(data).hexdigest()
    assert file_identity(path)=={"path":str(path),"sha256":sha256}
# A sparse file exercises several old and new chunk boundaries without a
# large disk allocation. Check every byte via the independent zero digest.
path=root/"data"
size=8*1024*1024+7
with path.open("wb") as stream:stream.truncate(size)
zero=hashlib.sha256()
for _ in range(size//chunk):zero.update(b"\0"*chunk)
zero.update(b"\0"*(size%chunk))
digest=zero.hexdigest()
tracemalloc.start()
assert file_identity(path)["sha256"]==digest
_,peak=tracemalloc.get_traced_memory()
tracemalloc.stop()
assert peak<1024*1024,peak
print("PASS complete file identity hashes at chunk boundaries with bounded read allocations")
PYCHUNK
