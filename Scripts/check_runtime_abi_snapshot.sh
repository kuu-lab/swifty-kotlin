#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

lean_bin=${LEAN:-lean}
case "$lean_bin" in
    /*) ;;
    */*) lean_bin="$PWD/$lean_bin" ;;
esac

cd "$(dirname "${BASH_SOURCE[0]}")/.."
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-runtime-abi.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
fixture_dir="$PWD/Tests/Formal"

swiftc -swift-version 6 -module-cache-path "$work_dir/modules" \
    Sources/RuntimeABI/*.swift "$fixture_dir/RuntimeABISnapshotFixture.swift" -o "$work_dir/export"
spec_version=$("$work_dir/export")

lean_prefix=$(cd Sources/LeanParser && "$lean_bin" --print-prefix)

(
    cd Sources/LeanParser
    "$lean_prefix/bin/lake" build +ParserProofs.Contracts.RuntimeABISnapshot
    for width in 32 64; do
        "$work_dir/export" "$width" "$work_dir/snapshot.json" "$work_dir/runtime_abi.h"
        if ! "$lean_prefix/bin/lake" env "$lean_bin" --run "$fixture_dir/RuntimeABISnapshot.lean" \
            "$work_dir/snapshot.json" "$spec_version" "$width" "$fixture_dir/RuntimeABILinkFixture.ll.in" \
            > "$work_dir/caller.ll"; then
            cat "$work_dir/caller.ll" >&2
            exit 1
        fi
    done
)

clang_bin=${CLANG:-}
if [ -z "$clang_bin" ]; then
    filtered_path=""
    IFS=: read -r -a path_entries <<< "$PATH"
    for entry in "${path_entries[@]}"; do
        [ "${entry%/}" = "${lean_prefix%/}/bin" ] && continue
        filtered_path="${filtered_path:+$filtered_path:}$entry"
    done
    clang_bin=$(PATH="$filtered_path" command -v clang || echo clang)
fi

"$clang_bin" -Werror -Wno-nullability-completeness -Wno-override-module -I "$work_dir" \
    "$work_dir/caller.ll" "$fixture_dir/RuntimeABILinkFixture.c" -o "$work_dir/link-fixture"
"$work_dir/link-fixture"
echo "Runtime ABI snapshots match Swift and Lean at 32 and 64 bits. The 64-bit link fixture passed."
