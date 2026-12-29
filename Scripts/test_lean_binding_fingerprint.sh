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
