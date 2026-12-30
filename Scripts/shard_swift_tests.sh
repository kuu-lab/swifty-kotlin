#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "$SCRIPT_DIR/lib/common.sh"

usage() {
    cat <<'USAGE'
Usage:
  shard_swift_tests.sh --mode dynamic --list-filter <regex> \
      [--list-exclude <regex>] \
      [--target-prefix <SwiftPM-test-product>] [--require-matches] \
      [--continue-on-failure] --shard-index N --shard-count N [-- swift_test.sh-args...]

  shard_swift_tests.sh --mode static --tests-dir <path> --target-prefix <Module> \
      [--exclude-subdirectory <name>] [--require-matches] \
      --shard-index N --shard-count N [-- swift_test.sh-args...]

Splits a full-swift-tests matrix entry into --shard-count interleaved shards
and runs Scripts/swift_test.sh with a --filter that selects only this
shard's share, so multiple CI jobs can split one slow test target.

Modes:
  dynamic   Lists concrete test identifiers via `swift test list --skip-build`
            (requires the target to already be built), filters the documented
            specifier list, and shards at the individual-test level. Supports
            both XCTest and Swift Testing identifiers.

  static    Extracts test suite type names by scanning test sources under
            --tests-dir for XCTestCase classes and Swift Testing @Suite
            declarations, estimates each suite's test weight from source
            declarations, and greedily balances the weighted suites across
            shards. Each shard's --filter selects
            `^<prefix>\.(Type1|Type2|...)(/|$)`. If extraction finds no
            candidates at all, the last shard falls back to running the full
            target prefix so a misconfigured path does not silently skip the
            entire target.

Options:
  --mode <dynamic|static>   Sharding mode (required)
  --list-filter <regex>     (dynamic) regex applied locally to `swift test list`
  --list-exclude <regex>    (dynamic) optional regex removed from the matched
                             test list before sharding
  --tests-dir <path>        (static) directory to grep test sources from
  --exclude-subdirectory <name>  (static) prune one direct subdirectory of --tests-dir
  --target-prefix <name>    (static) module prefix for the --filter regex;
                             (dynamic) optional swiftbuild test product
  --shard-index <n>         0-based shard index (default: 0)
  --shard-count <n>         Total shard count (default: 1 = no CI-level
                             sharding; the full matched set still runs
                             through this shard, chunked into --filter
                             batches to stay under exec() argument limits)
  --require-matches         fail if this shard selects no tests or suites
  --continue-on-failure     Run all chunks after ordinary failures; retain first nonzero exit
  -h, --help                Show this help

Remaining args (after `--`, or any unrecognized args) are forwarded to
Scripts/swift_test.sh, e.g. -Xswiftc flags. --skip-build is always added.
USAGE
}

mode=""
list_filter=""
list_exclude=""
list_exclude_file=""
tests_dir=""
exclude_subdirectory=""
target_prefix=""
shard_index=0
shard_count=1
require_matches=0
continue_on_failure=0
declare -a passthrough=()

while [[ $# -gt 0 ]]; do
    case "$1" in
        --mode)
            mode="$2"; shift 2 ;;
        --list-filter)
            list_filter="$2"; shift 2 ;;
        --list-exclude)
            list_exclude="$2"; shift 2 ;;
        --list-exclude-file)
            list_exclude_file="$2"; shift 2 ;;
        --tests-dir)
            tests_dir="$2"; shift 2 ;;
        --exclude-subdirectory)
            exclude_subdirectory="$2"; shift 2 ;;
        --target-prefix)
            target_prefix="$2"; shift 2 ;;
        --shard-index)
            shard_index="$2"; shift 2 ;;
        --shard-count)
            shard_count="$2"; shift 2 ;;
        --require-matches)
            require_matches=1; shift ;;
        --continue-on-failure)
            continue_on_failure=1; shift ;;
        -h|--help)
            usage; exit 0 ;;
        --)
            shift
            passthrough+=("$@")
            break ;;
        *)
            passthrough+=("$1"); shift ;;
    esac
done

run_swift_test() {
    # swiftbuild creates per-test-target products; `swift test` needs to know
    # which product to load. The target_prefix is the product name.
    if (( use_swiftbuild_product )); then
        SWIFT_TEST_PRODUCT="$target_prefix" bash "$SCRIPT_DIR/swift_test.sh" --skip-build "$@" "${passthrough[@]}"
    else
        bash "$SCRIPT_DIR/swift_test.sh" --skip-build "$@" "${passthrough[@]}"
    fi
}

run_filter_chunks() {
    local total=$#
    local chunk=1
    local pattern
    local chunk_status=0 first_failure=0

    for pattern in "$@"; do
        # SwiftPM 6.2 does not reliably combine repeated --filter flags,
        # so each chunk must run as its own swift test invocation.
        echo "shard_swift_tests.sh: running filter chunk ${chunk}/${total}." >&2
        chunk_status=0
        run_swift_test --filter "$pattern" || chunk_status=$?
        if (( chunk_status != 0 )); then
            # Respect ordinary callers' fail-fast behavior and job
            # cancellation (SIGINT, SIGTERM). A nightly shard should otherwise
            # finish every disjoint chunk, even after one is killed by another
            # signal, and still report the first failure.
            if (( ! continue_on_failure || chunk_status == 130 || chunk_status == 143 )); then
                return "$chunk_status"
            fi
            if (( first_failure == 0 )); then
                first_failure=$chunk_status
            fi
        fi
        chunk=$(( chunk + 1 ))
    done

    return "$first_failure"
}

# Select the zero-based index of each interleaved group of test IDs.
shard_interleave() {
    awk -v idx="$1" -v cnt="$2" '(NR - 1) % cnt == idx'
}

# Keep per-argument lengths below exec() limits by bounding each alternation.
chunk_alternations() {
    awk -v size="$1" -v byte_limit="${2:-0}" '
        byte_limit {
            line_bytes = length($0)
            if (line_bytes > byte_limit) {
                print "shard_swift_tests.sh: escaped test identifier exceeds filter byte budget." > "/dev/stderr"
                exit 1
            }
            if (len > 0 && bytes + 1 + line_bytes > byte_limit) {
                print buf; buf = ""; len = 0; bytes = 0
            }
            bytes += (len == 0 ? 0 : 1) + line_bytes
        }
        { buf = (len == 0) ? $0 : buf "|" $0; len++ }
        len >= size { print buf; buf = ""; len = 0; bytes = 0 }
        END { if (len > 0) print buf }
    '
}

# Appends a filter pattern for each alternation chunk read from stdin, wrapped as
# "${prefix}(chunk)${suffix}", into the caller-named array.
append_filter_chunks() {
    local prefix="$1" suffix="$2"
    local -n __out="$3"
    local chunk
    while IFS= read -r chunk; do
        __out+=("${prefix}(${chunk})${suffix}")
    done
}

case "$mode" in
    dynamic)
        if [[ -n "$exclude_subdirectory" ]]; then
            echo "shard_swift_tests.sh: --exclude-subdirectory requires --mode static." >&2
            exit 1
        fi
        [[ -n "$list_filter" ]] || { echo "shard_swift_tests.sh: --list-filter is required for --mode dynamic" >&2; exit 1; }
        ;;
    static)
        [[ -n "$tests_dir" && -n "$target_prefix" ]] || { echo "shard_swift_tests.sh: --tests-dir and --target-prefix are required for --mode static" >&2; exit 1; }
        tests_dir="${tests_dir%/}"
        if [[ -n "$exclude_subdirectory" ]]; then
            if [[ ! "$exclude_subdirectory" =~ ^[A-Za-z0-9_-]+$ || ! -d "$tests_dir/$exclude_subdirectory" ]]; then
                echo "shard_swift_tests.sh: expected direct subdirectory '$tests_dir/$exclude_subdirectory' to prune." >&2
                exit 1
            fi
        fi
        ;;
    *)
        echo "shard_swift_tests.sh: --mode must be 'dynamic' or 'static'" >&2
        exit 1
        ;;
esac

# Validate before discovery: awk and shell arithmetic must interpret the
# same decimal coordinates, and invalid shards must not become green no-ops.
# Fifteen decimal digits fit both signed shell arithmetic and exact awk numbers.
if [[ ! "$shard_count" =~ ^[1-9][0-9]*$ || ! "$shard_index" =~ ^(0|[1-9][0-9]*)$ ]] \
    || (( ${#shard_count} > 15 || ${#shard_index} > 15 )); then
    echo "shard_swift_tests.sh: shard count and index must be positive and nonnegative decimal integers, respectively (at most 15 digits)." >&2
    exit 1
fi
if (( shard_index >= shard_count )); then
    echo "shard_swift_tests.sh: shard index must be less than shard count." >&2
    exit 1
fi

# shard_count defaults to 1 (no CI-level sharding), but every mode below
# still lists tests and chunks the --filter regex. Dynamic mode uses
# shard_interleave over individual test identifiers; static mode uses a
# weighted greedy assignment over suite/class names. A lone shard therefore
# still runs all chunks in sequence. Skipping straight to a single raw
# --filter would reintroduce the "Argument list too long" exec() failure this
# chunking exists to avoid once a shard's matched-test set gets large
# (observed with RuntimeTests under --no-parallel: a serialized target invokes
# the whole matched list as one process argument, unlike --parallel which fans
# it out across workers).

# ---------------------------------------------------------------------------
# Enable swiftbuild's integrated compilation cache if requested.
kswiftk_setup_compile_cache_env

# Select the same build system used by build_swift_tests.sh.
build_system_arg=()
kswiftk_append_build_system_flag build_system_arg

# swiftbuild creates per-test-target products, so both `swift test list` and
# `swift test` need to be told which product to load.
use_swiftbuild_product=0
if [[ -n "${target_prefix:-}" && "${SWIFT_BUILD_SYSTEM:-}" == "swiftbuild" ]]; then
    use_swiftbuild_product=1
fi

list_product_arg=()
if (( use_swiftbuild_product )); then
    list_product_arg=(--test-product "$target_prefix")
fi

# Mode: dynamic — shard at the individual-test level via `swift test list`.
# ---------------------------------------------------------------------------
if [[ "$mode" == "dynamic" ]]; then
    fast_build_list_args=()
    kswiftk_append_fast_build_flags fast_build_list_args "$SCRIPT_DIR/.."
    echo "shard_swift_tests.sh: listing tests matching '$list_filter'..." >&2
    if [[ -n "$list_exclude" ]]; then
        echo "shard_swift_tests.sh: excluding tests matching '$list_exclude'." >&2
    fi
    # `swift test list` does not honor --filter on every SwiftPM version.
    # List everything and apply the requested shard prefix locally.
    test_list=""
    if ! test_list="$(
        swift test list --skip-build "${fast_build_list_args[@]}" "${list_product_arg[@]}" "${build_system_arg[@]}" \
            | SHARD_LIST_FILTER="$list_filter" SHARD_LIST_EXCLUDE="$list_exclude" awk \
                '$0 ~ ENVIRON["SHARD_LIST_FILTER"] && (ENVIRON["SHARD_LIST_EXCLUDE"] == "" || $0 !~ ENVIRON["SHARD_LIST_EXCLUDE"]) { print }' \
            | if [[ -n "$list_exclude_file" ]]; then grep -Evf "$list_exclude_file"; else cat; fi \
            | sort
    )"; then
        echo "shard_swift_tests.sh: test discovery failed." >&2
        exit 1
    fi

    declare -a all_tests=()
    if [[ -n "$test_list" ]]; then
        mapfile -t all_tests <<< "$test_list"
    fi

    total="${#all_tests[@]}"
    if (( total == 0 )); then
        if (( require_matches )); then
            echo "shard_swift_tests.sh: no tests matched required filter '$list_filter'." >&2
            exit 1
        fi
        echo "shard_swift_tests.sh: no tests matched '$list_filter'; nothing to run." >&2
        exit 0
    fi

    if (( require_matches )); then
        if ! duplicate_ids="$(printf '%s\n' "${all_tests[@]}" | uniq -d)"; then
            echo "shard_swift_tests.sh: could not check discovered test identifiers." >&2
            exit 1
        fi
        if [[ -n "$duplicate_ids" ]]; then
            echo "shard_swift_tests.sh: duplicate discovered test identifiers in required filter." >&2
            exit 1
        fi
    fi

    # Process substitution hides producer failures from mapfile and pipefail.
    if ! shard_list="$(printf '%s\n' "${all_tests[@]}" | shard_interleave "$shard_index" "$shard_count")"; then
        echo "shard_swift_tests.sh: could not select dynamic shard tests." >&2
        exit 1
    fi
    declare -a shard_tests=()
    if [[ -n "$shard_list" ]]; then
        mapfile -t shard_tests <<< "$shard_list"
    fi

    echo "shard_swift_tests.sh: shard $shard_index/$shard_count selects ${#shard_tests[@]} of $total tests." >&2

    if (( ${#shard_tests[@]} == 0 )); then
        if (( require_matches )); then
            echo "shard_swift_tests.sh: required shard $shard_index has no tests." >&2
            exit 1
        fi
        echo "shard_swift_tests.sh: shard $shard_index has no tests; skipping." >&2
        exit 0
    fi

    # Escape every regex metacharacter in the documented test specifier. Swift
    # Testing identifiers include parameter labels and parentheses, while
    # XCTest identifiers are usually limited to "Module.Class/method".
    #
    # A single --filter regex alternating every selected test can exceed
    # Linux's per-argument exec() limit (MAX_ARG_STRLEN, ~128KB) once a
    # shard selects a few thousand tests, which fails with "Argument list
    # too long" (observed with CompilerBackendTests: 9000+ tests total).
    # SwiftPM 6.2 does not reliably OR repeated --filter flags, so chunk the
    # alternation across multiple invocations instead of one huge argument.
    chunk_size=400
    # Limit the escaped argument by bytes as well as test count. Keep the
    # full regex (including the eight-byte wrapper and terminating NUL)
    # within 64 KiB, below Linux's 128 KiB minimum per-argument limit.
    chunk_byte_limit=$((64 * 1024 - 9))
    declare -a filter_args=()
    # Swift Testing may append a runtime case path after the identifier
    # printed by `swift test list`; XCTest ends at the listed identifier.
    if ! chunks="$(
        printf '%s\n' "${shard_tests[@]}" \
            | sed -e 's/[][\\.^$*+?(){}|]/\\&/g' \
            | LC_ALL=C chunk_alternations "$chunk_size" "$chunk_byte_limit"
    )" || [[ -z "$chunks" ]]; then
        echo "shard_swift_tests.sh: could not generate dynamic test filters." >&2
        exit 1
    fi
    append_filter_chunks "^" "(/|\$)" filter_args <<< "$chunks"

    echo "shard_swift_tests.sh: split into ${#filter_args[@]} --filter chunks of up to $chunk_size tests and 64 KiB per argument." >&2

    run_filter_chunks "${filter_args[@]}"
    exit $?
fi

# ---------------------------------------------------------------------------
# Mode: static — shard at the suite/class level via source grepping.
# ---------------------------------------------------------------------------
echo "shard_swift_tests.sh: extracting suite/class names from '$tests_dir'..." >&2
find_exclusion=()
if [[ -n "$exclude_subdirectory" ]]; then
    find_exclusion=(-path "$tests_dir/$exclude_subdirectory" -prune -o)
fi
declare -a all_type_records=()
if ! type_records="$(
    find "$tests_dir" "${find_exclusion[@]}" -name '*.swift' -print0 \
        | xargs -0 "$BASH" -c '
            program=$1
            shift
            # Never silently omit a discovered Swift source or open a
            # FIFO/device. Follow symlinks to regular files as before.
            for source in "$@"; do
                if [[ ! -f "$source" ]]; then
                    printf "shard_swift_tests.sh: not a regular Swift source: %s\n" "$source" >&2
                    exit 1
                fi
            done
            exec awk "$program" "$@"
        ' static-swift-discovery '
            function emit_decl(line, decl, parts, count) {
                # Both alternatives require one of these exact literals.
                if (!index(line, "struct") && !index(line, "class")) {
                    return ""
                }
                if (match(line, /(^|[[:space:]])((final|private|fileprivate|internal|public|open)[[:space:]]+)*(struct|class)[[:space:]]+[A-Za-z_][A-Za-z0-9_]*/)) {
                    decl = substr(line, RSTART, RLENGTH)
                    count = split(decl, parts, /[[:space:]]+/)
                    return parts[count]
                }
                return ""
            }

            function emit_extension(line, extension_decl) {
                if (!index(line, "extension")) {
                    return ""
                }
                if (match(line, /extension[[:space:]]+[A-Za-z_][A-Za-z0-9_]*/)) {
                    extension_decl = substr(line, RSTART, RLENGTH)
                    sub(/^extension[[:space:]]+/, "", extension_decl)
                    return extension_decl
                }
                return ""
            }

            function register_candidate(name) {
                if (name == "") {
                    return
                }
                candidates[name] = 1
                current_type = name
                pending_suite = 0
                pending_test = 0
            }

            function register_observed(name) {
                if (name != "") {
                    current_type = name
                    pending_test = 0
                }
            }

            FNR == 1 {
                current_type = ""
                pending_suite = 0
                pending_test = 0
            }

            {
                line = $0

                if (line ~ /@Suite/) {
                    suite_name = emit_decl(line)
                    if (suite_name != "") {
                        register_candidate(suite_name)
                        next
                    }
                    pending_suite = 1
                    next
                }

                suite_name = emit_decl(line)
                if (pending_suite && suite_name != "") {
                    register_candidate(suite_name)
                    next
                }

                if (index(line, "XCTestCase") && line ~ /(^|[[:space:]])((final|private|fileprivate|internal|public|open)[[:space:]]+)*class[[:space:]]+[A-Za-z_][A-Za-z0-9_]*[^{:]*:[^{]*XCTestCase/) {
                    register_candidate(suite_name)
                    next
                }

                extension_name = emit_extension(line)
                if (extension_name != "") {
                    register_observed(extension_name)
                    next
                }

                if (pending_suite && line !~ /^[[:space:]]*(@|\/\/|$)/) {
                    pending_suite = 0
                }

                if (current_type != "") {
                    if (line ~ /@Test([[:space:]]|\(|$)/) {
                        weights[current_type]++
                        pending_test = (line ~ /func[[:space:]]+test[A-Za-z0-9_]*/) ? 0 : 1
                    } else if (line ~ /func[[:space:]]+test[A-Za-z0-9_]*/) {
                        if (!pending_test) {
                            weights[current_type]++
                        }
                        pending_test = 0
                    } else if (pending_test && line !~ /^[[:space:]]*(@|\/\/|$)/) {
                        pending_test = 0
                    }
                }
            }

            END {
                # xargs can run multiple awk batches. Emit local weights
                # even for extension-only batches and mark actual suites.
                for (name in weights) {
                    printf "%s\t%d\t%d\n", name, weights[name], (name in candidates)
                }
                for (name in candidates) {
                    if (!(name in weights)) {
                        printf "%s\t0\t1\n", name
                    }
                }
            }
        ' \
        | awk -F '\t' '
            {
                weights[$1] += $2
                if ($3 == 1) candidates[$1] = 1
            }
            END {
                # Add the original one-unit floor once per suite, globally.
                for (name in candidates) {
                    printf "%s\t%d\n", name, weights[name] + 1
                }
            }
        ' \
        | sort -t $'\t' -k1,1
)"; then
    echo "shard_swift_tests.sh: static suite discovery failed." >&2
    exit 1
fi
if [[ -n "$type_records" ]]; then
    mapfile -t all_type_records <<< "$type_records"
fi

declare -A type_weights=()
total_weight=0
for record in "${all_type_records[@]}"; do
    IFS=$'\t' read -r type weight <<< "$record"
    type_weights["$type"]="$weight"
    total_weight=$(( total_weight + weight ))
done

total="${#all_type_records[@]}"
echo "shard_swift_tests.sh: found $total candidate suite/class names with estimated test weight $total_weight." >&2

declare -a own_types=()
if (( total > 0 )); then
    # Every suite has positive weight (the one-unit floor above). Until
    # each active shard has a suite, the lowest-index empty shard wins.
    # Shards beyond the number of suites therefore cannot receive any
    # work; keep their original indices but never allocate/scan their loads.
    active_shards="$shard_count"
    if (( active_shards > total )); then
        active_shards="$total"
    fi
    if ! assigned_types="$(
        printf '%s\n' "${all_type_records[@]}" \
            | sort -t $'\t' -k2,2nr -k1,1 \
            | awk -F '\t' -v requested_index="$shard_index" -v shard_total="$active_shards" '
                BEGIN {
                    for (i = 0; i < shard_total; i++) {
                        loads[i] = 0
                    }
                }
                {
                    target = 0
                    for (i = 1; i < shard_total; i++) {
                        if (loads[i] < loads[target]) {
                            target = i
                        }
                    }
                    loads[target] += $2
                    if (target == requested_index) {
                        print $1
                    }
                }
            ' \
            | sort
    )"; then
        echo "shard_swift_tests.sh: static suite assignment failed." >&2
        exit 1
    fi
    if [[ -n "$assigned_types" ]]; then
        mapfile -t own_types <<< "$assigned_types"
    fi
fi

own_weight=0
for type in "${own_types[@]}"; do
    own_weight=$(( own_weight + type_weights["$type"] ))
done

echo "shard_swift_tests.sh: shard $shard_index/$shard_count owns ${#own_types[@]} of $total suite/class names (estimated test weight $own_weight/$total_weight)." >&2

if (( require_matches && ${#own_types[@]} == 0 )); then
    echo "shard_swift_tests.sh: required static shard $shard_index has no suites." >&2
    exit 1
fi

catch_all=0
if (( shard_index == shard_count - 1 && total == 0 )); then
    catch_all=1
fi

if (( ${#own_types[@]} == 0 && ! catch_all )); then
    echo "shard_swift_tests.sh: shard $shard_index has no assigned suites and is not the catch-all shard; skipping." >&2
    exit 0
fi

declare -a filter_args=()
static_filter_prefix="^${target_prefix}\\."
static_filter_suffix="(/|\$)"
# Include the actual UTF-8 prefix and suffix, parentheses and terminating
# NUL in the same per-argument ceiling used by dynamic discovery.
static_prefix_bytes="$(LC_ALL=C; printf '%s' "${#static_filter_prefix}")"
static_suffix_bytes="$(LC_ALL=C; printf '%s' "${#static_filter_suffix}")"
if (( ${#own_types[@]} > 0 )); then
    # Serialized runs (--no-parallel) exec the whole matched test-identifier
    # list as a single process argument, so their suite chunks must stay far
    # below Linux MAX_ARG_STRLEN once expanded to concrete test IDs. Parallel
    # runs fan matched tests out across workers and only carry the suite-name
    # alternation inside the one --filter argument (~40 bytes per name), so a
    # much larger chunk keeps a shard in a single swift test invocation and
    # avoids draining worker parallelism at every serial chunk boundary.
    will_be_serial=false
    for passthrough_arg in "${passthrough[@]}"; do
        if [[ "$passthrough_arg" == "--no-parallel" ]]; then
            will_be_serial=true
            break
        fi
    done
    if [[ "$will_be_serial" == true ]]; then
        chunk_size=50
    else
        chunk_size=300
    fi
    chunk_byte_limit=$((64 * 1024 - static_prefix_bytes - static_suffix_bytes - 3))
    if (( chunk_byte_limit <= 0 )); then
        echo "shard_swift_tests.sh: static filter prefix exceeds filter byte budget." >&2
        exit 1
    fi
    if ! chunks="$(printf '%s\n' "${own_types[@]}" | LC_ALL=C chunk_alternations "$chunk_size" "$chunk_byte_limit")" || [[ -z "$chunks" ]]; then
        echo "shard_swift_tests.sh: could not generate static suite filters." >&2
        exit 1
    fi
    append_filter_chunks "$static_filter_prefix" "$static_filter_suffix" filter_args <<< "$chunks"

    echo "shard_swift_tests.sh: split suite/class filter into ${#filter_args[@]} chunks of up to $chunk_size names each." >&2
fi

if (( catch_all )); then
    # Extraction found nothing at all; fall back to running everything under
    # this prefix on the last shard so no test target is silently lost.
    if (( static_prefix_bytes + 1 > 64 * 1024 )); then
        echo "shard_swift_tests.sh: static catch-all filter exceeds filter byte budget." >&2
        exit 1
    fi
    filter_args+=("$static_filter_prefix")
fi

run_filter_chunks "${filter_args[@]}"
exit $?
