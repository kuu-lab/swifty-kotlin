# Shared shell helpers for Scripts/*.sh

[[ -n "${_KSWIFTK_SCRIPTS_COMMON_SH:-}" ]] && return 0
_KSWIFTK_SCRIPTS_COMMON_SH=1

# Scripts sourcing this file rely on bash >= 4 features (associative arrays,
# mapfile). macOS ships bash 3.2 at /bin/bash; the `#!/usr/bin/env bash`
# shebangs pick up a newer bash from PATH (e.g. Homebrew's).
if (( BASH_VERSINFO[0] < 4 )); then
    echo "Scripts/*.sh require bash >= 4 (found $BASH_VERSION; on macOS: brew install bash)" >&2
    exit 1
fi

# Canonical golden-update command, shown in failure hints. The -swift-version
# flags match the CI (Full Swift Tests) language mode; keep in sync with the
# "Golden update workflow" section of Scripts/README.md.
GOLDEN_UPDATE_CMD="UPDATE_GOLDEN=1 bash Scripts/swift_test.sh --filter matchesGolden -Xswiftc -swift-version -Xswiftc 6"

detect_workers() {
    local detected

    # Linux: use nproc if available.
    if detected="$(nproc 2>/dev/null)" \
        && [[ "$detected" =~ ^[0-9]+$ ]] \
        && (( detected > 0 )); then
        printf "%s" "$detected"
        return
    fi

    # macOS: use logical cores by default to maximize XCTest worker concurrency.
    if detected="$(sysctl -n hw.logicalcpu 2>/dev/null)" \
        && [[ "$detected" =~ ^[0-9]+$ ]] \
        && (( detected > 0 )); then
        printf "%s" "$detected"
        return
    fi

    if detected="$(sysctl -n hw.physicalcpu 2>/dev/null)" \
        && [[ "$detected" =~ ^[0-9]+$ ]] \
        && (( detected > 0 )); then
        printf "%s" "$detected"
        return
    fi

    printf ""
}

# Coordinate local Swift builds across worktrees. CI keeps its existing
# concurrency unless the caller explicitly configures SWIFT_BUILD_SLOTS.
kswiftk_resolve_build_slots() {
    local -n __slots_result="$1"
    local count="${SWIFT_BUILD_SLOTS:-}"
    if [[ -z "$count" ]]; then
        if [[ "${CI:-}" == true || "${CI:-}" == 1 || "${GITHUB_ACTIONS:-}" == true ]]; then
            count=0
        else
            count=2
        fi
    fi
    if ! [[ "$count" =~ ^(0|[1-9][0-9]*)$ ]]; then
        echo "error: SWIFT_BUILD_SLOTS must be a non-negative integer" >&2
        return 1
    fi
    __slots_result="$count"
}

kswiftk_wrap_build_slots() {
    local -n __build_command="$1"
    local slots="$2" script_dir="$3"
    (( slots > 0 )) || return 0
    if command -v python3 >/dev/null 2>&1; then
        local slot_dir="${SWIFT_BUILD_SLOT_DIR:-/tmp/kswiftk-swift-build-slots-$(id -u)}"
        __build_command=(python3 "$script_dir/lib/swift_build_slots.py" "$slots" "$slot_dir" "${__build_command[@]}")
    else
        echo "Swift build: python3 is unavailable; cross-worktree build slots are disabled." >&2
    fi
}

# Append Swift 6.3+ compilation-caching flags to the named bash array when
# SWIFT_ENABLE_COMPILE_CACHE is set. Both the build step and the test step must
# pass identical -Xswiftc flags to avoid invalidating SwiftPM's incremental cache.
kswiftk_append_compile_cache_flags() {
    local -n __flags_array="$1"
    if [[ "${SWIFT_ENABLE_COMPILE_CACHE:-}" == "1" ]]; then
        local cas_path="${SWIFT_CAS_PATH:-${TMPDIR:-/tmp}/swift-cas}"
        # swift-driver silently disables caching unless the build also uses
        # explicit modules ("warning: -cache-compile-job cannot be used without
        # explicit module build, turn off caching").
        __flags_array+=(-Xswiftc -explicit-module-build)
        __flags_array+=(-Xswiftc -cache-compile-job)
        __flags_array+=(-Xswiftc -cas-path -Xswiftc "$cas_path")
    fi
    if [[ "${SWIFT_ENABLE_CACHE_REMARKS:-}" == "1" ]]; then
        __flags_array+=(-Xswiftc -Rcache-compile-job)
    fi
}

# For swiftbuild (the new Swift Build preview engine in Swift 6.3+), enable the
# integrated Swift/Clang compilation caches by setting the build-system defaults.
# This is a separate mechanism from the -Xswiftc -cache-compile-job flags used
# by the legacy native build system and must be set in the environment.
kswiftk_setup_compile_cache_env() {
    if [[ "${SWIFT_ENABLE_COMPILE_CACHE:-}" == "1" ]]; then
        if [[ "${SWIFT_BUILD_SYSTEM:-}" == "swiftbuild" ]]; then
            export EnableSwiftCachingByDefault=true
            export EnableClangCachingByDefault=true
            export EnableSwiftExplicitModulesByDefault=true
        fi
    fi
}

# Return 0 if Tests/ contains any Swift file importing XCTest.
kswiftk_tests_use_xctest() {
    local repo_root="$1"
    [[ -d "$repo_root/Tests" ]] && grep -rq --include='*.swift' "import XCTest" "$repo_root/Tests"
}

# Append opt-in CI fast-build flags when KSWIFTK_CI_FAST_BUILD=1.
# - mode=build (default): used by `swift build` and `swift test` invocations.
#   Adds `-debug-info-format none`, and when the repo has no XCTest imports
#   adds `--disable-xctest`. Note: `--disable-index-store` is intentionally NOT
#   added because on Linux `swift build --build-tests` (native build system)
#   still runs index-based test discovery for `all-discovered-tests.swift` even
#   with `--disable-xctest`, failing with "index store path does not exist".
# - mode=list: used by `swift test list`, which accepts `--disable-xctest`
#   but not `-debug-info-format`.
kswiftk_append_fast_build_flags() {
    local -n __flags_array="$1"
    local repo_root="$2"
    local mode="${3:-build}"
    [[ "${KSWIFTK_CI_FAST_BUILD:-}" == "1" ]] || return 0
    if [[ "$mode" == "build" ]]; then
        __flags_array+=(-debug-info-format none)
    fi
    if ! kswiftk_tests_use_xctest "$repo_root"; then
        __flags_array+=(--disable-xctest)
    fi
}

# Append the shared --build-system flag (from SWIFT_BUILD_SYSTEM) to the named
# bash array when set. build_swift_tests.sh, swift_test.sh, and
# shard_swift_tests.sh must all select the same build system so swiftbuild's
# per-test-target products and compilation cache are reused across build and
# test invocations.
kswiftk_append_build_system_flag() {
    local -n __flags_array="$1"
    if [[ -n "${SWIFT_BUILD_SYSTEM:-}" ]]; then
        __flags_array+=(--build-system "$SWIFT_BUILD_SYSTEM")
    fi
}

# On CLT-only macOS toolchains, libTestingMacros.dylib lives in the nested
# host/plugins/testing/ directory. Neither the flat plugin scan
# (-load-resolved-plugin) nor SwiftPM's -plugin-path wiring at
# swift-tools-version >= 6.2 reaches it, so any file expanding Testing macros
# (@Test/#expect/#require) fails with "plugin for module 'TestingMacros' not
# found". When the nested plugin exists but the flat one does not, pass
# -plugin-path explicitly. No-op on Linux or toolchains with a flat layout.
kswiftk_append_testing_plugin_path() {
    local -n __flags_array="$1"
    [[ "$(uname -s)" == "Darwin" ]] || return 0
    local swiftc_path plugins_dir
    swiftc_path="$(xcrun --find swiftc 2>/dev/null)" || return 0
    plugins_dir="$(cd "$(dirname "$swiftc_path")/../lib/swift/host/plugins" 2>/dev/null && pwd)"
    [[ -n "$plugins_dir" && -f "$plugins_dir/testing/libTestingMacros.dylib" ]] || return 0
    [[ -f "$plugins_dir/libTestingMacros.dylib" ]] && return 0
    __flags_array+=(-Xswiftc -plugin-path -Xswiftc "$plugins_dir/testing")
}
