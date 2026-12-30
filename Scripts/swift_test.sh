#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"
kswiftk_verification_worker_cap verification_cap || exit $?

focused=false
if [[ "${1:-}" == --focused ]]; then
    focused=true
    shift
fi

workers_override="${SWIFT_TEST_WORKERS:-}"
build_jobs_override="${SWIFT_TEST_BUILD_JOBS:-}"

# XCTest ships with full Xcode and with Linux Swift toolchains, but NOT with
# the macOS Command Line Tools. On a CLT-only toolchain 'swift test' fails in
# confusing ways: the auto-added --num-workers below is rejected up front with
# "'--num-workers' is only supported when testing with XCTest" (regardless of
# what --filter selects), and even without that flag any test file importing
# XCTest cannot build. Probe the repo (not just the toolchain) here so we can
# fail fast with an actionable message instead, and skip --num-workers once
# the repo is fully migrated to Swift Testing (the flag stays unsupported
# without XCTest).
tests_use_xctest=false
if kswiftk_tests_use_xctest "$SCRIPT_DIR/.."; then
    tests_use_xctest=true
elif (( $? != 1 )); then
    exit 2
fi

if [[ "$tests_use_xctest" == true ]] && [[ "$(uname -s)" == "Darwin" ]] && ! xcrun --find xctest >/dev/null 2>&1; then
    {
        echo "error: the active Swift toolchain has no XCTest (xcrun --find xctest failed),"
        echo "but Tests/ still contains XCTest-based tests, so 'swift test' cannot build or run them."
        echo "On macOS this usually means xcode-select points at the Command Line Tools."
        echo "Select a full Xcode:"
        echo "  sudo xcode-select -s /Applications/Xcode.app"
        echo "or prefix the command with:"
        echo "  DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer"
    } >&2
    exit 1
fi

has_parallel_flag=false
has_no_parallel_flag=false
has_workers_flag=false
has_jobs_flag=false
has_swift_testing_width_flag=false
supports_parallel_flags=true
has_skip_build=false
has_test_product=false
has_package_path=false
test_system="${SWIFT_BUILD_SYSTEM:-}"
declare -a filters=()
previous_arg=""
for arg in "$@"; do
    if [[ "$focused" == true ]]; then
        # A forwarded compiler/linker argument is not a SwiftPM filter, and
        # arguments after -- cannot establish the exact focused test selection.
        case "$previous_arg" in
            -Xswiftc|-Xcc|-Xcxx|-Xlinker)
                previous_arg=""
                continue
                ;;
        esac
        if [[ "$arg" == -- ]]; then
            echo "swift_test.sh: --focused does not accept a trailing argument separator." >&2
            exit 2
        fi
    fi
    case "$previous_arg" in
        --filter)
            filters+=("$arg")
            previous_arg=""
            continue
            ;;
        --build-system)
            test_system="$arg"
            previous_arg=""
            continue
            ;;
    esac
    case "$arg" in
        --parallel)
            has_parallel_flag=true
            ;;
        --no-parallel)
            has_parallel_flag=true
            has_no_parallel_flag=true
            ;;
        --num-workers|--num-workers=*)
            has_workers_flag=true
            ;;
        -j|-j[0-9]*|--jobs|--jobs=*)
            has_jobs_flag=true
            ;;
        --filter=*) filters+=("${arg#--filter=}") ;;
        --skip-build) has_skip_build=true ;;
        --test-product|--test-product=*) has_test_product=true ;;
        --package-path|--package-path=*) has_package_path=true ;;
        --build-system=*) test_system="${arg#--build-system=}" ;;
        --experimental-maximum-parallelization-width|--experimental-maximum-parallelization-width=*)
            has_swift_testing_width_flag=true
            ;;
        --list-tests|-l|list|last)
            supports_parallel_flags=false
            ;;
    esac
    previous_arg="$arg"
done

if [[ "$focused" == true ]]; then
    if [[ ${#filters[@]} != 1 || "$has_skip_build" == true || "$has_test_product" == true \
        || "$has_package_path" == true || "$supports_parallel_flags" == false \
        || -n "${SWIFT_TEST_PRODUCT:-}" || "$tests_use_xctest" == true \
        || -n "${KSWIFTK_CI_TEST_SOURCES_JSON+x}" || -n "${SWIFT_TEST_FOCUSED_SOURCES_JSON+x}" \
        || "$(pwd -P)" != "$(cd "$SCRIPT_DIR/.." && pwd -P)" ]]; then
        echo "swift_test.sh: --focused requires one filter, a Swift Testing build from the repository root, and no test product or source-selection overrides." >&2
        exit 2
    fi
    if ! focused_sources="$(python3 "$SCRIPT_DIR/resolve_ci_test_sources.py" --focused-filter "${filters[0]}")"; then
        exit 1
    fi
    export SWIFT_TEST_FOCUSED_SOURCES_JSON="$focused_sources"
fi

if [[ -n "$verification_cap" ]]; then
    has_jobs_flag=false
    if kswiftk_has_explicit_jobs_flag "$@"; then has_jobs_flag=true; fi
fi

declare -a command=(swift test)
kswiftk_verify_lean_test_inputs "$SCRIPT_DIR" "$@"

# Keep fast-build flags consistent with build_swift_tests.sh so SwiftPM does
# not invalidate the incremental cache or invoke XCTest on Swift-Testing-only
# bundles.
kswiftk_append_fast_build_flags command "$SCRIPT_DIR/.." "$tests_use_xctest"
if [[ "$supports_parallel_flags" == true ]]; then
    kswiftk_append_debug_info_flags command "$@"
    kswiftk_append_linux_linker_flags command build "$@"
fi

# Select the same build system used by build_swift_tests.sh so per-test-target
# products (swiftbuild) and their compilation cache are reused.
kswiftk_append_build_system_flag command

# Same reasoning: build and test must share compiler flags or the incremental
# cache is invalidated.
kswiftk_append_testing_plugin_path command

# When running a single test target product (required with swiftbuild's
# per-test-target products), tell `swift test` which product to load. Without
# this `swift test --skip-build` looks for the all-in-one PackageTests bundle.
test_product="${SWIFT_TEST_PRODUCT:-}"
if [[ "$focused" == true ]]; then
    # The resolver has proven this literal module prefix, including any safe
    # grouped method alternatives. Swiftbuild needs its explicit test product.
    if [[ -z "$test_system" ]]; then
        default_build_system="$(swift test --help-hidden 2>/dev/null | grep -A1 -- '--build-system <build-system>' | tr '\n' ' ' || true)"
        [[ "$default_build_system" == *'(default: swiftbuild)'* ]] && test_system=swiftbuild
    fi
    if [[ "$test_system" == swiftbuild && "${filters[0]}" =~ ^\^([A-Za-z_][A-Za-z_0-9]*)\\\. ]]; then
        test_product="${BASH_REMATCH[1]}"
    fi
fi
if [[ -z "$test_product" && "$has_test_product" == false && "$has_skip_build" == false \
    && "$supports_parallel_flags" == true && ${#filters[@]} == 1 ]]; then
    # An anchored, literal module prefix guarantees product ownership unless
    # alternation can bypass it. Allow only a simple suite/method group with
    # literal identifier alternatives; leave arbitrary regexes to all products.
    filter="${filters[0]}"
    grouped_methods='^[A-Za-z_][A-Za-z_0-9]*/\([A-Za-z_][A-Za-z_0-9]*(\|[A-Za-z_][A-Za-z_0-9]*)+\)$'
    if [[ "$filter" =~ ^\^([A-Za-z_][A-Za-z_0-9]*)\\\. ]]; then
        candidate_product="${BASH_REMATCH[1]}"
        prefix="^${candidate_product}\\."
        suffix="${filter#"$prefix"}"
        if [[ ( "$filter" != *'|'* || "$suffix" =~ $grouped_methods ) \
            && "$suffix" != \?* && "$suffix" != \** && "$suffix" != \{* \
            && -d "$SCRIPT_DIR/../Tests/$candidate_product" ]]; then
            if [[ -z "$test_system" ]]; then
                default_build_system="$(swift test --help-hidden 2>/dev/null | grep -A1 -- '--build-system <build-system>' | tr '\n' ' ' || true)"
                [[ "$default_build_system" == *'(default: swiftbuild)'* ]] && test_system=swiftbuild
            fi
            if [[ "$test_system" == swiftbuild ]]; then
                test_product="$candidate_product"
                echo "swift_test.sh: selecting test product $test_product from the anchored filter." >&2
            fi
        fi
    fi
fi
if [[ -n "$test_product" && "$has_test_product" == false ]]; then
    command+=(--test-product "$test_product")
fi

# Enable swiftbuild's integrated compilation cache if requested.
kswiftk_setup_compile_cache_env "${command[@]}" "$@"

# Append compilation-caching flags if enabled so `swift test --skip-build`
# uses the same -Xswiftc flags as the preceding build_swift_tests.sh call.
# Without identical flags SwiftPM may invalidate the incremental cache and
# rebuild from scratch.
kswiftk_append_compile_cache_flags command
if [[ "$supports_parallel_flags" == true ]]; then
    kswiftk_append_frontend_thread_flags command "$@"
fi

# -j and --num-workers both fall back to the same autodetected core count;
# detect_workers forks nproc/sysctl, so cache its result across both callers
# instead of probing twice. Assigns through a nameref (not a command
# substitution) so the cache actually persists across calls: `$(...)` runs in
# a subshell and would discard the "already detected" flag on return.
default_workers=""
default_workers_detected=false
resolve_worker_count() {
    local -n __out="$1"
    local override="$2"
    if [[ -n "$override" ]]; then
        __out="$override"
        return
    fi
    if [[ "$default_workers_detected" == false ]]; then
        default_workers="$(kswiftk_verification_default_workers "$verification_cap")"
        default_workers_detected=true
    fi
    __out="$default_workers"
}

if [[ "$has_jobs_flag" == false ]]; then
    resolve_worker_count build_jobs "$build_jobs_override"
    if [[ -n "$build_jobs" ]]; then
        command+=(-j "$build_jobs")
    fi
fi

if [[ "$supports_parallel_flags" == true ]]; then
    # --num-workers only controls XCTest. Swift Testing (including Golden)
    # needs its own width, even when the repo has no XCTest imports at all.
    # Preserve explicit Swift Testing CLI/environment overrides and let
    # --no-parallel disable parallelization in the runner as usual.
    if [[ -n "$workers_override" && "$has_swift_testing_width_flag" == false \
        && -z "${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-}" ]]; then
        if ! [[ "$workers_override" =~ ^[1-9][0-9]*$ ]]; then
            echo "error: SWIFT_TEST_WORKERS must be a positive integer" >&2
            exit 1
        fi
        export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH="$workers_override"
    elif [[ -n "$verification_cap" && "$has_no_parallel_flag" == false \
        && "$has_swift_testing_width_flag" == false \
        && -z "${SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH:-}" ]]; then
        resolve_worker_count workers ""
        export SWT_EXPERIMENTAL_MAXIMUM_PARALLELIZATION_WIDTH="$workers"
    fi

    if [[ "$has_parallel_flag" == false ]]; then
        command+=(--parallel)
    fi

    if [[ "$has_no_parallel_flag" == false && "$has_workers_flag" == false && "$tests_use_xctest" == true ]]; then
        resolve_worker_count workers "$workers_override"
        if [[ -n "$workers" ]]; then
            command+=(--num-workers "$workers")
        fi
    fi
fi

command+=("$@")

# ---------------------------------------------------------------------------
# Color helpers (disabled in CI unless NO_COLOR is unset and terminal present)
# ---------------------------------------------------------------------------
if [[ -t 2 && "${NO_COLOR:-}" == "" ]]; then
    RED='\033[0;31m'
    GREEN='\033[0;32m'
    YELLOW='\033[1;33m'
    BOLD='\033[1m'
    RESET='\033[0m'
else
    RED='' GREEN='' YELLOW='' BOLD='' RESET=''
fi

# ---------------------------------------------------------------------------
# Run swift test, capturing output while streaming it to the terminal.
# Parse failure lines to build a grouped summary.
#
# swift-corelibs-foundation's Process.run() is not fully race-free on Linux
# even with CommandRunner's launch-window lock (Sources/CompilerCore/Driver/
# CommandRunner.swift): that lock only serializes CommandRunner's own spawns
# against each other, but unrelated threads in the same test process (pipe
# drain threads, other tests' file I/O) can still mutate the fd table while a
# spawn's /proc/self/fd scan is in flight, occasionally SIGSEGV-ing the whole
# xctest process. SwiftPM reports that as a generic "exited with unexpected
# signal code" error with exit code 1 - indistinguishable from a real failure
# by exit code alone, but no per-test failure line is ever printed for it. So
# retry only when a crash signature is present AND no test failure was
# parsed, to avoid ever masking a genuine regression.
# ---------------------------------------------------------------------------

# Parse failed test names out of swift test's output, deduplicated in order.
# XCTest lines:        "Test Case '-[Suite.Class method]' failed"
# Swift Testing lines:  "FAILED: Suite/test"  or  "✗ Suite.test"
# A cheap substring check gates each regex so the (vast majority of) lines
# that can't match skip the more expensive pattern match entirely.
parse_failed_tests() {
    local -n __out="$1"
    local line match
    # swift-corelibs-xctest emits Class.method and a numeric duration.
    local linux_xctest_failure="^Test Case '([[:alnum:]_]+([.][[:alnum:]_]+)+)' failed [(]-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)? seconds[)]"$'\r?''$'
    local -A seen=()
    # A crash can leave a complete failure record without a final newline.
    # Include that record so a genuine failure cannot be retried as a crash.
    while IFS= read -r line || [[ -n "$line" ]]; do
        match=""
        if [[ "$line" == *"Test Case '-["* ]] && [[ "$line" =~ "Test Case '-["([^]]+)"]' failed" ]]; then
            match="${BASH_REMATCH[1]}"
        elif [[ "$line" == "Test Case '"* ]] && [[ "$line" =~ $linux_xctest_failure ]]; then
            match="${BASH_REMATCH[1]}"
        elif [[ "$line" == *FAILED:* ]] && [[ "$line" =~ ^[[:space:]]*FAILED:[[:space:]]*(.+)$ ]]; then
            match="${BASH_REMATCH[1]}"
        elif [[ "$line" == *"✘ Test "* ]] && [[ "$line" =~ ✘[[:space:]]+Test[[:space:]]+([^[:space:]]+) ]]; then
            match="${BASH_REMATCH[1]}"
        elif [[ "$line" == *[✗✖✘]* ]] && [[ "$line" =~ [✗✖✘][[:space:]]+([A-Za-z0-9_.]+[A-Za-z0-9_/.:]+) ]]; then
            match="${BASH_REMATCH[1]}"
        fi
        if [[ -n "$match" && -z "${seen[$match]:-}" ]]; then
            seen[$match]=1
            __out+=("$match")
        fi
    done < "$tmpout"
}

max_attempts=3
attempt=0

while true; do
    attempt=$(( attempt + 1 ))
    tmpout="$(mktemp "${TMPDIR:-/tmp}/swift_test_out.XXXXXX")"
    trap 'rm -f "$tmpout"' EXIT

    test_exit=0
    tee_exit=0
    if "${command[@]}" 2>&1 | tee "$tmpout"; then
        :
    else
        # Read PIPESTATUS before any subsequent command overwrites it.
        # Keep pipefail's rightmost nonzero exit, but do not treat a failed
        # output capture as a retryable Swift process crash.
        pipeline_status=("${PIPESTATUS[@]}")
        tee_exit="${pipeline_status[1]}"
        test_exit="${pipeline_status[0]}"
        if (( tee_exit != 0 )); then
            test_exit="$tee_exit"
            echo "swift_test.sh: unable to capture Swift test output (tee exit $tee_exit)." >&2
        fi
    fi

    declare -a unique_failures=()
    if (( tee_exit != 0 )); then
        # Preserve any readable failure records without superseding the
        # known capture failure if the log itself cannot be read.
        parse_failed_tests unique_failures || :
    else
        parse_failed_tests unique_failures
    fi

    if (( tee_exit == 0 && test_exit != 0 )) && (( ${#unique_failures[@]} == 0 )) \
        && grep -qE '\*\*\* Signal [0-9]+:|Program crashed:|exited with unexpected signal code' "$tmpout"; then
        # Surface an annotation (not just a stderr line) so recurrence of this
        # infra flake is countable from the Actions UI across runs/jobs.
        if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
            printf '::warning title=Test process crash (retried)::attempt %d/%d crashed with a signal; no test failure was reported\n' "$attempt" "$max_attempts"
        fi
        if (( attempt < max_attempts )); then
            echo "swift_test.sh: test process crashed with a signal (attempt $attempt/$max_attempts, no test failure was reported); retrying..." >&2
            rm -f "$tmpout"
            continue
        fi
        echo "swift_test.sh: test process crashed with a signal on all $attempt attempts; giving up." >&2
    fi
    break
done

# SwiftPM can exit successfully for a filter that matches no tests. Some
# mixed XCTest/Swift Testing runs print a zero count for one runner even when
# another runner succeeds, so a positive count takes precedence.
if [[ "$supports_parallel_flags" == true && ${#filters[@]} -gt 0 ]] && (( test_exit == 0 )); then
    zero_status=0
    grep -qF 'No matching test cases were run' "$tmpout" || zero_status=$?
    if (( zero_status == 1 )); then
        zero_status=0
        grep -qE 'Test run with 0 tests?|Executed 0 tests?' "$tmpout" || zero_status=$?
    fi
    if (( zero_status == 0 )); then
        positive_status=0
        grep -qE 'Test run with [1-9][0-9]* tests?|Executed [1-9][0-9]* tests?' "$tmpout" || positive_status=$?
        if (( positive_status == 1 )); then
            echo "swift_test.sh: no tests matched the filter; check the registered test names." >&2
            test_exit=1
        elif (( positive_status > 1 )); then
            echo "swift_test.sh: unable to scan filtered test output." >&2
            test_exit=2
        fi
    elif (( zero_status > 1 )); then
        echo "swift_test.sh: unable to scan filtered test output." >&2
        test_exit=2
    fi
fi

# A successful focused invocation must report actual selected Swift Testing
# results; silence from a runner is not sufficient evidence of coverage.
if [[ "$focused" == true ]] && (( test_exit == 0 )); then
    if ! grep -qE 'Test run with [1-9][0-9]* tests?' "$tmpout"; then
        echo "swift_test.sh: focused test execution did not report any tests." >&2
        test_exit=1
    fi
fi

# ---------------------------------------------------------------------------
# Emit grouped failure summary
# ---------------------------------------------------------------------------
emit_failure_summary() {
    local count="${#unique_failures[@]}"
    if (( count == 0 )); then
        if (( test_exit == 0 )) && [[ "$supports_parallel_flags" == true ]]; then
            printf >&2 "\n${GREEN}${BOLD}All tests passed.${RESET}\n"
        fi
        return
    fi

    printf >&2 "\n${RED}${BOLD}── Test Failures (%d) ──────────────────────────────────────────${RESET}\n" "$count"

    # Group by suite prefix (first component before '.' or '/').
    local suite
    local -a suite_order=()
    local -A suite_entries=()
    for t in "${unique_failures[@]}"; do
        suite="${t%%[./]*}"
        if [[ -z "${suite_entries[$suite]:-}" ]]; then
            suite_order+=("$suite")
        fi
        suite_entries[$suite]+="${t}"$'\n'
    done

    for suite in "${suite_order[@]}"; do
        printf >&2 "\n${YELLOW}${BOLD}[%s]${RESET}\n" "$suite"
        while IFS= read -r entry; do
            [[ -z "$entry" ]] && continue
            printf >&2 "  ${RED}✗${RESET} %s\n" "$entry"
            # Emit GitHub Actions error annotation (one per failure)
            if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
                printf '::error title=Test Failure::%s\n' "$entry"
            fi
        done <<< "${suite_entries[$suite]}"
    done

    printf >&2 "\n${RED}${BOLD}%d test(s) failed.${RESET}\n" "$count"

    # Hint for golden test failures
    for t in "${unique_failures[@]}"; do
        if [[ "$t" == *Golden* || "$t" == *golden* ]]; then
            printf >&2 "\n${YELLOW}Hint: golden mismatch detected — regenerate with:${RESET}\n"
            printf >&2 "  %s\n" "$GOLDEN_UPDATE_CMD"
            break
        fi
    done

    # Emit GitHub Actions step summary table
    if [[ "${GITHUB_ACTIONS:-}" == "true" && -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
        {
            printf '## Swift Test Failures (%d)\n\n' "$count"
            printf '| Suite | Test |\n'
            printf '|-------|------|\n'
            for t in "${unique_failures[@]}"; do
                printf '| `%s` | `%s` |\n' "${t%%[./]*}" "$t"
            done
            printf '\n'
        } >> "$GITHUB_STEP_SUMMARY"
    fi
}

emit_failure_summary

exit "$test_exit"
