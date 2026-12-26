#!/usr/bin/env bash
# A zero-byte stdlib manifest or KIR output never establishes a successful receipt.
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
if "--stdlib-only" in args:
    out.mkdir()
    out=out/"manifest.json"
out.write_text("" if os.environ.get("EMPTY_OUTPUT") == "1" else "{}")
print("===== Phase Timing Summary =====",file=sys.stderr)
for phase in ["LoadSources","Lex","Parse","BuildAST","Sema","BuildKIR","Lowerings","Codegen","Link"]:
    print(phase+"   100.00   11.1%",file=sys.stderr)
print("TOTAL   900.00   100.0%",file=sys.stderr)
PY
chmod +x "$tmp/compiler"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8)
benchmark() { python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" "$@"; }
compare() { python3 "$script_dir/compare_native_codegen_benchmarks.py" "$tmp/before/receipt.json" "$1"; }
benchmark --output-dir "$tmp/before"
benchmark --output-dir "$tmp/good" --codegen-parallel --codegen-jobs 2
compare "$tmp/good/receipt.json" > "$tmp/report"
if [[ ${1:-} == old-witness ]]; then
    EMPTY_OUTPUT=1 benchmark --output-dir "$tmp/empty" --codegen-parallel --codegen-jobs 2
    EMPTY_OUTPUT=1 benchmark --output-dir "$tmp/empty-kir" --fixture "$tmp/fixture.kt"
    compare "$tmp/empty/receipt.json" > "$tmp/report"
    echo 'Old benchmark accepted empty artifacts and compared an empty manifest'
    exit
fi
for mode in empty empty-kir; do
    args=(--codegen-parallel --codegen-jobs 2)
    if [[ "$mode" == empty-kir ]]; then args=(--fixture "$tmp/fixture.kt"); fi
    rc=0
    EMPTY_OUTPUT=1 benchmark --output-dir "$tmp/$mode" "${args[@]}" || rc=$?
    [[ "$rc" == 1 ]]
done
python3 - "$tmp" <<'PY'
import hashlib,json,pathlib,sys
root=pathlib.Path(sys.argv[1])
for name in ["empty","empty-kir"]:
    path=root/name/"receipt.json"
    r=json.loads(path.read_text())
    assert r["exit_code"]==0 and r["artifact_present"] and not r["artifact_nonempty"]
    assert not r["success"] and "artifact_identity" not in r
# A legacy false-green receipt recorded precisely the zero-byte digest.
path=root/"empty"/"receipt.json"
r=json.loads(path.read_text())
r.pop("artifact_nonempty")
r["success"]=True
r["artifact_identity"]={"path":str(root/"empty/KSwiftKStdlib.kklib/manifest.json"),"sha256":hashlib.sha256(b"").hexdigest()}
path.write_text(json.dumps(r))
PY
rc=0
compare "$tmp/empty/receipt.json" > "$tmp/report" 2> "$tmp/err" || rc=$?
[[ "$rc" == 1 && ! -s "$tmp/report" ]]
grep -F 'empty benchmark artifact' "$tmp/err"
echo 'Native benchmark empty artifact rejection verified'
