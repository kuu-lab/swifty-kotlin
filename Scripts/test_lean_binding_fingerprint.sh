#!/usr/bin/env bash
# Build a small synthetic resource stamp and exercise actual --verify.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$script_dir")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Only copy the source identity inputs; no runtime libraries/build products.
mkdir -p "$tmp/Scripts" "$tmp/Sources/CompilerCore/LeanParserResources"
cp "$script_dir/build_lean.sh" "$tmp/Scripts/"
cp -R "$script_dir/lean_bindings" "$tmp/Scripts/"
for path in Sema/Models/SemanticsModels.swift AST/ASTModels.swift Sema/TypeSystem/TypeModels.swift Sema/NameMangler.swift Sema/DataFlow/DeclarationPositionValidation.swift Parser/LeanFeatures/LeanFeaturesAnnotations.swift Parser/LeanEnumModels.swift AST/ASTExprModels.swift; do
    mkdir -p "$tmp/Sources/CompilerCore/$(dirname "$path")"
    cp "$repo/Sources/CompilerCore/$path" "$tmp/Sources/CompilerCore/$path"
done
mkdir -p "$tmp/Sources/CompilerSyntaxModel"
cp "$repo/Sources/CompilerSyntaxModel/PrimitiveType.swift" "$tmp/Sources/CompilerSyntaxModel/"
mkdir -p "$tmp/Sources/CompilerJVMABI"
cp "$repo/Sources/CompilerJVMABI/JVMValueType.swift" "$tmp/Sources/CompilerJVMABI/"
mkdir -p "$tmp/Sources/LeanParser/Bridge" "$tmp/Sources/LeanParser/ParserProofs/Runtime"
for name in Bridge.c BridgeSupport.h lake-manifest.json lean-toolchain; do cp "$repo/Sources/LeanParser/$name" "$tmp/Sources/LeanParser/"; done
printf '[[lean_lib]]\nname = "ParserRuntime"\nglobs = ["ParserProofs.Runtime.+"]\n' > "$tmp/Sources/LeanParser/lakefile.toml"
printf 'def fixture : Nat := 1\n' > "$tmp/Sources/LeanParser/ParserProofs/Runtime/Fixture.lean"
cd "$tmp"
if command -v sha256sum >/dev/null; then hash=(sha256sum); else hash=(shasum -a 256); fi
resources=Sources/CompilerCore/LeanParserResources
binding=Sources/CompilerCore/Parser/GeneratedLeanBindings.swift
if [[ "$(uname -s)" == Darwin ]]; then libraries=(liblean_parser.dylib); else libraries=(liblean_parser.so libleanshared.so); fi
for artifact in "${libraries[@]}"; do printf 'test library bytes: %s\n' "$artifact" > "$resources/$artifact"; done
printf '// generated binding fixture\n' > "$binding"
source_hash=$(bash Scripts/build_lean.sh --print-source-fingerprint)
stamp="$resources/.lean-parser-fingerprint"
write_stamp() {
    printf '%s\n' "$source_hash" > "$stamp"
    (cd "$resources" && "${hash[@]}" "${libraries[@]}") >> "$stamp"
    if [[ "$1" == current ]]; then "${hash[@]}" "$binding" >> "$stamp"; fi
    "${hash[@]}" < "$stamp" | cut -d ' ' -f 1 > "$resources/.build-id"
}
verify() { bash Scripts/build_lean.sh --verify; }
reject() {
    rc=0
    verify > "$tmp/out" 2> "$tmp/err" || rc=$?
    [[ "$rc" != 0 ]]
}
write_stamp legacy
reject
write_stamp current
verify
# The Swift test wrapper must reject a stale build before calling Swift at
# all, while a prebuilt product invocation need not repeat this preflight.
mkdir -p Scripts/lib Tests "$tmp/bin"
cp "$script_dir/swift_test.sh" Scripts/
cp "$script_dir/lib/common.sh" Scripts/lib/
export PATH="$tmp/bin:$PATH" SWIFT_TRACE="$tmp/swift-trace"
export SWIFT_BUILD_SYSTEM=native SWIFT_TEST_BUILD_JOBS=1
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_TEST_WORKERS SWIFT_TEST_PRODUCT
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SWIFT_TRACE"
printf 'Test run with 1 tests passed\n'
SWIFT
chmod +x "$tmp/bin/swift"
test_wrapper() {
    local expected="$1" rc=0
    shift
    : > "$SWIFT_TRACE"
    bash Scripts/swift_test.sh "$@" > "$tmp/out" 2> "$tmp/err" || rc=$?
    if [[ "$expected" == fresh ]]; then
        [[ "$rc" == 0 && -s "$SWIFT_TRACE" ]]
    else
        [[ "$rc" != 0 && ! -s "$SWIFT_TRACE" ]]
        grep -Fq 'Stale Lean parser resources. Run bash Scripts/build_lean.sh' "$tmp/err"
    fi
}
test_wrapper fresh --filter Sample
fixture=Sources/LeanParser/ParserProofs/Runtime/Fixture.lean
cp -p "$fixture" "$tmp/original-lean"
printf 'def fixture : Nat := 2\n' > "$fixture"
# Identical mtime and size are not enough: fingerprint the actual contents.
touch -r "$tmp/original-lean" "$fixture"
test_wrapper stale --filter Sample
test_wrapper stale --list-tests
test_wrapper stale --package-path "$tmp" --filter Sample
test_wrapper stale --package-path="$tmp" --filter Sample
test_wrapper stale --filter last
test_wrapper stale --filter --skip-build
test_wrapper stale -Xswiftc --skip-build --filter Sample
test_wrapper fresh --skip-build --filter Sample
test_wrapper fresh --help
mkdir "$tmp/other-package"
test_wrapper fresh --package-path "$tmp/other-package" --filter Sample
test_wrapper fresh --package-path="$tmp/other-package" --filter Sample
# No resources: preserve existing Runtime-only and isolated script use.
mv "$resources" "$tmp/saved-resources"
mkdir "$resources"
test_wrapper fresh --filter Sample
rmdir "$resources"
mv "$tmp/saved-resources" "$resources"
cp -p "$tmp/original-lean" "$fixture"
test_wrapper fresh --filter Sample
echo 'Swift test wrapper rejects stale Lean sources before calling the toolchain'
cp "$binding" "$tmp/original"
printf '// different but nonempty\n' > "$binding"
reject
cp "$tmp/original" "$binding"
verify
: > "$binding"
reject
rm "$binding"
reject
echo 'Generated Lean Swift binding identity verified'
