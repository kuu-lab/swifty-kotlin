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
reject_verify() {
    local name="$1" rc=0
    verify "$name" > "$tmp/verify.out" 2>&1 || rc=$?
    [[ "$rc" == 1 ]] || { echo "FAIL verifier accepted $name" >&2; cat "$tmp/verify.out" >&2; exit 1; }
    echo "PASS rejected $name"
}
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
