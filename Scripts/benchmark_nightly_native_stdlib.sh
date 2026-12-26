#!/usr/bin/env bash
# Optional Nightly benchmark using the already-built release compiler.
set -euo pipefail

if [[ $# -ne 3 ]]; then
    echo "Usage: $0 MODE RELEASE_BIN_DIR NEW_RECEIPT_DIR" >&2
    exit 2
fi
mode="$1"
release_bin_dir="$2"
output_dir="$3"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
package_root="$(cd "$script_dir/.." && pwd)"
case "$mode" in
    cli-default-timed) mode_args=(--cli-default) ;;
    cli-default-untimed) mode_args=(--cli-default --no-phase-timing) ;;
    jobs8-timed) mode_args=(--jobs 8) ;;
    jobs8-codegen-parallel-timed) mode_args=(--jobs 8 --codegen-parallel) ;;
    jobs8-codegen2-timed) mode_args=(--jobs 8 --codegen-parallel --codegen-jobs 2) ;;
    *) echo "Invalid Native benchmark mode: $mode" >&2; exit 2 ;;
esac

# SwiftPM Linux release resources live adjacent to the executable. Fail
# rather than assume an unrelated checkout/resource set if ambiguous.
resources=()
for candidate in "$release_bin_dir/KSwiftK_CompilerCore.resources" \
                 "$release_bin_dir/CompilerCore_CompilerCore.resources"; do
    if [[ -d "$candidate/Stdlib" && -f "$candidate/LeanParserResources/liblean_parser.so" ]]; then
        resources+=("$candidate")
    fi
done
if [[ "${#resources[@]}" -ne 1 ]]; then
    echo "Expected exactly one release CompilerCore resource directory, found ${#resources[@]}" >&2
    exit 1
fi
llvm_args=()
if [[ -n "${KSWIFTK_LLVM_DYLIB:-}" ]]; then
    llvm_args=(--llvm-library "$KSWIFTK_LLVM_DYLIB")
fi
exec python3 "$script_dir/benchmark_native_stdlib.py" \
    --compiler "$release_bin_dir/kswiftc" \
    --compiler-revision "$(git -C "$package_root" rev-parse HEAD)" \
    --compiler-build release --package-root "$package_root" \
    --stdlib-root "${resources[0]}/Stdlib" \
    --lean-library "${resources[0]}/LeanParserResources/liblean_parser.so" \
    --output-dir "$output_dir" "${mode_args[@]}" "${llvm_args[@]}"
