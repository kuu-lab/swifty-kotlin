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
    local probe detected
    local -a command
    # Linux nproc first; on macOS prefer logical over physical cores.
    for probe in nproc hw.logicalcpu hw.physicalcpu; do
        if [[ "$probe" == nproc ]]; then
            command=(nproc)
        else
            command=(sysctl -n "$probe")
        fi
        if detected="$("${command[@]}" 2>/dev/null)" \
            && [[ "$detected" =~ ^[0-9]+$ ]] \
            && (( detected > 0 )); then
            printf "%s" "$detected"
            return
        fi
    done
    return 0
}

# An explicit caller-owned budget is opt-in. A job cap is not a memory limit:
# callers choose a conservative per-job estimate and reserve other memory first.
# Empty/missing pairs and out-of-range values fail before starting Swift.
kswiftk_verification_worker_cap() {
    local -n __cap="$1"
    __cap=""
    if [[ -z "${KSWIFTK_VERIFY_MEMORY_BUDGET_MIB+x}" && -z "${KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB+x}" ]]; then
        return 0
    fi
    local budget="${KSWIFTK_VERIFY_MEMORY_BUDGET_MIB:-}"
    local per_worker="${KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB:-}"
    if ! [[ "$budget" =~ ^[1-9][0-9]{0,8}$ && "$per_worker" =~ ^[1-9][0-9]{0,8}$ ]]; then
        echo "error: KSWIFTK_VERIFY_MEMORY_BUDGET_MIB and KSWIFTK_VERIFY_MEMORY_PER_WORKER_MIB must both be positive integers (at most 999999999)" >&2
        return 2
    fi
    if (( budget < per_worker )); then
        echo "error: verification memory budget is smaller than one worker" >&2
        return 2
    fi
    __cap="$(( budget / per_worker ))"
}

kswiftk_verification_default_workers() {
    local cap="$1" workers
    if [[ -z "$cap" ]]; then
        detect_workers
        return
    fi
    workers="$(detect_workers)"
    if [[ -z "$workers" ]] || (( workers > cap )); then
        workers="$cap"
    fi
    printf '%s' "$workers"
}

# Recognize SwiftPM job options without mistaking a forwarded compiler flag
# for one. This is used only by the opt-in budget path.
kswiftk_has_explicit_jobs_flag() {
    local arg skip=false
    for arg in "$@"; do
        if [[ "$skip" == true ]]; then
            skip=false
            continue
        fi
        case "$arg" in
            --) break ;;
            -Xswiftc|-Xcc|-Xcxx|-Xlinker|--filter|--build-system) skip=true ;;
            -j|-j[0-9]*|--jobs|--jobs=*) return 0 ;;
        esac
    done
    return 1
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
    [[ "${SWIFT_ENABLE_COMPILE_CACHE:-}" == "1" ]] || return 0
    # Inspect the effective SwiftPM arguments, in command order, because
    # wrappers may append either the environment override or CLI flags last.
    local backend="${SWIFT_BUILD_SYSTEM:-}" previous="" arg
    for arg in "$@"; do
        [[ "$arg" != -- ]] || break
        case "$previous" in
            --build-system) backend="$arg"; previous=""; continue ;;
            -Xswiftc|-Xcc|-Xcxx|-Xlinker) previous=""; continue ;;
        esac
        case "$arg" in
            --build-system=*) backend="${arg#--build-system=}" ;;
        esac
        previous="$arg"
    done
    if [[ "$backend" == "swiftbuild" ]]; then
        export EnableSwiftCachingByDefault=true
        export EnableClangCachingByDefault=true
        export EnableSwiftExplicitModulesByDefault=true
    fi
}

# Return 0 if XCTest is imported, 1 if not, and >1 on scan errors.
kswiftk_tests_use_xctest() {
    local repo_root="$1" status
    [[ -d "$repo_root/Tests" ]] || return 1
    if grep -rq --include='*.swift' "import XCTest" "$repo_root/Tests"; then
        return 0
    else
        status=$?
    fi
    if (( status != 1 )); then
        echo "error: failed to scan Swift test sources for XCTest imports." >&2
    fi
    return "$status"
}

# Append opt-in CI fast-build flags when KSWIFTK_CI_FAST_BUILD=1.
# Add `--disable-xctest` for build, test, and test-list when the repo has no
# XCTest imports. `--disable-index-store` is intentionally NOT added because
# on Linux `swift build --build-tests` (native build system) still runs
# index-based test discovery for `all-discovered-tests.swift` even with
# `--disable-xctest`, failing with "index store path does not exist".
kswiftk_append_fast_build_flags() {
    local -n __flags_array="$1"
    local repo_root="$2"
    [[ "${KSWIFTK_CI_FAST_BUILD:-}" == "1" ]] || return 0
    # swift_test.sh already discovers XCTest availability for worker flags.
    # Reuse that result within this invocation, never across source changes.
    local uses_xctest="${3:-}"
    if [[ -z "$uses_xctest" ]]; then
        uses_xctest=false
        if kswiftk_tests_use_xctest "$repo_root"; then
            uses_xctest=true
        elif (( $? != 1 )); then
            return 2
        fi
    fi
    if [[ "$uses_xctest" == false ]]; then
        __flags_array+=(--disable-xctest)
    fi
}

# Configure DWARF emission and ELF debug-section compression for build/test runs.
# KSWIFTK_DEBUG_INFO selects:
# - none:        strip debug info completely (default when KSWIFTK_CI_FAST_BUILD=1)
# - line-tables: emit backtrace line tables only, omitting bulky type DWARF (default)
# - full:        keep SwiftPM's full DWARF (compressing ELF debug sections on Linux)
kswiftk_append_debug_info_flags() {
    local -n __flags_array="$1"
    shift

    local arg
    for arg in "$@"; do
        case "$arg" in
            -debug-info-format|-debug-info-format=*|-g|-g0|-gline-tables-only)
                return 0
                ;;
        esac
    done

    local debug_mode="${KSWIFTK_DEBUG_INFO:-}"
    if [[ -z "$debug_mode" ]]; then
        if [[ "${KSWIFTK_CI_FAST_BUILD:-}" == "1" ]]; then
            debug_mode="none"
        elif [[ "${KSWIFTK_FULL_DEBUG_INFO:-}" == "1" ]]; then
            debug_mode="full"
        else
            debug_mode="line-tables"
        fi
    fi

    case "$debug_mode" in
        none)
            __flags_array+=(-debug-info-format none -Xcc -g0)
            ;;
        line-tables)
            __flags_array+=(-Xswiftc -gline-tables-only -Xcc -gline-tables-only)
            if [[ "$(uname -s)" == "Linux" ]]; then
                __flags_array+=(-Xlinker --compress-debug-sections=zstd)
            fi
            ;;
        full)
            if [[ "$(uname -s)" == "Linux" ]]; then
                __flags_array+=(-Xlinker --compress-debug-sections=zstd)
            fi
            ;;
        *)
            echo "error: unsupported KSWIFTK_DEBUG_INFO='$debug_mode' (expected none, line-tables, or full)" >&2
            return 1
            ;;
    esac
}

# Prefer lld for ELF linking on Linux when available (opt out via
# KSWIFTK_USE_LLD=0). Official Swift Linux toolchains bundle usr/bin/ld.lld; if
# only a versioned system lld-N binary is installed, pass its path via --ld-path.
kswiftk_append_linux_linker_flags() {
    local -n __flags_array="$1"
    local mode="${2:-build}"
    shift 2 || true
    [[ "$mode" == "build" ]] || return 0
    [[ "${KSWIFTK_HOST_OS:-$(uname -s)}" == "Linux" ]] || return 0
    [[ "${KSWIFTK_USE_LLD:-1}" != "0" ]] || return 0

    local arg
    for arg in "$@"; do
        case "$arg" in
            -use-ld|-use-ld=*|--ld-path|--ld-path=*|-fuse-ld=*)
                return 0
                ;;
        esac
    done

    if command -v ld.lld >/dev/null 2>&1; then
        __flags_array+=(-Xswiftc -use-ld=lld)
        return 0
    fi

    local dir candidate name ver best_ver=-1 best_path=""
    local IFS=':'
    for dir in $PATH; do
        [[ -n "$dir" && -d "$dir" ]] || continue
        for candidate in "$dir"/ld.lld-*; do
            [[ -f "$candidate" && -x "$candidate" ]] || continue
            name="${candidate##*/}"
            ver="${name#ld.lld-}"
            [[ "$ver" =~ ^[0-9]+$ ]] || continue
            if (( 10#$ver > best_ver )); then
                best_ver=$((10#$ver))
                best_path="$candidate"
            fi
        done
    done
    if [[ -n "$best_path" ]]; then
        __flags_array+=(-Xswiftc -use-ld=lld -Xswiftc "--ld-path=$best_path")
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

# SwiftPM -j limits driver jobs, not the WMO frontend's -num-threads.
# Native SwiftPM places explicit -Xswiftc flags after its automatic thread
# count; swiftbuild can append a higher automatic count after those flags.
# Require explicit native selection rather than silently switching engines.
# The array contains already-appended flags; trailing args will be appended
# later by swift_build.sh/swift_test.sh, so examine actual command order.
kswiftk_append_frontend_thread_flags() {
    local -n __flags_array="$1"
    shift
    local threads="${SWIFT_FRONTEND_THREADS:-}"
    [[ -n "$threads" ]] || return 0
    if ! [[ "$threads" =~ ^[1-9][0-9]*$ ]]; then
        echo "error: SWIFT_FRONTEND_THREADS must be a positive integer" >&2
        return 1
    fi

    local backend="" previous="" arg
    local explicit_threads=false
    for arg in "${__flags_array[@]}" "$@"; do
        [[ "$arg" != -- ]] || break
        if [[ "$previous" == --build-system ]]; then
            backend="$arg"
        elif [[ "$previous" == -Xswiftc ]]; then
            case "$arg" in
                -num-threads|-num-threads=*) explicit_threads=true ;;
            esac
        else
            case "$arg" in
                --build-system=*) backend="${arg#--build-system=}" ;;
                -Xswiftc=-num-threads|-Xswiftc=-num-threads=*) explicit_threads=true ;;
            esac
        fi
        previous="$arg"
    done

    if [[ "$backend" != native ]]; then
        echo "error: SWIFT_FRONTEND_THREADS requires explicit native SwiftPM (SWIFT_BUILD_SYSTEM=native or --build-system native); swiftbuild may override -num-threads" >&2
        return 1
    fi
    [[ "$explicit_threads" == false ]] || return 0
    __flags_array+=(-Xswiftc -num-threads -Xswiftc "$threads")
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

# A normal build can copy a Lean dylib from the previous branch into a newly
# rebuilt test product. Use the existing content-based verifier before Swift
# starts. Skip prebuilt products (CI already verified before building them),
# information-only commands and explicitly selected unrelated packages.
# A resource-less checkout can still build Runtime-only tests.
kswiftk_verify_lean_test_inputs() {
    local script_dir="$1"
    shift
    local resources="$script_dir/../Sources/CompilerCore/LeanParserResources"
    if [[ ! -e "$resources/.build-id" && ! -e "$resources/.lean-parser-fingerprint" \
        && ! -e "$resources/liblean_parser.dylib" && ! -e "$resources/liblean_parser.so" ]]; then
        return 0
    fi
    local arg previous="" package_path=""
    for arg in "$@"; do
        case "$previous" in
            --package-path) package_path="$arg"; previous=""; continue ;;
            --filter|--skip|--test-product|--build-system|-j|--jobs|--num-workers|--scratch-path|--configuration|-c|-Xswiftc|-Xcc|-Xcxx|-Xlinker)
                previous=""; continue ;;
        esac
        case "$arg" in
            --skip-build|--help|-h|--help-hidden|--version|last) return 0 ;;
            --package-path=*) package_path="${arg#--package-path=}" ;;
            --)
                # Remaining arguments belong to the test runner, not SwiftPM.
                break ;;
        esac
        previous="$arg"
    done
    if [[ -n "$package_path" && ! "$package_path" -ef "$script_dir/.." ]]; then
        return 0
    fi
    bash "$script_dir/build_lean.sh" --verify
}
