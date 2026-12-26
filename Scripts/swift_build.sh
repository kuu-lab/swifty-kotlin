#!/usr/bin/env bash
# Coordinate focused SwiftPM builds with swift_test.sh across local worktrees.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
kswiftk_verification_worker_cap verification_cap || exit $?

has_jobs_flag=false
for arg in "$@"; do
    case "$arg" in
        -j|-j[0-9]*|--jobs|--jobs=*) has_jobs_flag=true ;;
    esac
done

if [[ -n "$verification_cap" ]]; then
    has_jobs_flag=false
    if kswiftk_has_explicit_jobs_flag "$@"; then has_jobs_flag=true; fi
fi

declare -a command=(swift build)

# Match swift_test.sh so alternating focused builds and tests does not change
# SwiftPM's build system, plugin search path, debug info, or compilation cache settings.
kswiftk_append_fast_build_flags command "$SCRIPT_DIR/.."
kswiftk_append_debug_info_flags command "$@"
kswiftk_append_linux_linker_flags command build "$@"
kswiftk_append_build_system_flag command
kswiftk_append_testing_plugin_path command
kswiftk_setup_compile_cache_env "${command[@]}" "$@"
kswiftk_append_compile_cache_flags command
kswiftk_append_frontend_thread_flags command "$@"

if [[ "$has_jobs_flag" == false ]]; then
    build_jobs="${SWIFT_BUILD_JOBS:-}"
    if [[ -z "$build_jobs" ]]; then
        build_jobs="$(kswiftk_verification_default_workers "$verification_cap")"
    fi
    if [[ -n "$build_jobs" ]]; then
        command+=(-j "$build_jobs")
    fi
fi
command+=("$@")
exec "${command[@]}"
