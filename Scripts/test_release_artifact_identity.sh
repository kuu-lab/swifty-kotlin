#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/download" "$tmp/bin" "$tmp/runtime" \
    "$tmp/payload/KSwiftK_CompilerCore.resources/Stdlib" \
    "$tmp/payload/KSwiftK_CompilerCore.resources/LeanParserResources" \
    "$tmp/payload/KSwiftKStdlib.kklib" "$tmp/payload/wasm-stdlib/KSwiftKStdlib.kklib"
printf compiler > "$tmp/payload/kswiftc"
chmod +x "$tmp/payload/kswiftc"
printf source > "$tmp/payload/KSwiftK_CompilerCore.resources/Stdlib/source.kt"
printf lean > "$tmp/payload/KSwiftK_CompilerCore.resources/LeanParserResources/liblean_parser.so"
printf native > "$tmp/payload/KSwiftKStdlib.kklib/manifest.json"
printf native-payload > "$tmp/payload/KSwiftKStdlib.kklib/object.o"
printf wasm > "$tmp/payload/wasm-stdlib/KSwiftKStdlib.kklib/manifest.json"
printf wasm-payload > "$tmp/payload/wasm-stdlib/KSwiftKStdlib.kklib/object.o"
printf swift-runtime > "$tmp/runtime/libswiftCore.so"
printf llvm > "$tmp/llvm.so"
export FAKE_RUNTIME="$tmp/runtime"
cat > "$tmp/bin/swift" <<'EOF'
#!/usr/bin/env bash
if [[ "$1" == -print-target-info ]]; then
    if [[ -n "${FAKE_RUNTIME_EXTRA:-}" ]]; then
        printf '{"target":{"triple":"x86_64-test-linux"},"paths":{"runtimeLibraryPaths":["%s","%s"]}}\n' "$FAKE_RUNTIME" "$FAKE_RUNTIME_EXTRA"
    else
        printf '{"target":{"triple":"x86_64-test-linux"},"paths":{"runtimeLibraryPaths":["%s"]}}\n' "$FAKE_RUNTIME"
    fi
else
    echo "Swift test version"
fi
EOF
for tool in lean llvm-config swiftc swift-frontend; do
    printf '#!/bin/sh\necho test-version\n' > "$tmp/bin/$tool"
done
chmod +x "$tmp/bin/"*
export PATH="$tmp/bin:$PATH"
archive="$tmp/download/kswiftc-release.tar.zst"
# Exercise the actual Nightly archive format; no extracted binary is ever executed.
tar -I zstd -cf "$archive" -C "$tmp/payload" .
cp "$archive" "$tmp/original.tar.zst"
rev=0123456789abcdef0123456789abcdef01234567
cli=(python3 "$script_dir/release_artifact_identity.py")
common=(--directory "$tmp/download" --revision "$rev" --run-id 123 --run-attempt 2)
verify=("${cli[@]}" verify "${common[@]}")
payload=(--payload "$tmp/payload")
environment=(--llvm-library "$tmp/llvm.so")
reject() {
    if "$@" > "$tmp/out" 2>&1; then
        echo "Unexpected success: $*" >&2
        exit 1
    fi
}
"${cli[@]}" create "${common[@]}" "${payload[@]}" "${environment[@]}"
(cd "$tmp/download" && sha256sum --check kswiftc-release.tar.zst.sha256)
"${verify[@]}"
"${verify[@]}" "${payload[@]}" "${environment[@]}"
# A declared missing runtime directory was ignored; an existing but
# unreadable directory must not silently disappear from the toolchain identity.
FAKE_RUNTIME_EXTRA="$tmp/missing-runtime" "${verify[@]}" "${payload[@]}" "${environment[@]}"
mkdir "$tmp/extra-runtime" "$tmp/extra-download"
printf extra > "$tmp/extra-runtime/libExtra.so.1"
printf hidden > "$tmp/extra-runtime/.hidden.so"
printf ignored > "$tmp/extra-runtime/ignored.txt"
ln -s "$tmp/runtime/libswiftCore.so" "$tmp/extra-runtime/libAlias.so"
ln -s "$tmp/extra-runtime" "$tmp/extra-alias"
cp "$archive" "$tmp/extra-download/kswiftc-release.tar.zst"
FAKE_RUNTIME_EXTRA="$tmp/extra-alias" "${cli[@]}" create "${common[@]}" --directory "$tmp/extra-download" "${payload[@]}" "${environment[@]}"
FAKE_RUNTIME_EXTRA="$tmp/extra-runtime" "${verify[@]}" --directory "$tmp/extra-download" "${payload[@]}" "${environment[@]}"
python3 - "$script_dir" "$tmp" <<'PYRUNTIME'
import errno
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from unittest.mock import patch

scripts, root = map(Path, sys.argv[1:])
sys.path.insert(0, str(scripts))
import release_artifact_identity as verifier

extra = root / "extra-runtime"
archive = root / "download/kswiftc-release.tar.zst"
receipt = archive.with_name(archive.name + ".identity.json")
created = root / "extra-download" / receipt.name
libs = json.loads(created.read_text())["producer_environment"]["swift_runtime_libraries"]
assert sorted(libs) == [".hidden.so", "libAlias.so", "libExtra.so.1", "libswiftCore.so"], libs
assert libs["libAlias.so"] == libs["libswiftCore.so"]
env = dict(os.environ, FAKE_RUNTIME_EXTRA=str(extra))
def command(mode, directory):
    return [sys.executable, str(scripts / "release_artifact_identity.py"), mode,
            "--directory", str(directory), "--revision", "0123456789abcdef0123456789abcdef01234567",
            "--run-id", "123", "--run-attempt", "2", "--payload", str(root / "payload"),
            "--llvm-library", str(root / "llvm.so")]

# Matching directory and broken library links must continue to fail.
for kind in ("directory", "broken"):
    invalid = extra / "libInvalid.so"
    if kind == "directory":
        invalid.mkdir()
    else:
        invalid.symlink_to(extra / "missing")
    try:
        result = subprocess.run(command("verify", created.parent), env=env,
                                capture_output=True, text=True, timeout=10)
        assert result.returncode == 1 and "missing Swift runtime library" in result.stderr, result
    finally:
        if kind == "directory":
            invalid.rmdir()
        else:
            invalid.unlink()

# Deterministic even under elevated filesystem access: cover whichever
# directory iterator Path uses on the current Python version.
real_scandir, real_listdir = os.scandir, os.listdir
def fail_if_extra(real):
    def read(path):
        if Path(path) == extra:
            raise PermissionError(errno.EACCES, "injected Swift runtime discovery failure", str(path))
        return real(path)
    return read
with patch.dict(os.environ, env), patch("os.scandir", side_effect=fail_if_extra(real_scandir)), patch("os.listdir", side_effect=fail_if_extra(real_listdir)):
    try:
        verifier.toolchain_identity(root / "llvm.so")
    except PermissionError as error:
        assert "injected Swift runtime discovery failure" in str(error)
    else:
        raise AssertionError("declared inaccessible Swift runtime directory was silently omitted")

extra.chmod(0)
try:
    if not os.access(extra, os.R_OK | os.X_OK):
        denied = root / "denied-download"
        denied.mkdir()
        shutil.copyfile(archive, denied / archive.name)
        result = subprocess.run(command("create", denied), env=env, capture_output=True, text=True, timeout=10)
        assert result.returncode == 1 and not result.stdout, result
        assert "Permission denied" in result.stderr, result.stderr
        assert not (denied / receipt.name).exists()
        assert not (denied / (archive.name + ".sha256")).exists()
        # The visible-only preexisting receipt must not verify by omitting
        # a newly declared inaccessible runtime path.
        result = subprocess.run(command("verify", archive.parent), env=env, capture_output=True, text=True, timeout=10)
        assert result.returncode == 1 and not result.stdout, result
        assert "Permission denied" in result.stderr, result.stderr
finally:
    extra.chmod(0o700)
print("PASS complete declared Swift runtime directory discovery and absent path/alias controls")
PYRUNTIME
# The checksum sidecar must be a regular file before it is opened. This
# uses the actual archive/receipt produced above; only the sidecar changes.
python3 - "$archive" "${verify[@]}" <<'PY'
import os
from pathlib import Path
import subprocess
import sys

archive = Path(sys.argv[1])
sidecar = Path(str(archive) + ".sha256")
command = sys.argv[2:]
original = sidecar.read_bytes()
saved = sidecar.with_name("saved-checksum")
saved.write_bytes(original)

def reject(expected):
    # No optional environment probing: this verifier invocation is one
    # Python process. run(timeout=...) kills and reaps a blocked old read.
    result = subprocess.run(command, text=True, capture_output=True, timeout=5)
    assert result.returncode == 1 and not result.stdout, result
    assert expected in result.stderr, result.stderr

sidecar.unlink()
os.mkfifo(sidecar)
reject("release archive checksum sidecar differs from receipt")
# Preserve earlier archive validation, even while the bad sidecar exists.
archive_bytes = archive.read_bytes()
archive.write_bytes(archive_bytes + b"changed")
reject("release archive bytes differ from receipt")
archive.write_bytes(archive_bytes)
sidecar.unlink()
sidecar.mkdir()
reject("release archive checksum sidecar differs from receipt")
sidecar.rmdir()
sidecar.symlink_to(saved)
reject("release archive checksum sidecar differs from receipt")
sidecar.unlink()
reject("No such file or directory")
sidecar.write_bytes(b"wrong checksum\n")
reject("release archive checksum sidecar differs from receipt")
sidecar.write_bytes(original)
result = subprocess.run(command, text=True, capture_output=True, timeout=5)
assert result.returncode == 0, result.stderr
print("PASS regular checksum sidecar, bounded FIFO rejection and validation order")
PY
# Receipt/archives work at a new location after a VM reset.
cp -R "$tmp/download" "$tmp/recovered"
mkdir "$tmp/extracted"
tar -I zstd -xf "$tmp/recovered/kswiftc-release.tar.zst" -C "$tmp/extracted"
"${cli[@]}" verify --directory "$tmp/recovered" --revision "$rev" --run-id 123 --run-attempt 2 \
    --payload "$tmp/extracted"
# The packaged Stdlib root must not be an external directory alias even
# when all external bytes match the recorded fixture identity.
stdlib="$tmp/extracted/KSwiftK_CompilerCore.resources/Stdlib"
mv "$stdlib" "$tmp/external-stdlib"
ln -s "$tmp/external-stdlib" "$stdlib"
mkdir "$tmp/symlink-download" "$tmp/symlink-extraction"
symlink_archive="$tmp/symlink-download/kswiftc-release.tar.zst"
tar -I zstd -cf "$symlink_archive" -C "$tmp/extracted" .
tar -I zstd -tf "$symlink_archive" > "$tmp/symlink-entries"
grep -Fx './KSwiftK_CompilerCore.resources/Stdlib' "$tmp/symlink-entries"
if grep -F 'KSwiftK_CompilerCore.resources/Stdlib/source.kt' "$tmp/symlink-entries"; then
    echo "symlink fixture unexpectedly packaged external source bytes" >&2
    exit 1
fi
tar -I zstd -xf "$symlink_archive" -C "$tmp/symlink-extraction"
test -L "$tmp/symlink-extraction/KSwiftK_CompilerCore.resources/Stdlib"
reject "${cli[@]}" create "${common[@]}" --directory "$tmp/symlink-download" \
    --payload "$tmp/symlink-extraction" "${environment[@]}"
grep -F 'packaged Stdlib directory must not be a symlink' "$tmp/out"
test ! -e "$symlink_archive.identity.json" && test ! -e "$symlink_archive.sha256"
# Even an otherwise valid receipt and unchanged archive may not be
# verified through a symlinked extracted Stdlib root.
reject "${verify[@]}" --payload "$tmp/extracted"
grep -F 'packaged Stdlib directory must not be a symlink' "$tmp/out"
rm "$stdlib"
mv "$tmp/external-stdlib" "$stdlib"
"${verify[@]}" --payload "$tmp/extracted"
"${verify[@]}"
echo 'PASS packaged Stdlib root must be a directory, not external alias'
# The selected LeanParserResources parent must also be packaged, not an
# external alias to a matching regular library.
lean_resources="$tmp/extracted/KSwiftK_CompilerCore.resources/LeanParserResources"
mv "$lean_resources" "$tmp/external-lean-resources"
ln -s "$tmp/external-lean-resources" "$lean_resources"
mkdir "$tmp/lean-symlink-download" "$tmp/lean-symlink-extraction"
lean_symlink_archive="$tmp/lean-symlink-download/kswiftc-release.tar.zst"
tar -I zstd -cf "$lean_symlink_archive" -C "$tmp/extracted" .
tar -I zstd -tf "$lean_symlink_archive" > "$tmp/lean-symlink-entries"
grep -Fx './KSwiftK_CompilerCore.resources/LeanParserResources' "$tmp/lean-symlink-entries"
if grep -F 'KSwiftK_CompilerCore.resources/LeanParserResources/liblean_parser.so' "$tmp/lean-symlink-entries"; then
    echo "Lean resource alias fixture unexpectedly packaged external library bytes" >&2
    exit 1
fi
tar -I zstd -xf "$lean_symlink_archive" -C "$tmp/lean-symlink-extraction"
test -L "$tmp/lean-symlink-extraction/KSwiftK_CompilerCore.resources/LeanParserResources"
reject "${cli[@]}" create "${common[@]}" --directory "$tmp/lean-symlink-download" \
    --payload "$tmp/lean-symlink-extraction" "${environment[@]}"
grep -F 'packaged LeanParserResources directory must not be a symlink' "$tmp/out"
test ! -e "$lean_symlink_archive.identity.json" && test ! -e "$lean_symlink_archive.sha256"
reject "${verify[@]}" --payload "$tmp/extracted"
grep -F 'packaged LeanParserResources directory must not be a symlink' "$tmp/out"
test "$(cat "$tmp/external-lean-resources/liblean_parser.so")" = lean
# The same original archive remains valid without extracted-payload verification.
"${verify[@]}"
rm "$lean_resources"
mv "$tmp/external-lean-resources" "$lean_resources"
"${verify[@]}" --payload "$tmp/extracted"
echo 'PASS packaged LeanParserResources parent must be a directory, not external alias'
# The selected Wasm stdlib parent is packaged too; checking only its
# KSwiftKStdlib.kklib leaf would allow an external tree via this parent.
wasm_parent="$tmp/extracted/wasm-stdlib"
mv "$wasm_parent" "$tmp/external-wasm"
ln -s "$tmp/external-wasm" "$wasm_parent"
mkdir "$tmp/wasm-symlink-download" "$tmp/wasm-symlink-extraction"
wasm_symlink_archive="$tmp/wasm-symlink-download/kswiftc-release.tar.zst"
tar -I zstd -cf "$wasm_symlink_archive" -C "$tmp/extracted" .
tar -I zstd -tf "$wasm_symlink_archive" > "$tmp/wasm-symlink-entries"
grep -Fx './wasm-stdlib' "$tmp/wasm-symlink-entries"
if grep -F 'wasm-stdlib/KSwiftKStdlib.kklib/' "$tmp/wasm-symlink-entries"; then
    echo "Wasm stdlib alias fixture unexpectedly packaged external artifact bytes" >&2
    exit 1
fi
tar -I zstd -xf "$wasm_symlink_archive" -C "$tmp/wasm-symlink-extraction"
test -L "$tmp/wasm-symlink-extraction/wasm-stdlib"
reject "${cli[@]}" create "${common[@]}" --directory "$tmp/wasm-symlink-download" \
    --payload "$tmp/wasm-symlink-extraction" "${environment[@]}"
grep -F 'packaged wasm-stdlib directory must not be a symlink' "$tmp/out"
test ! -e "$wasm_symlink_archive.identity.json" && test ! -e "$wasm_symlink_archive.sha256"
reject "${verify[@]}" --payload "$tmp/extracted"
grep -F 'packaged wasm-stdlib directory must not be a symlink' "$tmp/out"
test "$(cat "$tmp/external-wasm/KSwiftKStdlib.kklib/object.o")" = wasm-payload
# Archive-only verification of the unchanged original remains independent.
"${verify[@]}"
rm "$wasm_parent"
mv "$tmp/external-wasm" "$wasm_parent"
"${verify[@]}" --payload "$tmp/extracted"
# Preserve the original leaf-directory and missing-path diagnostics when
# the parent is not a symlink.
wasm_leaf="$wasm_parent/KSwiftKStdlib.kklib"
mv "$wasm_leaf" "$tmp/wasm-leaf"
ln -s "$tmp/wasm-leaf" "$wasm_leaf"
reject "${verify[@]}" --payload "$tmp/extracted"
grep -F "invalid stdlib artifact directory: $wasm_leaf" "$tmp/out"
rm "$wasm_leaf"
reject "${verify[@]}" --payload "$tmp/extracted"
grep -F "invalid stdlib artifact directory: $wasm_leaf" "$tmp/out"
mv "$tmp/wasm-leaf" "$wasm_leaf"
"${verify[@]}" --payload "$tmp/extracted"
echo 'PASS packaged wasm-stdlib parent must be a directory, not external alias'
reject "${verify[@]}" --revision 1123456789abcdef0123456789abcdef01234567
reject "${verify[@]}" --run-id 124
reject "${verify[@]}" --run-attempt 3
receipt="$tmp/download/kswiftc-release.tar.zst.identity.json"
cp "$receipt" "$tmp/receipt"
# The receipt is one JSON identity object, not a last-wins sequence of
# conflicting producer claims. Exercise actual archive-only and extracted
# content/environment verification, including equivalent escaped names.
for field in source_revision schema archive.sha256 payload.compiler.bytes \
    producer_environment.llvm_library.bytes run_id:escaped verification:identical; do
    python3 - "$tmp/receipt" "$receipt" "$field" <<'PYDUP'
import json, sys
from pathlib import Path
source, target = map(Path, sys.argv[1:3])
field, _, kind = sys.argv[3].partition(":")
path = tuple(field.split("."))
def emit(value, prefix=()):
    if isinstance(value, dict):
        members = []
        for key, part in value.items():
            here = (*prefix, key)
            name = json.dumps(key)
            if here == path:
                first_name = '"\\u%04x%s"' % (ord(key[0]), key[1:]) if kind == "escaped" else name
                first_value = part if kind == "identical" else None
                members.append(first_name + ":" + json.dumps(first_value))
            members.append(name + ":" + emit(part, here))
        return "{" + ",".join(members) + "}"
    return json.dumps(value)
target.write_text(emit(json.loads(source.read_text())))
PYDUP
    reject "${verify[@]}"
    grep -F 'duplicate JSON object name in release identity receipt' "$tmp/out"
    reject "${verify[@]}" "${payload[@]}" "${environment[@]}"
    grep -F 'duplicate JSON object name in release identity receipt' "$tmp/out"
done
# A uniquely escaped key still decodes to the same valid identity.
python3 - "$tmp/receipt" "$receipt" <<'PYESC'
import sys
from pathlib import Path
source, target = map(Path, sys.argv[1:])
target.write_text(source.read_text().replace('"source_revision"', '"\\u0073ource_revision"'))
PYESC
"${verify[@]}"
"${verify[@]}" "${payload[@]}" "${environment[@]}"
cp "$tmp/receipt" "$receipt"
# The content identity is typed JSON, not Python's loose numeric equality.
# Preserve archive-only verification's existing optional identity scope.
for field in archive.bytes payload.compiler.bytes payload.native_stdlib.files \
    payload.wasm32_wasi_stdlib.directories producer_environment.llvm_library.bytes \
    payload.stdlib_resources.files:bool payload.native_stdlib.directories:bool; do
    cp "$tmp/receipt" "$receipt"
    python3 - "$receipt" "$field" <<'PY'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
data = json.loads(p.read_text())
path, _, kind = sys.argv[2].partition(":")
obj = data
parts = path.split(".")
for name in parts[:-1]:
    obj = obj[name]
value = obj[parts[-1]]
assert type(value) is int
if kind == "bool":
    assert value in (0, 1)
    obj[parts[-1]] = bool(value)
else:
    obj[parts[-1]] = float(value)
p.write_text(json.dumps(data))
PY
    case "$field" in
        archive.*)
            reject "${verify[@]}"
            grep -F 'release archive bytes differ from receipt' "$tmp/out"
            ;;
        payload.*)
            "${verify[@]}" "${environment[@]}"
            reject "${verify[@]}" "${payload[@]}"
            grep -F 'extracted compiler, resources or stdlib identity differs' "$tmp/out"
            ;;
        producer_environment.*)
            "${verify[@]}" "${payload[@]}"
            reject "${verify[@]}" "${environment[@]}"
            grep -F 'current toolchain/host identity differs from producer' "$tmp/out"
            ;;
    esac
done
cp "$tmp/receipt" "$receipt"
# Dictionary serialization order does not change the identity.
python3 - "$receipt" <<'PY'
import json, sys
from pathlib import Path
def reverse_objects(value):
    if isinstance(value, dict):
        return {key: reverse_objects(part) for key, part in reversed(list(value.items()))}
    if isinstance(value, list):
        return [reverse_objects(part) for part in value]
    return value
p = Path(sys.argv[1])
p.write_text(json.dumps(reverse_objects(json.loads(p.read_text()))))
PY
"${verify[@]}" "${payload[@]}" "${environment[@]}"
cp "$tmp/receipt" "$receipt"
python3 -B - "$script_dir" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from release_artifact_identity import same_identity
actual = {"nested": {"values": [1, "two"]}, "flag": False}
assert same_identity({"flag": False, "nested": {"values": [1, "two"]}}, actual)
assert not same_identity({"flag": False, "nested": {"values": ["two", 1]}}, actual)
assert not same_identity({"flag": False, "nested": {"values": [1, "two", 3]}}, actual)
assert not same_identity({"flag": 0, "nested": {"values": [1, "two"]}}, actual)
assert not same_identity({"flag": False, "nested": {"values": [1.0, "two"]}}, actual)
assert not same_identity({"flag": False, "nested": {"values": [1, "two"], "extra": None}}, actual)
PY
echo "PASS type-exact compared identities with unchanged optional verification scope"

python3 - "$receipt" <<'EOF'
import json, sys
from pathlib import Path
p = Path(sys.argv[1])
data = json.loads(p.read_text())
del data["payload"]
p.write_text(json.dumps(data))
EOF
reject "${verify[@]}"
cp "$tmp/receipt" "$receipt"
printf tamper >> "$archive"
reject "${verify[@]}"
cp "$tmp/original.tar.zst" "$archive"
printf changed >> "$tmp/payload/wasm-stdlib/KSwiftKStdlib.kklib/object.o"
reject "${verify[@]}" "${payload[@]}"
printf wasm-payload > "$tmp/payload/wasm-stdlib/KSwiftKStdlib.kklib/object.o"
printf changed >> "$tmp/runtime/libswiftCore.so"
reject "${verify[@]}" "${environment[@]}"
printf swift-runtime > "$tmp/runtime/libswiftCore.so"
mv "$tmp/payload/KSwiftKStdlib.kklib/manifest.json" "$tmp/manifest"
reject "${verify[@]}" "${payload[@]}"
mv "$tmp/manifest" "$tmp/payload/KSwiftKStdlib.kklib/manifest.json"
ln -s "$tmp/manifest" "$tmp/payload/KSwiftKStdlib.kklib/link"
reject "${verify[@]}" "${payload[@]}"
rm "$tmp/payload/KSwiftKStdlib.kklib/link"
"${verify[@]}" "${payload[@]}" "${environment[@]}"
reject "${cli[@]}" create "${common[@]}" "${payload[@]}" "${environment[@]}"
echo "Release artifact provenance/content and relocation controls passed"
