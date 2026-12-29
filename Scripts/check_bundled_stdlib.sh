#!/usr/bin/env bash
# Type-check the bundled native stdlib sources with the already-built compiler,
# stopping before code generation and linking.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kswiftc="${KSWIFTC:-$repo_root/.build/debug/kswiftc}"
[[ -x "$kswiftc" ]] || { echo "Compiler not built: $kswiftc" >&2; exit 1; }

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
export KSWIFTK_STDLIB_CACHE_DIR="$work_dir/stdlib-cache"
export KSWIFTK_DAEMON_SOCKET="$work_dir/unused.sock"
unset KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS KSWIFTK_STDLIB_LIBRARY

printf '%s\n' 'fun main() {}' > "$work_dir/main.kt"
"$kswiftc" --stdlib-from-source --emit kir "$work_dir/main.kt" -o "$work_dir/main.kir"
test -s "$work_dir/main.kir"
echo 'Bundled stdlib sources compiled without errors.'
