#!/usr/bin/env bash
# Fake producer proves cache snapshots, not actual warmed Runtime object use.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/repo" "$tmp/resources" "$tmp/warm" "$tmp/empty"
git -C "$tmp/repo" init -q
git -C "$tmp/repo" -c user.name=CI -c user.email=ci@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m fixture
head="$(git -C "$tmp/repo" rev-parse HEAD)"
printf source > "$tmp/resources/source.kt"
printf lean > "$tmp/lean"
printf llvm > "$tmp/llvm"
mkdir "$tmp/warm/platform"
printf old > "$tmp/warm/platform/object.o"
ln -s platform "$tmp/warm/debug"
ln -s platform/object.o "$tmp/warm/object-link"
cat > "$tmp/compiler" <<'PY'
#!/usr/bin/env python3
import os,pathlib,sys
args=sys.argv[1:]
cache=pathlib.Path(os.environ["KSWIFTK_RUNTIME_CACHE_DIR"])
trace=pathlib.Path(os.environ["TRACE"])
trace.write_text("started")
out=pathlib.Path(args[args.index("-o")+1]);out.mkdir()
(out/"manifest.json").write_text("{}")
mode=os.environ.get("FAKE_CACHE","unchanged")
if mode=="mutate":
    (cache/"platform/object.o").write_bytes(b"new")
elif mode=="escape":
    (cache/"escape").symlink_to("../outside")
    (cache.parent/"outside").write_bytes(b"outside")
elif mode=="fail":
    (cache/"platform/object.o").write_bytes(b"bad")
    sys.exit(7)
print("===== Phase Timing Summary =====",file=sys.stderr)
for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Codegen", "Link"]:
    print(f"{phase}   100.00   11.1%", file=sys.stderr)
print("TOTAL   900.00   100.0%", file=sys.stderr)
PY
chmod +x "$tmp/compiler"
export TRACE="$tmp/trace"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8)
benchmark() { python3 "$scripts/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$tmp/$1" "${@:2}"; }

benchmark first --warm-runtime-cache "$tmp/warm"
FAKE_CACHE=mutate benchmark changed --warm-runtime-cache "$tmp/warm"
benchmark samepath --warm-runtime-cache "$tmp/warm"
benchmark empty-result --warm-runtime-cache "$tmp/empty"
benchmark fresh
python3 - "$tmp" <<'PY'
from pathlib import Path
import json,sys
d=Path(sys.argv[1])
def get(name):
    r=json.loads((d/name/"receipt.json").read_text()); assert r["success"]
    return r["runtime_cache"]
first,changed,samepath,empty,fresh=map(get,["first","changed","samepath","empty-result","fresh"])
assert first["mode"]=="warm-explicit" and first["path"]==str(d/"warm")
initial=first["initial_identity"]
assert initial["state"]=="populated" and initial["files"]==1 and initial["directories"]==1 and initial["symlinks"]==2
assert initial["algorithm"]=="sha256-framed-type-path-content-link-v1"
assert first["final_identity"]==initial and not first["contents_changed"]
assert changed["initial_identity"]==initial and changed["contents_changed"]
assert changed["final_identity"]["sha256"]!=initial["sha256"]
assert samepath["initial_identity"]==changed["final_identity"]
assert samepath["initial_identity"]==samepath["final_identity"] and not samepath["contents_changed"]
assert samepath["path"]==first["path"] and samepath["initial_identity"]!=first["initial_identity"]
assert empty["initial_identity"]["state"]=="empty" and empty["initial_identity"]["files"]==0
assert empty["initial_identity"]==empty["final_identity"] and not empty["contents_changed"]
assert fresh=={"path":str(d/"fresh/runtime-cache"),"mode":"fresh"}
assert (d/"warm/platform/object.o").read_bytes()==b"new"
print("PASS contained symlink tree, same-size mutation, same-path distinct initial state, empty warm and unchanged fresh receipt")
PY

reject_initial() {
    local title="$1" path="$2" rc=0
    rm -f "$TRACE"
    benchmark "reject-$title" --warm-runtime-cache "$path" > "$tmp/err" 2>&1 || rc=$?
    [[ "$rc" != 0 && ! -e "$TRACE" && ! -e "$tmp/reject-$title" ]] || { cat "$tmp/err" >&2; exit 1; }
    echo "PASS rejected invalid initial cache $title before producer/output"
}
reject_initial missing "$tmp/missing"
ln -s warm "$tmp/root-link"
reject_initial root-link "$tmp/root-link"
mkdir "$tmp/bad-cache"
printf outside > "$tmp/outside"
ln -s ../outside "$tmp/bad-cache/link"
reject_initial escaping-link "$tmp/bad-cache"
rm "$tmp/bad-cache/link"; ln -s missing "$tmp/bad-cache/link"
reject_initial dangling-link "$tmp/bad-cache"
rm "$tmp/bad-cache/link"; ln -s link "$tmp/bad-cache/link"
reject_initial cyclic-link "$tmp/bad-cache"
rm "$tmp/bad-cache/link"; mkfifo "$tmp/bad-cache/pipe"
reject_initial special-file "$tmp/bad-cache"

mkdir "$tmp/finalbad"
rc=0
FAKE_CACHE=escape benchmark bad-final --warm-runtime-cache "$tmp/finalbad" || rc=$?
[[ "$rc" == 1 ]]
rc=0
FAKE_CACHE=fail benchmark failed-child --warm-runtime-cache "$tmp/warm" || rc=$?
[[ "$rc" == 7 ]]
python3 - "$tmp" <<'PY'
from pathlib import Path
import json,sys
d=Path(sys.argv[1])
bad=json.loads((d/"bad-final/receipt.json").read_text())
assert bad["exit_code"]==0 and bad["success"] is False and bad["artifact_present"]
cache=bad["runtime_cache"]
assert cache["final_identity"] is None and cache["contents_changed"] is None and "escapes" in cache["final_identity_error"]
failed=json.loads((d/"failed-child/receipt.json").read_text())
assert failed["exit_code"]==7 and failed["success"] is False
assert failed["runtime_cache"]["contents_changed"] and failed["runtime_cache"]["final_identity"] is not None
print("PASS invalid final snapshot retains timing/exit receipt; failed child exit preserved")
PY

# Directly exercise the shared routine: identical copied relative-link trees
# hash identically, and observed mutation during capture is rejected.
python3 - "$scripts" "$tmp" "${common[@]}" <<'PY'
import json,os,shutil,sys,time
from pathlib import Path
from unittest.mock import patch
sys.dont_write_bytecode=True
scripts,d,*common=sys.argv[1:];sys.path.insert(0,scripts)
import benchmark_native_stdlib as m
d=Path(d);old=d/"warm";clone=d/"clone"
shutil.copytree(old,clone,symlinks=True)
assert m.runtime_cache_identity(old)==m.runtime_cache_identity(clone)
real_fdopen=os.fdopen
class MutatingStream:
    def __init__(self,*args,**kwargs):self.stream=real_fdopen(*args,**kwargs)
    def __enter__(self):return self
    def __exit__(self,*exc):self.stream.close()
    def fileno(self):return self.stream.fileno()
    def read(self,n):
        result=self.stream.read(n)
        if result:(clone/"platform/object.o").write_bytes(b"xyz")
        return result
with patch.object(m.os,"fdopen",MutatingStream):
    try:m.runtime_cache_identity(clone)
    except ValueError as error:assert "changed while hashing" in str(error)
    else:raise AssertionError("cache mutation during capture accepted")
print("PASS copied relative-link tree identity and mutation during snapshot rejection")
real=m.runtime_cache_identity
calls=[]
def slow_snapshot(path):
    calls.append(time.monotonic());time.sleep(0.2);return real(path)
with patch.object(m,"runtime_cache_identity",slow_snapshot):
    sys.argv=["benchmark",*common,"--output-dir",str(d/"timing"),"--warm-runtime-cache",str(old)]
    start=time.monotonic();assert m.run(m.parse_args())==0;elapsed=time.monotonic()-start
r=json.loads((d/"timing/receipt.json").read_text())
assert len(calls)==2 and elapsed-r["wall_seconds"]>=0.35
print("PASS initial/final snapshot work outside measured child wall interval")
PY
