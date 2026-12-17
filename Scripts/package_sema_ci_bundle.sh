#!/usr/bin/env bash
# Package the native test runner plus runtime inputs, not the expensive CAS,
# object files, or build graph. Test shards always run with --skip-build.
set -euo pipefail

if (( $# != 1 )); then
    echo "usage: $0 /absolute/path/to/sema-tests.tar.zst" >&2
    exit 2
fi
archive="$1"
repo_root="$(pwd -P)"
bin_dir="$(swift build --build-system native --show-bin-path)"
case "$bin_dir" in
    "$repo_root"/.build/*) bin_dir="${bin_dir#"$repo_root"/}" ;;
    *) echo "Expected SwiftPM build products under $repo_root/.build: $bin_dir" >&2; exit 1 ;;
esac

shopt -s nullglob
runners=("$bin_dir"/*PackageTests.xctest)
if (( ${#runners[@]} != 1 )); then
    echo "Expected exactly one native SwiftPM test runner in $bin_dir." >&2
    exit 1
fi
products=("${runners[0]}")
if [[ -L .build/debug ]]; then
    products+=(.build/debug)
fi
for path in "$bin_dir"/*; do
    case "$path" in
        *.resources|*.bundle|*.so|*.so.*|*.dylib) products+=("$path") ;;
        *) [[ ! -f "$path" || ! -x "$path" || "$path" == "${runners[0]}" ]] || products+=("$path") ;;
    esac
done

staging="$(mktemp -d)"
trap 'rm -r "$staging"' EXIT
swift --version > "$staging/sema-swift-version.txt"
tar -cf - "${products[@]}" \
    Sources/CompilerCore/LeanParserResources \
    Sources/CompilerCore/Parser/GeneratedLeanBindings.swift \
    Sources/LeanParser/ParserProofs/Runtime/TypedDispatch*.lean \
    Sources/LeanParser/ParserProofs/Runtime/TypedScalar.lean \
    Sources/LeanParser/Bridge/TypedDispatch.c \
    Sources/LeanParser/Bridge/TypedScalar.c \
    -C "$staging" sema-swift-version.txt | zstd -T0 -1 -o "$archive"
ls -lh "$archive"
