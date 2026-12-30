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
        trap 'rm -f "$log"' EXIT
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
            bash "${SWIFT_TEST_SCRIPT:-$script_dir/swift_test.sh}" --skip-build --no-parallel \
                --filter "$filter" "$@" < /dev/null 2>&1 | tee "$log" || status=$?
            result=passed
            if [[ $status -ne 0 ]]; then
                result="failed (exit $status)"
                failed=1
            elif grep -q 'Test run with 0 tests' "$log"; then
                result="matched no test"
                failed=1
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
