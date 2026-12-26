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
