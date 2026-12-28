#!/usr/bin/env bash
# Test private subprocess observations and static limit discovery, not a full producer.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
tmp="$(cd "$tmp" && pwd -P)"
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
import os,pathlib,sys,time
args=sys.argv[1:]
out=pathlib.Path(args[args.index("-o")+1]);out.mkdir()
(out/"manifest.json").write_text("{}")
time.sleep(0.2)
print("mock stdout")
print("===== Phase Timing Summary =====",file=sys.stderr)
for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Codegen", "Link"]:
    print(f"{phase}   100.00   11.1%",file=sys.stderr)
print("TOTAL   900.00   100.0%",file=sys.stderr)
sys.exit(int(os.environ.get("FAKE_EXIT","0")))
PY
chmod +x "$tmp/compiler"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8)
benchmark() { python3 "$scripts/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$tmp/$1" "${@:2}"; }
benchmark plain
benchmark sampled --sample-child-rss
rc=0
FAKE_EXIT=137 benchmark resource-hold --sample-child-rss || rc=$?
[[ "$rc" == 137 ]]
python3 - "$tmp" <<'PY'
import json, pathlib, sys
d=pathlib.Path(sys.argv[1])
def receipt(name):return json.loads((d/name/"receipt.json").read_text())
plain,sampled,held=map(receipt,["plain","sampled","resource-hold"])
assert plain["success"] and sampled["success"] and plain["exit_code"]==sampled["exit_code"]==0
assert plain["aggregate_child_rss"]=={"status":"not-requested"}
assert "aggregate_rss_sampling" not in plain["host"] and "aggregate_rss_sampling" in sampled["host"]
for r in (plain,sampled,held):
    assert r["runner_limits"]["known_cpu_ceiling_cores"]>0
    assert r["runner_limits"]["output_filesystem"]["available_bytes"]>0
    assert r["runner_limits"]["cgroup_v2"]["status"] in ("available","unavailable")
    assert r["wall_seconds"]>0 and r["peak_rss_bytes"]>=0
assert held["exit_code"]==137 and held["success"] is False
sample=sampled["aggregate_child_rss"]
assert sample["status"] in ("sampled","partial","unavailable")
if sample["status"]=="unavailable":
    assert sample.get("peak_sum_rss_bytes") is None and sample.get("reason")
else:
    assert sample["samples"]>0 and sample["peak_sum_rss_bytes"]>0
assert (d/"sampled/stdout.log").read_text()=="mock stdout\n"
assert "TOTAL" in (d/"sampled/stderr.log").read_text()
print("PASS actual recorder default/opt-in, static limits, stdout/stderr, resource-hold exit; sampler",sample["status"],sample.get("reason"))
PY

python3 - "$scripts" "$tmp" <<'PY'
import json, os, pathlib, resource, select, subprocess, sys, time
sys.dont_write_bytecode=True
scripts,d=sys.argv[1:]
sys.path.insert(0,scripts)
import native_benchmark_resources as m
d=pathlib.Path(d)
if sys.platform!="linux":
    assert m.cgroup_v2_limits()["status"]=="unavailable"
    print("PASS unsupported platform reports unavailable")
    raise SystemExit(0)
# Synthetic cgroup-v2 hierarchy to check ancestor ceilings without mutating
# or inferring the actual system hierarchy.
root=d/"cgroup"; leaf=root/"outer/inner"; leaf.mkdir(parents=True)
(root/"cgroup.controllers").write_text("cpu memory")
(root/"cpu.max").write_text("max 100000")
(root/"memory.max").write_text("100000000")
(root/"outer/cpu.max").write_text("150000 100000")
(root/"outer/memory.max").write_text("max")
(leaf/"cpu.max").write_text("100000 100000")
(leaf/"memory.max").write_text("60000000")
membership=d/"membership"; membership.write_text("0::/outer/inner\n")
limits=m.cgroup_v2_limits(root,membership)
assert limits["status"]=="available" and limits["cpu_quota_cores"]==1.0 and limits["memory_max_bytes"]==60000000
(leaf/"cpu.max").write_text("malformed")
assert m.cgroup_v2_limits(root,membership)["status"]=="unavailable"
assert m.cgroup_v2_limits(d/"no-cgroup",membership)["status"]=="unavailable"
print("PASS synthetic cgroup ancestor limits and explicit unavailable")
# Synthetic known process task directory exercises child discovery without
# global /proc enumeration, including a thread that reports a duplicate PID.
proc=d/"known-proc"; (proc/"task/11").mkdir(parents=True); (proc/"task/12").mkdir()
(proc/"task/11/children").write_text("21 22")
(proc/"task/12/children").write_text("22 23")
fd=os.open(proc,os.O_DIRECTORY)
try:
    assert m._known_children(fd,11)=={21,22,23}
    (proc/"task/11/children").unlink()
    try:m._known_children(fd,11)
    except m.SamplingUnavailable:pass
    else:raise AssertionError("missing leader child list accepted")
finally:os.close(fd)
print("PASS known-task discovery deduplicates descendants and rejects missing interface")
# Match the previous full-split parser for required fields and failures.
from unittest.mock import patch
import tracemalloc

def reference_stat(raw):
    fields = raw.rpartition(b")")[2].split()
    return int(fields[1]), int(fields[19]), fields[0], max(0, int(fields[21]))

def outcome(fn):
    try:
        return fn()
    except (IndexError, ValueError) as error:
        return type(error), str(error)

fields = [b"S", b"17"] + [b"0"] * 17 + [b"123456", b"4096", b"32"]
for prefix in (b"1 (cmd)", b"1 (command with spaces ) and (", b""):
    for sep in (b" ", b"\t", b"\n", b"\r", b"\v", b"\f"):
        for suffix in ([], [b"unused", b"99"], [b")", b"invalid"]):
            for count in (0, 1, 2, 19, 20, 21, 22):
                raw = prefix + sep + sep.join(fields[:count] + suffix) + sep
                with patch.object(m, "_read_at", return_value=raw):
                    assert outcome(lambda: m._stat_at(None)) == outcome(lambda: reference_stat(raw)), raw
for index, value in ((1, b"broken"), (19, b""), (21, b"-1"), (21, b"broken")):
    copy = fields[:]
    copy[index] = value
    raw = b"1 (cmd) " + b" ".join(copy)
    with patch.object(m, "_read_at", return_value=raw):
        assert outcome(lambda: m._stat_at(None)) == outcome(lambda: reference_stat(raw)), raw
# The required prefix is exact, even if an unusually long unused suffix is
# present. Observe allocation rather than weakening any parser validation.
raw = b"1 (cmd) " + b" ".join(fields) + b" 12345" * 100000
expected = reference_stat(raw)
with patch.object(m, "_read_at", return_value=raw):
    tracemalloc.start()
    assert m._stat_at(None) == expected
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
assert peak < 2 * len(raw) + 65536, peak
print("PASS stat required fields, malformed prefix and bounded suffix allocation")
# Actual controlled workers: their PIDs are explicitly supplied by our own
# fixture (not a production discovery fallback). The sampler still verifies
# actual /proc parent identities and reads only those three known processes.
worker='''import os,sys
b=bytearray(32*1024*1024)
for i in range(0,len(b),4096): b[i]=1
assert os.write(1,b"ready\\n")==6
# Keep the allocation live until the owning parent closes stdin.
sys.stdin.buffer.read()
'''
parent='''import json,os,select,subprocess,sys,time
worker=sys.argv[1]; children=[]
try:
    for _ in range(2):
        children.append(subprocess.Popen([sys.executable,"-c",worker],
                                         stdin=subprocess.PIPE,stdout=subprocess.PIPE))
    deadline=time.monotonic()+10
    for c in children:
        assert select.select([c.stdout],[],[],max(0,deadline-time.monotonic()))[0]
        assert os.read(c.stdout.fileno(),4096)==b"ready\\n"
    # One short atomic pipe write publishes the complete PID list.
    message=(json.dumps([c.pid for c in children])+"\\n").encode()
    assert len(message)<=os.fpathconf(1,"PC_PIPE_BUF")
    assert os.write(1,message)==len(message)
    # Parent releases both workers only after the sampler finishes, or
    # closes the control pipe on failure. Bound abandoned-fixture waits.
    assert select.select([sys.stdin],[],[],30)[0]
    assert os.read(0,4096)==b"release\\n"
finally:
    for c in children:
        c.stdin.close()
    for c in children:
        try:
            c.wait(timeout=10)
        except subprocess.TimeoutExpired:
            c.kill()
            c.wait()
        finally:
            c.stdout.close()
assert all(c.returncode==0 for c in children)
'''
with subprocess.Popen([sys.executable,"-c",parent,worker],
                      stdin=subprocess.PIPE,stdout=subprocess.PIPE) as child:
    assert select.select([child.stdout],[],[],10)[0]
    message=os.read(child.stdout.fileno(),4096)
    assert message.endswith(b"\n"),message
    pids=json.loads(message)
    assert len(pids)==2 and len(set(pids))==2
    def declared_children(fd,pid):
        assert pid in (child.pid,*pids)
        return set(pids) if pid==child.pid else set()
    rss,count=m.sample_owned_tree(child.pid,os.getpid(),children_reader=declared_children)
    assert count==3 and rss>=64*1024*1024,(rss,count)
    child.stdin.write(b"release\n")
    child.stdin.flush()
    child.stdin.close()
    _,status,usage=os.wait4(child.pid,0)
    child.returncode=os.waitstatus_to_exitcode(status)
    assert child.returncode==0
    max_rss=usage.ru_maxrss*1024
    assert rss>max_rss,(rss,max_rss)
    print("PASS actual two concurrent explicitly known workers: summed RSS",rss,"bytes vs wait4 max",max_rss,"bytes")
PY
