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

args = sys.argv[1:]
assert "--no-incremental" in args and "jobs=8" in args
assert os.path.isdir(os.environ["KSWIFTK_RUNTIME_CACHE_DIR"])
if "--no-stdlib" in args:
    assert os.environ["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] == "1"
output = pathlib.Path(args[args.index("-o") + 1])
if os.environ.get("BENCHMARK_FAKE_FAIL") == "1":
    print("ordinary compiler failure", file=sys.stderr)
    sys.exit(7)
if "--stdlib-only" in args:
    output.mkdir()
    (output / "manifest.json").write_text("{}")
else:
    output.write_text("KIR")
if "time-phases" in args and os.environ.get("BENCHMARK_FAKE_OMIT_PHASE") != "1":
    print("===== Phase Timing Summary =====", file=sys.stderr)
print("fixture compiler stdout")
PY
chmod +x "$scratch/compiler with spaces"
common=(--compiler "$scratch/compiler with spaces"
        --compiler-revision 1234567890123456789012345678901234567890 --compiler-build debug
        --stdlib-root "$scratch/resources" --lean-library "$scratch/lean.dylib"
        --package-root "$scratch" --jobs 8)
# Fake CLI validates tool mechanics without performing a real stdlib build.
export BENCHMARK_DO_NOT_RECORD_THIS_SECRET="secret-sentinel"
python3 "$script_dir/benchmark_native_stdlib.py" "${common[@]}" --output-dir "$scratch/smoke" --fixture "$scratch/fixture.kt" --codegen-parallel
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
python3 - "$scratch" <<'PY'
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
def receipt(name):
    data = (root / name / "receipt.json").read_text()
    assert "secret-sentinel" not in data
    return json.loads(data)

smoke = receipt("smoke")
assert smoke["success"] and smoke["exit_code"] == 0
assert smoke["profile"] is None and smoke["mode"] == "fixture-no-stdlib"
assert smoke["codegen_parallel"] and smoke["phase_summary_present"]
assert smoke["runtime_cache"]["mode"] == "fresh"
assert smoke["peak_rss_bytes"] > 0 and smoke["wall_seconds"] > 0
assert smoke["provenance"]["declared_stdlib_resources"]["files"] == 1
assert len(smoke["provenance"]["compiler"]["sha256"]) == 64
assert (root / "smoke/stdout.log").read_text() == "fixture compiler stdout\n"

warm = receipt("warm-run")
assert warm["success"] and warm["profile"] == "full"
assert warm["runtime_cache"]["mode"] == "warm-explicit"
assert not warm["phase_timing"] and not warm["phase_summary_present"]

failure = receipt("failure")
assert failure["exit_code"] == 7 and not failure["success"]
assert not failure["artifact_present"] and not failure["phase_summary_present"]
assert "ordinary compiler failure" in (root / "failure/stderr.log").read_text()
no_phase = receipt("no-phase")
assert no_phase["exit_code"] == 0 and no_phase["artifact_present"]
assert not no_phase["phase_summary_present"] and not no_phase["success"]
PY
echo "Native stdlib benchmark recorder tests passed"
