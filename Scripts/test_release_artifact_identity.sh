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
    printf '{"target":{"triple":"x86_64-test-linux"},"paths":{"runtimeLibraryPaths":["%s"]}}\n' "$FAKE_RUNTIME"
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
# Receipt/archives work at a new location after a VM reset.
cp -R "$tmp/download" "$tmp/recovered"
mkdir "$tmp/extracted"
tar -I zstd -xf "$tmp/recovered/kswiftc-release.tar.zst" -C "$tmp/extracted"
"${cli[@]}" verify --directory "$tmp/recovered" --revision "$rev" --run-id 123 --run-attempt 2 \
    --payload "$tmp/extracted"
reject "${verify[@]}" --revision 1123456789abcdef0123456789abcdef01234567
reject "${verify[@]}" --run-id 124
reject "${verify[@]}" --run-attempt 3
receipt="$tmp/download/kswiftc-release.tar.zst.identity.json"
cp "$receipt" "$tmp/receipt"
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
