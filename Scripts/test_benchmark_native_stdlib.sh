#!/usr/bin/env bash
set -euo pipefail

unset KSWIFTK_LLVM_DYLIB
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/resources" "$scratch/warm"
printf 'fun x() = 1\n' > "$scratch/resources/stdlib.kt"
printf 'lean\n' > "$scratch/lean.dylib"
printf 'fun x() = 1\n' > "$scratch/fixture.kt"
cat > "$scratch/compiler with spaces" <<'PY'
#!/usr/bin/env python3
import pathlib
import sys
import os
import time
import json

args = sys.argv[1:]
assert "--no-incremental" in args and "jobs=8" in args
cap = os.environ.get("BENCHMARK_EXPECT_CAP")
assert [arg for arg in args if arg.startswith("codegen-jobs=")] == ([f"codegen-jobs={cap}"] if cap else [])
if cap:
    assert "codegen-parallel" in args
    index = args.index(f"codegen-jobs={cap}")
    assert args[index - 1] == "-Xfrontend"
assert os.path.isdir(os.environ["KSWIFTK_RUNTIME_CACHE_DIR"])
if "--no-stdlib" in args:
    assert os.environ["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] == "1"
output = pathlib.Path(args[args.index("-o") + 1])
if sys.platform == "linux":
    (output.parent / "compiler-affinity.json").write_text(json.dumps(sorted(os.sched_getaffinity(0))))
if os.environ.get("BENCHMARK_FAKE_BLOCK") == "1":
    (output.parent / "child-started").write_text("ready")
    time.sleep(30)
symlink_target = os.environ.get("BENCHMARK_FAKE_FIXTURE_SYMLINK")
if symlink_target:
    assert "--no-stdlib" in args
    output.symlink_to(symlink_target)
if os.environ.get("BENCHMARK_FAKE_FAIL") == "1":
    print("ordinary compiler failure", file=sys.stderr)
    sys.exit(7)
if "--stdlib-only" in args:
    output.mkdir()
    manifest = {}
    if "codegen-serial-partitions" in args:
        mode = os.environ.get("BENCHMARK_FAKE_PARTITION", "observed")
        manifest["target"] = "arm64-apple-macosx"
        if mode == "manifest-mismatch":
            manifest["target"] = "x86_64-apple-macosx"
        elif mode == "manifest-missing":
            manifest.pop("target")
        # Explicit target controls are literal fixtures, not an alternate parser.
        elif mode == "explicit-linux":
            manifest["target"] = "x86_64-unknown-linux"
    (output / "manifest.json").write_text(json.dumps(manifest))
elif not symlink_target:
    output.write_text("KIR")
if "time-phases" in args and os.environ.get("BENCHMARK_FAKE_OMIT_PHASE") != "1":
    print("===== Phase Timing Summary =====", file=sys.stderr)
    if "--stdlib-only" in args:
        for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Codegen", "Link"]:
            millis = "9" * 310 + ".00" if phase == "Codegen" and os.environ.get("BENCHMARK_FAKE_NONFINITE") == "1" else "100.00"
            print(f"{phase}   {millis}   11.1%", file=sys.stderr)
        total = "9" * 310 + ".00" if os.environ.get("BENCHMARK_FAKE_NONFINITE") == "1" else "900.00"
        print(f"TOTAL   {total}   100.0%", file=sys.stderr)
if "codegen-serial-partitions" in args:
    assert "report-native-partition-plan" in args and "codegen-parallel" not in args
    assert args[args.index("codegen-serial-partitions") - 1] == "-Xfrontend"
    assert args[args.index("report-native-partition-plan") - 1] == "-Xfrontend"
    mode = os.environ.get("BENCHMARK_FAKE_PARTITION", "observed")
    row = ("kswiftk-native-partition-plan\tmode=partitioned\ttarget=arm64-apple-macosx\topt=0"
           "\tschedule=serial\tbodyWorkers=1\tfunctions=3\tprimaryObjects=1"
           "\tbodyPartitions=2\tstartupPartitions=0\toptimizedPartitions=2"
           "\tinstructionBudget=100\ttotalCost=30\tmaxFunctionCost=20"
           "\tminBucketCost=10\tmaxBucketCost=20\toverBudgetBuckets=0")
    if mode == "explicit-version":
        row = row.replace("target=arm64-apple-macosx", "target=arm64-apple-macosx14.0")
    elif mode == "explicit-linux":
        row = row.replace("target=arm64-apple-macosx", "target=x86_64-unknown-linuxgnu")
    elif mode == "wrong-report-target":
        row = row.replace("target=arm64-apple-macosx", "target=x86_64-apple-macosx")
    if mode == "duplicate":
        print(row, file=sys.stderr)
    elif mode == "parallel":
        row = row.replace("schedule=serial", "schedule=parallel")
    elif mode == "fallback":
        row = "kswiftk-native-partition-plan\tmode=unpartitioned\ttarget=arm64-apple-macosx\topt=0\treason=partition-eligibility"
    elif mode == "malformed":
        row += "\tbodyWorkers=1"
    elif mode == "wrong-opt":
        row = row.replace("opt=0", "opt=2")
    elif mode == "bad-count":
        row = row.replace("optimizedPartitions=2", "optimizedPartitions=1")
    if mode != "missing":
        print(row, file=sys.stderr)
print("fixture compiler stdout")
PY
chmod +x "$scratch/compiler with spaces"
common=(--compiler "$scratch/compiler with spaces"
        --compiler-revision 1234567890123456789012345678901234567890 --compiler-build debug
        --stdlib-root "$scratch/resources" --lean-library "$scratch/lean.dylib"
        --package-root "$scratch" --jobs 8)
# Explicit serial partition configuration requires actual selected-plan evidence.
python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/partition-ok" --codegen-serial-partitions
for mode in missing duplicate parallel fallback malformed wrong-opt bad-count manifest-mismatch manifest-missing wrong-report-target; do
    if BENCHMARK_FAKE_PARTITION="$mode" python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" \
            --output-dir "$scratch/partition-$mode" --codegen-serial-partitions; then
        echo "unverified partition mode $mode accepted" >&2
        exit 1
    fi
done
BENCHMARK_FAKE_PARTITION=explicit-version python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" \
    --output-dir "$scratch/partition-explicit-version" --codegen-serial-partitions --target arm64-apple-macosx-14.0
BENCHMARK_FAKE_PARTITION=explicit-linux python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" \
    --output-dir "$scratch/partition-explicit-linux" --codegen-serial-partitions --target x86_64-unknown-linux-gnu
if BENCHMARK_FAKE_PARTITION=explicit-version python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" \
    --output-dir "$scratch/partition-wrong-version" --codegen-serial-partitions --target arm64-apple-macosx-15.0; then exit 1; fi
if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/partition-wrong-request" \
    --codegen-serial-partitions --target x86_64-apple-macosx; then exit 1; fi
if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/partition-ambiguous-target" \
    --codegen-serial-partitions --target arm64-apple-macosx-14.0-ignored; then exit 1; fi
test ! -e "$scratch/partition-ambiguous-target"
for option in --codegen-parallel --codegen-jobs; do
    invalid=("$option")
    if [[ "$option" == --codegen-jobs ]]; then invalid+=(2); fi
    if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/invalid-$option" \
            --codegen-serial-partitions "${invalid[@]}"; then exit 1; fi
    test ! -e "$scratch/invalid-$option"
done
if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/partition-fixture" \
        --codegen-serial-partitions --fixture "$scratch/fixture.kt"; then exit 1; fi
test ! -e "$scratch/partition-fixture"
if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]:0:${#common[@]}-2}" --cli-default \
        --output-dir "$scratch/partition-default" --codegen-serial-partitions; then exit 1; fi
test ! -e "$scratch/partition-default"
status=0
BENCHMARK_FAKE_FAIL=1 python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" \
        --output-dir "$scratch/partition-child-failure" --codegen-serial-partitions || status=$?
test "$status" -eq 7
python3 - "$scratch" <<'PYPARTITION'
import json
import pathlib
import sys
root = pathlib.Path(sys.argv[1])
r = json.loads((root / "partition-ok" / "receipt.json").read_text())
assert r["success"] and r["codegen_serial_partitions"] and not r["codegen_parallel"]
assert r["native_partition_plan"]["schedule"] == "serial"
assert r["native_partition_target_validation"] == {
    "manifest_target": "arm64-apple-macosx", "observed_target": "arm64-apple-macosx",
    "basis": "manifest-and-compiler-report"}
for case, manifest, observed in (
        ("explicit-version", "arm64-apple-macosx", "arm64-apple-macosx14.0"),
        ("explicit-linux", "x86_64-unknown-linux", "x86_64-unknown-linuxgnu")):
    r = json.loads((root / ("partition-" + case) / "receipt.json").read_text())
    assert r["success"] and r["native_partition_target_validation"] == {
        "manifest_target": manifest, "observed_target": observed,
        "basis": "manifest-and-explicit-request"}
for case in ("wrong-version", "wrong-request"):
    r = json.loads((root / ("partition-" + case) / "receipt.json").read_text())
    assert r["exit_code"] == 0 and not r["success"] and "native_partition_plan_error" in r

r = json.loads((root / "partition-child-failure" / "receipt.json").read_text())
assert r["exit_code"] == 7 and not r["success"] and "native_partition_plan" not in r
for mode in "missing duplicate parallel fallback malformed wrong-opt bad-count manifest-mismatch manifest-missing wrong-report-target".split():
    r = json.loads((root / ("partition-" + mode) / "receipt.json").read_text())
    assert r["exit_code"] == 0 and not r["success"]
    assert "native_partition_plan_error" in r and "native_partition_plan" not in r
    assert r["artifact_tree_identity"] and r["timing_valid"]
PYPARTITION

# Fake CLI validates tool mechanics without performing a real stdlib build.
export BENCHMARK_DO_NOT_RECORD_THIS_SECRET="secret-sentinel"
python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/smoke" --fixture "$scratch/fixture.kt" --codegen-parallel
# The fresh fixture output path must be the artifact itself, not an alias
# to preexisting external bytes. Preserve the child failure exit priority.
printf 'external preexisting KIR\n' > "$scratch/external.kir"
for kind in existing dangling failed; do
    target="$scratch/external.kir"
    if [[ "$kind" == dangling ]]; then target="$scratch/missing.kir"; fi
    failure=0
    if [[ "$kind" == failed ]]; then failure=1; fi
    status=0
    BENCHMARK_FAKE_FIXTURE_SYMLINK="$target" BENCHMARK_FAKE_FAIL="$failure" \
      python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/symlink-$kind" \
      --fixture "$scratch/fixture.kt" || status=$?
    if [[ "$kind" == failed ]]; then
        test "$status" -eq 7
    else
        test "$status" -eq 1
    fi
done
python3 - "$scratch" <<'PYSYMLINK'
import json
from pathlib import Path
import sys
root = Path(sys.argv[1])
for kind in ("existing", "dangling", "failed"):
    output = root / ("symlink-" + kind)
    receipt = json.loads((output / "receipt.json").read_text())
    assert (output / "fixture.kir").is_symlink()
    assert receipt["receipt_stage"] == "finalized" and receipt["success"] is False
    assert receipt["artifact_present"] is False and receipt["artifact_nonempty"] is False
    assert "artifact_identity" not in receipt
    if kind == "failed":
        assert receipt["exit_code"] == 7 and "artifact_identity_error" not in receipt
    else:
        assert receipt["exit_code"] == 0 and receipt["artifact_identity_error"] == "fixture output must not be a symlink"
assert (root / "external.kir").read_text() == "external preexisting KIR\n"
assert not (root / "missing.kir").exists()
print("PASS fixture symlink rejects without hashing external payload or masking producer exit")
PYSYMLINK
for cap in 1 2 12; do
    BENCHMARK_EXPECT_CAP="$cap" python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/cap-$cap" --codegen-parallel --codegen-jobs "$cap"
done
reject() {
    local name="$1"
    shift
    if python3 "$script_dir/benchmark_native_stdlib.py" "$@" --output-dir "$scratch/$name"; then
        echo "invalid cap accepted: $name" >&2
        exit 1
    fi
    test ! -e "$scratch/$name"
}
reject without-parallel "${common[@]}" --codegen-jobs 2
reject cli-default "${common[@]:0:${#common[@]}-2}" --cli-default --codegen-jobs 2
reject cli-default-parallel "${common[@]:0:${#common[@]}-2}" --cli-default --codegen-parallel --codegen-jobs 2
reject zero "${common[@]}" --codegen-parallel --codegen-jobs 0
reject negative "${common[@]}" --codegen-parallel --codegen-jobs -1
reject malformed "${common[@]}" --codegen-parallel --codegen-jobs nope
reject overflow "${common[@]}" --codegen-parallel --codegen-jobs 999999999999999999999999
python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/warm-run" --warm-runtime-cache "$scratch/warm" --no-phase-timing
if python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/smoke" --fixture "$scratch/fixture.kt"; then
    echo "reused output unexpectedly accepted" >&2
    exit 1
fi
set +e
BENCHMARK_FAKE_FAIL=1 python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/failure" --fixture "$scratch/fixture.kt"
status=$?
set -e
test "$status" -eq 7
if BENCHMARK_FAKE_OMIT_PHASE=1 python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/no-phase" --fixture "$scratch/fixture.kt"; then
    echo "missing phase summary unexpectedly accepted" >&2
    exit 1
fi
# A successful process emitting non-finite phase timings is not a successful receipt.
if BENCHMARK_FAKE_NONFINITE=1 python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/nonfinite"; then
    echo "non-finite phase summary unexpectedly accepted" >&2
    exit 1
fi
# Model an external resource guard terminating only its benchmark process
# group after the child has started. The initial receipt must survive.
python3 - "$script_dir/benchmark_native_stdlib.py" "$scratch" "${common[@]}" <<'PY'
import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

script, scratch, *common = sys.argv[1:]
output = Path(scratch) / "terminated"
process = subprocess.Popen(
    [sys.executable, script, *common, "--output-dir", str(output)],
    env=dict(os.environ, BENCHMARK_FAKE_BLOCK="1"), start_new_session=True,
)
try:
    deadline = time.monotonic() + 10
    while not (output / "child-started").exists():
        assert process.poll() is None and time.monotonic() < deadline, "fake child did not start"
        time.sleep(0.01)
finally:
    # This is a private, deliberately blocked fake child and its recorder.
    if process.returncode is None:
        os.killpg(process.pid, signal.SIGTERM)
    process.wait(timeout=5)
assert process.returncode == -signal.SIGTERM
receipt = json.loads((output / "receipt.json").read_text())
assert receipt["receipt_stage"] == "started"
assert receipt["success"] is False and receipt["exit_code"] is None
assert receipt["artifact_present"] is False and receipt["phase_summary_present"] is False
assert receipt["provenance"]["compiler"]["sha256"] and receipt["profile"] == "full"
assert receipt["jobs"] == 8 and receipt["runtime_cache"]["mode"] == "fresh"
assert not any(key in receipt for key in ("wall_seconds", "user_cpu_seconds", "system_cpu_seconds", "peak_rss_bytes"))
assert not (output / "receipt.json.tmp").exists()
PY

# Restrict only the test child; the recorder and fake compiler must observe
# the same actual inherited mask even if the host has more logical CPUs.
python3 - "$script_dir/benchmark_native_stdlib.py" "$scratch" "${common[@]}" <<'PY'
import json
import os
from pathlib import Path
import subprocess
import sys

if sys.platform == "linux":
    script, scratch, *common = sys.argv[1:]
    cpu = min(os.sched_getaffinity(0))
    output = Path(scratch) / "restricted-affinity"
    subprocess.run(
        [sys.executable, script, *common, "--output-dir", str(output)],
        preexec_fn=lambda: os.sched_setaffinity(0, {cpu}), check=True,
    )
    receipt = json.loads((output / "receipt.json").read_text())
    compiler_mask = json.loads((output / "compiler-affinity.json").read_text())
    assert receipt["host"]["cpu_affinity"] == compiler_mask == [cpu]
PY

python3 - "$scratch" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1]).resolve()
def receipt(name):
    data = (root / name / "receipt.json").read_text()
    assert "secret-sentinel" not in data
    result = json.loads(data)
    assert result["receipt_stage"] == "finalized"
    assert not (root / name / "receipt.json.tmp").exists()
    return result

smoke = receipt("smoke")
assert smoke["success"] and smoke["exit_code"] == 0
assert smoke["profile"] is None and smoke["mode"] == "fixture-no-stdlib"
assert smoke["codegen_parallel"] and smoke["phase_summary_present"]
assert smoke["runtime_cache"]["mode"] == "fresh"
assert smoke["codegen_jobs_requested"] is None and smoke["codegen_jobs_effective"] == 8
assert smoke["argv"] == [
    str(root / "compiler with spaces"), "--no-incremental", "-O0", "-Xfrontend", "jobs=8",
    "-Xfrontend", "time-phases", "-Xfrontend", "codegen-parallel",
    "--no-stdlib", "--emit", "kir", str(root / "fixture.kt"), "-o", str(root / "smoke/fixture.kir"),
]
for cap in [1, 2, 12]:
    bounded = receipt(f"cap-{cap}")
    assert bounded["success"] and bounded["jobs"] == 8
    assert bounded["codegen_parallel"] and bounded["codegen_jobs_requested"] == cap
    assert bounded["codegen_jobs_effective"] == min(8, cap)
    assert bounded["argv"] == [
        str(root / "compiler with spaces"), "--no-incremental", "-O0", "-Xfrontend", "jobs=8",
        "-Xfrontend", "time-phases", "-Xfrontend", "codegen-parallel",
        "-Xfrontend", f"codegen-jobs={cap}", "--stdlib-only", "--profile", "full",
        "--emit", "library", "-o", str(root / f"cap-{cap}/KSwiftKStdlib.kklib"),
    ]
assert smoke["peak_rss_bytes"] > 0 and smoke["wall_seconds"] > 0
if sys.platform == "linux":
    assert smoke["host"]["cpu_affinity"] == json.loads((root / "smoke/compiler-affinity.json").read_text())
assert smoke["provenance"]["declared_stdlib_resources"]["files"] == 1
assert len(smoke["provenance"]["compiler"]["sha256"]) == 64
assert (root / "smoke/stdout.log").read_text() == "fixture compiler stdout\n"

warm = receipt("warm-run")
assert warm["success"] and warm["profile"] == "full"
assert warm["runtime_cache"]["mode"] == "warm-explicit"
assert not warm["phase_timing"] and not warm["phase_summary_present"]
assert warm["codegen_jobs_requested"] is None and warm["codegen_jobs_effective"] == 1
assert warm["argv"] == [
    str(root / "compiler with spaces"), "--no-incremental", "-O0", "-Xfrontend", "jobs=8",
    "--stdlib-only", "--profile", "full", "--emit", "library", "-o",
    str(root / "warm-run/KSwiftKStdlib.kklib"),
]

failure = receipt("failure")
assert failure["exit_code"] == 7 and not failure["success"]
assert not failure["artifact_present"] and not failure["phase_summary_present"]
assert "ordinary compiler failure" in (root / "failure/stderr.log").read_text()
no_phase = receipt("no-phase")
assert no_phase["exit_code"] == 0 and no_phase["artifact_present"]
assert not no_phase["phase_summary_present"] and not no_phase["success"]
nonfinite = receipt("nonfinite")
assert nonfinite["exit_code"] == 0 and nonfinite["artifact_present"]
assert nonfinite["phase_summary_present"] and nonfinite["timing_valid"] is False
assert not nonfinite["success"] and "non-finite Native phase timing" in nonfinite["timing_validation_error"]
PY
echo "Native stdlib benchmark recorder tests passed"
