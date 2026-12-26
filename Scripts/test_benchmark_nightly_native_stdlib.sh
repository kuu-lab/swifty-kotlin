#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
# Use a tiny private package checkout for revision/clean-tree provenance.
# The test must also work when the developer's real checkout is dirty.
fixture_package="$scratch/package"
mkdir -p "$fixture_package/Scripts"
cp "$script_dir/benchmark_nightly_native_stdlib.sh" "$script_dir/benchmark_native_stdlib.py"     "$script_dir/compare_native_codegen_benchmarks.py" "$fixture_package/Scripts/"
# The resource sampler module is present only in recorder variants that use it.
# Missing required imports still fail when the actual recorder is run.
if [[ -f "$script_dir/native_benchmark_resources.py" ]]; then
    cp "$script_dir/native_benchmark_resources.py" "$fixture_package/Scripts/"
fi
git -C "$fixture_package" init -q
git -C "$fixture_package" add Scripts
git -C "$fixture_package" -c user.name=Fixture -c user.email=fixture@example.invalid     -c commit.gpgsign=false commit -qm fixture
script_dir="$fixture_package/Scripts"
release="$scratch/release with spaces"
resources="$release/KSwiftK_CompilerCore.resources"
mkdir -p "$resources/Stdlib" "$resources/LeanParserResources"
printf 'fun x() = 1\n' > "$resources/Stdlib/a.kt"
printf 'lean\n' > "$resources/LeanParserResources/liblean_parser.so"
printf 'llvm\n' > "$scratch/LLVM.so"
export KSWIFTK_LLVM_DYLIB="$scratch/LLVM.so"
cat > "$release/kswiftc" <<'PY'
#!/usr/bin/env python3
import os
from pathlib import Path
import sys

args = sys.argv[1:]
mode = os.environ["FAKE_BENCHMARK_MODE"]
assert "--stdlib-only" in args and "--emit" in args and "library" in args
assert "--target" not in args and "--fixture" not in args
assert os.path.isfile(os.environ["KSWIFTK_LLVM_DYLIB"])
if mode.startswith("cli-default"):
    assert not any(flag.startswith("jobs=") for flag in args)
    assert "--no-incremental" not in args and "-O0" not in args and "--profile" not in args
    assert "codegen-parallel" not in args
else:
    assert "jobs=8" in args and "--no-incremental" in args and "-O0" in args
    assert ("codegen-parallel" in args) == ("codegen-parallel" in mode or mode == "jobs8-codegen2-timed")
    caps = [flag for flag in args if flag.startswith("codegen-jobs=")]
    assert caps == (["codegen-jobs=2"] if mode == "jobs8-codegen2-timed" else [])
assert ("time-phases" in args) == (mode != "cli-default-untimed")
if os.environ.get("FAKE_BENCHMARK_FAIL") == "1":
    print("mock producer error", file=sys.stderr)
    sys.exit(9)
output = Path(args[args.index("-o") + 1])
output.mkdir()
(output / "manifest.json").write_text("{}")
if "time-phases" in args:
    print("===== Phase Timing Summary =====", file=sys.stderr)
    for phase in ["LoadSources", "Lex", "Parse", "BuildAST", "Sema", "BuildKIR", "Lowerings", "Codegen", "Link"]:
        print(f"{phase}   100.00   11.1%", file=sys.stderr)
    print("TOTAL   900.00   100.0%", file=sys.stderr)
print("mock release compiler output")
PY
chmod +x "$release/kswiftc"

for mode in cli-default-timed cli-default-untimed jobs8-timed jobs8-codegen-parallel-timed jobs8-codegen2-timed; do
    FAKE_BENCHMARK_MODE="$mode" bash "$script_dir/benchmark_nightly_native_stdlib.sh" "$mode" "$release" "$scratch/$mode"
done
set +e
FAKE_BENCHMARK_MODE=jobs8-timed FAKE_BENCHMARK_FAIL=1 bash "$script_dir/benchmark_nightly_native_stdlib.sh" jobs8-timed "$release" "$scratch/failed"
rc=$?
set -e
test "$rc" -eq 9
if bash "$script_dir/benchmark_nightly_native_stdlib.sh" off "$release" "$scratch/off"; then
    echo "disabled mode incorrectly invoked a benchmark" >&2
    exit 1
fi
cp -R "$resources" "$release/CompilerCore_CompilerCore.resources"
if bash "$script_dir/benchmark_nightly_native_stdlib.sh" jobs8-timed "$release" "$scratch/ambiguous"; then
    echo "ambiguous resource bundle incorrectly accepted" >&2
    exit 1
fi
python3 - "$scratch" <<'PY'
import json
from pathlib import Path
import sys
root = Path(sys.argv[1])
for mode in ["cli-default-timed", "cli-default-untimed", "jobs8-timed", "jobs8-codegen-parallel-timed", "jobs8-codegen2-timed"]:
    r = json.loads((root / mode / "receipt.json").read_text())
    assert r["success"] and r["exit_code"] == 0
    assert r["profile"] == "full" and r["target"] == "compiler-host-default"
    assert r["provenance"]["compiler_build"] == "release"
    assert "llvm_library_override" in r["provenance"]
    assert r["phase_summary_present"] == (mode != "cli-default-untimed")
    assert r["frontend_jobs_mode"] == ("compiler-default" if mode.startswith("cli-default") else "explicit")
    assert r["jobs"] == (None if mode.startswith("cli-default") else 8)
    assert r["codegen_parallel"] == ("codegen-parallel" in mode or mode == "jobs8-codegen2-timed")
    capped = mode == "jobs8-codegen2-timed"
    assert r["codegen_jobs_requested"] == (2 if capped else None)
    assert r["codegen_jobs_effective"] == (2 if capped else 8 if r["codegen_parallel"] else 1)
    assert [flag for flag in r["argv"] if flag.startswith("codegen-jobs=")] == (["codegen-jobs=2"] if capped else [])
    assert r["runtime_cache"]["mode"] == "fresh"
failure = json.loads((root / "failed/receipt.json").read_text())
assert failure["exit_code"] == 9 and not failure["success"]
assert not (root / "off").exists() and not (root / "ambiguous").exists()
PY
# The recorder and comparator require the package tree to be clean. The
# private fixture checkout is clean; the new mode must provide a cap
# without any change to the serial experiment or its fresh-cache identity.
python3 "$script_dir/compare_native_codegen_benchmarks.py" \
    "$scratch/jobs8-timed/receipt.json" "$scratch/jobs8-codegen2-timed/receipt.json" > "$scratch/compare.json"
python3 - "$scratch/compare.json" <<'PY'
import json
from pathlib import Path
import sys
report = json.loads(Path(sys.argv[1]).read_text())
assert report["frontend_jobs"] == 8 and report["codegen_jobs_requested"] == 2 and report["codegen_jobs_effective"] == 2
assert report["product_equivalence_verified"] is False
PY
echo "Nightly Native stdlib benchmark adapter tests passed"
