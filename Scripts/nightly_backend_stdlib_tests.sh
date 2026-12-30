#!/usr/bin/env bash
# Usage: nightly_backend_stdlib_tests.sh exclude-patterns
#        nightly_backend_stdlib_tests.sh run <others|jvm|artifact> [swift_test.sh flags...]
#
# Reads Scripts/nightly_backend_stdlib_tests.txt. `exclude-patterns` prints the
# patterns the backend shards pass to shard_swift_tests.sh --list-exclude-file.
# `run` runs one process per suite, serially, and continues after a failure. The
# workflow runs each group on a runner of its own.
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
list="$script_dir/nightly_backend_stdlib_tests.txt"

# One "<suite>\t<test names>" line per suite, in list order; no names means all.
suites() {
    awk -F/ '
        /^#/ || /^$/ { next }
        !($1 in seen) { seen[$1] = 1; order[++count] = $1 }
        NF == 1 { whole[$1] = 1; next }
        { names[$1] = names[$1] (names[$1] == "" ? "" : "|") $2 }
        END {
            for (i = 1; i <= count; i++) {
                suite = order[i]
                printf "%s\t%s\n", suite, (suite in whole ? "" : names[suite])
            }
        }
    ' "$list"
}

mode="${1:-}"
[[ $# -gt 0 ]] && shift
case "$mode" in
    exclude-patterns)
        # One pattern per entry, for `grep -E -f`: a single joined regex would
        # be about 20 KB, more than every awk accepts.
        awk -F/ '
            /^#/ || /^$/ { next }
            { printf "^CompilerBackendTests\\.%s/%s\n", $1, (NF == 1 ? "" : $2 "\\(") }
        ' "$list"
        ;;
    run)
        group="${1:-}"
        case "$group" in
            others) select='$1 != "JVMBackendTests" && $1 != "StdlibArtifactRegressionTests"' ;;
            jvm) select='$1 == "JVMBackendTests"' ;;
            artifact) select='$1 == "StdlibArtifactRegressionTests"' ;;
            *) echo "nightly_backend_stdlib_tests.sh: unknown group '$group'" >&2; exit 2 ;;
        esac
        shift
        summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
        log="$(mktemp)"
        suite_tmp=""
        cleanup_log() {
            if [[ -n "$suite_tmp" ]]; then
                echo "nightly_backend_stdlib_tests.sh: retained artifact suite temporary directory: $suite_tmp" >&2
            fi
            rm -f -- "$log"
        }
        trap cleanup_log EXIT
        if [[ "$group" == artifact ]]; then
            # Do not remove a directory while an interrupted suite may still
            # have children using it. Preserve the path for diagnosis.
            trap 'exit 130' INT
            trap 'exit 143' TERM
        fi
        failed=0
        {
            echo "## Backend tests that build a stdlib: $group"
            echo
            echo "| Suite | Result |"
            echo "| --- | --- |"
        } >> "$summary"
        while IFS=$'\t' read -r suite names; do
            filter="^CompilerBackendTests\\.$suite/"
            [[ -n "$names" ]] && filter="$filter($names)\\("
            echo "nightly_backend_stdlib_tests.sh: running $suite"
            status=0
            test_command=(bash "${SWIFT_TEST_SCRIPT:-$script_dir/swift_test.sh}" --skip-build --no-parallel
                --filter "$filter" "$@")
            if [[ "$group" == artifact ]]; then
                # The shared fresh stdlib is process-local. Keep all of this
                # suite's temporary files under an owned, private directory.
                suite_tmp="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-backend-artifact.XXXXXX")"
                test_command=(env "TMPDIR=$suite_tmp" "KSWIFTK_TEST_ARTIFACT_TMPDIR=$suite_tmp" "${test_command[@]}")
            fi
            "${test_command[@]}" < /dev/null 2>&1 | tee "$log" || status=$?
            result=passed
            if [[ $status -ne 0 ]]; then
                result="failed (exit $status)"
                failed=1
            elif grep -q 'Test run with 0 tests' "$log"; then
                result="matched no test"
                failed=1
            elif [[ -n "$suite_tmp" ]] &&
                 ! grep -Eq 'Test run with [1-9][0-9]* tests? in [1-9][0-9]* suites? passed' "$log"; then
                result="unconfirmed test selection"
                failed=1
            fi
            if [[ -n "$suite_tmp" ]]; then
                if [[ "$result" == passed ]]; then
                    if rm -rf -- "$suite_tmp"; then
                        suite_tmp=""
                    else
                        result="failed (temporary cleanup)"
                        failed=1
                    fi
                fi
                if [[ -n "$suite_tmp" ]]; then
                    echo "nightly_backend_stdlib_tests.sh: retained artifact suite temporary directory: $suite_tmp" >&2
                    suite_tmp=""
                fi
            fi
            echo "| $suite | $result |" >> "$summary"
        done < <(suites | awk -F '\t' "$select")
        exit "$failed"
        ;;
    *)
        echo "usage: nightly_backend_stdlib_tests.sh exclude-patterns | run <group> [flags...]" >&2
        exit 2
        ;;
esac
