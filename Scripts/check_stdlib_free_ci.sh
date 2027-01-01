#!/usr/bin/env bash
# Exercise the stdlib-free CI contract through the already-built compiler.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
kswiftc="${KSWIFTC:-$repo_root/.build/debug/kswiftc}"
[[ -x "$kswiftc" ]] || { echo "Compiler not built: $kswiftc" >&2; exit 1; }

work_dir="$(mktemp -d)"
trap 'rm -rf "$work_dir"' EXIT
export KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1
export KSWIFTK_STDLIB_CACHE_DIR="$work_dir/stdlib-cache"
export KSWIFTK_DAEMON_SOCKET="$work_dir/unused.sock"
unset KSWIFTK_STDLIB_LIBRARY

printf '%s\n' 'fun main() { val result = 6 * 7 }' > "$work_dir/main.kt"

expect_rejected() {
    local diagnostic="$1" status
    shift
    if "$kswiftc" "$@" >"$work_dir/rejected.log" 2>&1; then
        echo "Expected compiler to reject guarded invocation: $*" >&2
        return 1
    else
        status=$?
    fi
    # These compiler guard diagnostics are ordinary failures (exit 1),
    # not successful verification of a crash that happened to print one.
    if [[ "$status" != 1 ]]; then
        cat "$work_dir/rejected.log" >&2
        echo "Expected compiler rejection exit 1, got $status: $*" >&2
        return 1
    fi
    if ! grep -F -- "$diagnostic" "$work_dir/rejected.log"; then
        cat "$work_dir/rejected.log" >&2
        echo "Missing guard diagnostic: $diagnostic" >&2
        return 1
    fi
}

"$kswiftc" --no-stdlib --emit kir "$work_dir/main.kt" -o "$work_dir/main.kir"
test -s "$work_dir/main.kir"

expect_rejected 'KSWIFTK-SOURCE-0104' \
    --stdlib-from-source --profile minimal --emit kir "$work_dir/main.kt" -o "$work_dir/source.kir"
expect_rejected 'KSWIFTK-SOURCE-0104' \
    --stdlib-only --profile minimal --emit library -o "$work_dir/stdlib.kklib"
expect_rejected 'KSWIFTK-SOURCE-0104' \
    --stdlib-only --emit jar -o "$work_dir/stdlib.jar"
expect_rejected 'forbids StdlibArtifactBuilder.build()' \
    --profile minimal --emit kir "$work_dir/main.kt" -o "$work_dir/artifact.kir"

test ! -e "$work_dir/source.kir"
test ! -e "$work_dir/artifact.kir"
test ! -e "$work_dir/stdlib.kklib"
test ! -e "$work_dir/stdlib.jar"
manifests="$(find "$work_dir/stdlib-cache" -name manifest.json -print)"
test -z "$manifests"
echo 'Stdlib-free compilation passed; source injection and cold artifact builds were rejected.'
