#!/usr/bin/env bash
# Test actual producer receipt completeness with a fake compiler.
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
printf fixture > "$tmp/fixture.kt"
cat > "$tmp/compiler" <<'PY'
#!/usr/bin/env python3
import os,pathlib,sys
args=sys.argv[1:]
out=pathlib.Path(args[args.index("-o")+1])
if "--stdlib-only" in args:
    out.mkdir()
    out=out/"manifest.json"
out.write_text("{}")
mode=os.environ.get("FAKE_PHASE","valid")
def emit(line):print(line,file=sys.stderr)
emit("unrelated warning")
if mode!="missing":
    emit("===== Phase Timing Summary =====")
    if mode!="header":
        emit("Phase                    Time (ms)  %")
        emit("------------------------------------------------")
        phases=["LoadSources","Lex","Parse","BuildAST","Sema","BuildKIR","Lowerings","Codegen","Link"]
        if mode=="truncated":phases=phases[:-1]
        if mode=="duplicate":phases.insert(1,"LoadSources")
        for phase in phases:
            emit(f"{phase}                    100.00   11.1%")
            if phase=="Sema":emit("  nested accumulated      999.00  111.0%")
        emit("------------------------------------------------")
        if mode!="no-total":
            emit(f"TOTAL                     {1 if mode=='wrong-total' else 100*len(phases):.2f}  100.0%")
        if mode=="duplicate-header":emit("===== Phase Timing Summary =====")
        emit("Other diagnostics after summary")
if mode=="failed":sys.exit(7)
PY
chmod +x "$tmp/compiler"
common=(--compiler "$tmp/compiler" --compiler-revision "$head" --compiler-build release
        --stdlib-root "$tmp/resources" --lean-library "$tmp/lean" --llvm-library "$tmp/llvm"
        --package-root "$tmp/repo" --jobs 8)
benchmark() { python3 "$scripts/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$tmp/$1" "${@:2}"; }
for mode in header truncated wrong-total duplicate duplicate-header no-total missing; do
    rc=0
    FAKE_PHASE="$mode" benchmark "$mode" || rc=$?
    if [[ "$rc" != 1 ]]; then echo "FAIL accepted invalid timed producer $mode (exit $rc)" >&2; exit 1; fi
    echo "PASS rejected incomplete/invalid timed producer $mode"
done
FAKE_PHASE=valid benchmark valid
FAKE_PHASE=missing benchmark untimed --no-phase-timing
FAKE_PHASE=header benchmark untimed-header --no-phase-timing
FAKE_PHASE=header benchmark fixture-header --fixture "$tmp/fixture.kt"
rc=0
FAKE_PHASE=missing benchmark fixture-missing --fixture "$tmp/fixture.kt" || rc=$?
[[ "$rc" == 1 ]]
rc=0
FAKE_PHASE=failed benchmark failed || rc=$?
[[ "$rc" == 7 ]]
python3 - "$tmp" <<'PY'
from pathlib import Path
import json,sys
d=Path(sys.argv[1])
def receipt(name):return json.loads((d/name/"receipt.json").read_text())
for mode in ("header","truncated","wrong-total","duplicate","duplicate-header","no-total","missing"):
    r=receipt(mode)
    assert r["exit_code"]==0 and r["success"] is False and r["artifact_present"] and r["artifact_nonempty"]
    assert r["phase_timing"] and r["timing_valid"] is False and r["timing_validation_error"]
    assert r["phase_summary_present"]==(mode!="missing")
    assert r["wall_seconds"]>=0 and r["peak_rss_bytes"]>0
    assert (d/mode/"stderr.log").is_file()
valid=receipt("valid")
assert valid["success"] and valid["timing_valid"] is True and valid["phase_summary_present"]
assert "timing_validation_error" not in valid
assert receipt("untimed")["success"] and receipt("untimed")["timing_valid"] is None
assert not receipt("untimed")["phase_summary_present"]
assert receipt("untimed-header")["success"] and receipt("untimed-header")["timing_valid"] is None
assert receipt("untimed-header")["phase_summary_present"]
assert receipt("fixture-header")["success"] and receipt("fixture-header")["timing_valid"] is None
assert not receipt("fixture-missing")["success"] and receipt("fixture-missing")["timing_valid"] is None
failed=receipt("failed")
assert failed["exit_code"]==7 and failed["success"] is False and failed["timing_valid"] is True
print("PASS full valid summary, untimed and KIR smoke behavior, child exit/receipt preserved")
PY
