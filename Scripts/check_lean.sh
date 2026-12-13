#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

lean_bin=${LEAN:-lean}
case "$lean_bin" in
    /*) ;;
    */*) lean_bin="$PWD/$lean_bin" ;;
esac

cd "$(dirname "${BASH_SOURCE[0]}")/.."

registrations=(Scripts/lean_checks/*.sh)
if [[ ! -f "${registrations[0]}" ]]; then
    echo 'error: No Lean regression checks registered in Scripts/lean_checks/.' >&2
    exit 1
fi

dry_run="${LEANCHECK_DRY_RUN:-0}"
check_scope="${LEAN_CHECK_SCOPE:-all}"
case "$check_scope" in
    all|ffi|sema) ;;
    *)
        echo "error: LEAN_CHECK_SCOPE must be all, ffi, or sema (got: $check_scope)." >&2
        exit 2
        ;;
esac

shard_index="${LEAN_CHECK_SHARD_INDEX:-}"
shard_count="${LEAN_CHECK_SHARD_COUNT:-}"
shard_enabled=0
if [[ -n "$shard_index" || -n "$shard_count" ]]; then
    if [[ -z "$shard_index" || -z "$shard_count" ]]; then
        echo "error: LEAN_CHECK_SHARD_INDEX and LEAN_CHECK_SHARD_COUNT must both be set when sharding is enabled (got index='${shard_index}', count='${shard_count}')." >&2
        exit 2
    fi
    if ! [[ "$shard_count" =~ ^[1-9][0-9]*$ ]]; then
        echo "error: LEAN_CHECK_SHARD_COUNT must be an integer >= 1 (got: $shard_count)." >&2
        exit 2
    fi
    if ! [[ "$shard_index" =~ ^[1-9][0-9]*$ ]] || (( shard_index < 1 || shard_index > shard_count )); then
        echo "error: LEAN_CHECK_SHARD_INDEX must be an integer between 1 and $shard_count (got: $shard_index)." >&2
        exit 2
    fi
    shard_enabled=1
fi

build_parser=true
for argument in "$@"; do
    if [[ "$argument" == --skip-build ]]; then
        build_parser=false
    fi
done
if [[ "$build_parser" == true && "$dry_run" != "1" ]]; then
    LEAN="$lean_bin" bash Scripts/build_lean.sh
fi

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-lean-tests.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT

manifest="$work_dir/checks.tsv"
: > "$manifest"

# Candidates for per-check environment requirements: every exported variable
# (oracle outputs are exported under feature-specific names) plus KSWIFTK_*
# shell variables (behavioral flags such as KSWIFTK_KIR_VERIFY are prefix
# assignments, which never reach compgen -e). The ambient snapshot is taken
# before any registration is sourced so inherited values are not recorded as
# requirements; "_" is excluded because it changes on every command.
env_candidates() {
    { compgen -e; compgen -v KSWIFTK_; } | sort -u
}

declare -A ambient_env=()
while IFS= read -r var_name; do
    [[ "$var_name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && "$var_name" != "_" ]] || continue
    ambient_env["$var_name"]="${!var_name}"
done < <(env_candidates)

declare -A allowed_modules=()
filter_by_modules=0
if [[ -n "${LEAN_CHECK_MODULES:-}" ]]; then
    filter_by_modules=1
    IFS=',' read -ra __lean_check_module_list <<< "$LEAN_CHECK_MODULES"
    for __mod in "${__lean_check_module_list[@]}"; do
        __mod="${__mod#"${__mod%%[![:space:]]*}"}"
        __mod="${__mod%"${__mod##*[![:space:]]}"}"
        [[ -n "$__mod" ]] && allowed_modules["$__mod"]=1
    done
fi

filter_matches_selected_modules() {
    local filter="$1"
    (( filter_by_modules )) || return 0
    local module
    module="$(printf '%s' "$filter" | sed -n 's/^\^//; s/\\\..*//p')"
    if [[ -z "$module" ]]; then
        echo "error: Unable to determine test module from Lean check filter: $filter" >&2
        exit 1
    fi
    [[ -n "${allowed_modules[$module]+x}" ]]
}

ensure_oracle_modules_built() {
    [[ "$dry_run" == "1" ]] && return 0
    local stamp="$work_dir/.oracle-modules-built"
    [[ -f "$stamp" ]] && return 0
    if [[ "$build_parser" == false ]]; then
        LEAN="$lean_bin" bash Scripts/build_lean.sh --generate-enum-codes
    fi
    local lean_prefix lake_bin
    lean_prefix=$(cd Sources/LeanParser && "$lean_bin" --print-prefix)
    lake_bin="$lean_prefix/bin/lake"
    local oracle_modules=()
    if compgen -G 'Tests/Formal/*.lean' >/dev/null 2>&1; then
        while IFS= read -r module; do
            [[ -n "$module" ]] && oracle_modules+=("$module")
        done < <(awk '/^import ParserProofs[.]/{ print $2 }' Tests/Formal/*.lean | awk '!seen[$0]++')
    fi
    (
        cd Sources/LeanParser
        if (( ${#oracle_modules[@]} > 0 )); then
            "$lake_bin" build "${oracle_modules[@]}"
        else
            "$lake_bin" build
        fi
    )
    : > "$stamp"
}

record_lean_check() {
    local filter="$1"
    shift
    filter_matches_selected_modules "$filter" || return 0
    local check_name="${current_check_name:-unknown}"
    local module name value arg envsig="" extrasig=""
    module="$(printf '%s' "$filter" | sed -n 's/^\^//; s/\\\..*//p')"
    while IFS= read -r name; do
        [[ "$name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && "$name" != "_" ]] || continue
        value="${!name}"
        if [[ -z "${ambient_env[$name]+x}" || "${ambient_env[$name]-}" != "$value" ]]; then
            envsig+="${name}=${value}"$'\x1f'
        fi
    done < <(env_candidates)
    envsig="${envsig%$'\x1f'}"
    for arg in "$@"; do
        extrasig+="$arg"$'\x1f'
    done
    extrasig="${extrasig%$'\x1f'}"
    printf '%s\x1e%s\x1e%s\x1e%s\x1e%s\n' \
        "$check_name" "$module" "$envsig" "$extrasig" "$filter" >> "$manifest"
}

run_lean_check() {
    [[ "$check_scope" == all || "$check_scope" == ffi ]] || return 0
    record_lean_check "$@"
}

run_lean_integration_check() {
    [[ "$check_scope" == all || "$check_scope" == sema ]] || return 0
    record_lean_check "$@"
}

run_lean_oracle_check() (
    local formal_test=$1 oracle_variable=$2 filter=$3
    local output="$work_dir/${formal_test%.lean}.json"
    shift 3
    [[ "$check_scope" == all || "$check_scope" == ffi ]] || exit 0
    filter_matches_selected_modules "$filter" || exit 0
    if [[ ! -f "$output" && "$dry_run" != "1" ]]; then
        ensure_oracle_modules_built
        local lean_prefix lake_bin tmp_output
        lean_prefix=$(cd Sources/LeanParser && "$lean_bin" --print-prefix)
        lake_bin="$lean_prefix/bin/lake"
        tmp_output="$(mktemp "$work_dir/${formal_test%.lean}.XXXXXX")"
        (
            cd Sources/LeanParser
            "$lake_bin" env "$lean_bin" --run "../../Tests/Formal/$formal_test" > "$tmp_output"
        )
        mv "$tmp_output" "$output"
    fi
    export "$oracle_variable=$output"
    run_lean_check "$filter" "$@"
)

# Discovery pass: source every registration with the recording helpers above.
# Each file still runs in its own subshell so top-level state cannot leak
# between registrations, exactly as the serial runner did.
for registration in "${registrations[@]}"; do
    (
        current_check_name="$(basename "$registration" .sh)"
        source "$registration" "$@"
    )
done

# Deduplicate identical checks, sort deterministically by check_name and filter,
# and optionally slice by round-robin shard before grouping. Slicing must happen
# on individual checks before merged_filter grouping so a single-module target
# such as CompilerCoreSemaTests distributes evenly across shards.
dedup_manifest="$work_dir/checks-dedup.tsv"
: > "$dedup_manifest"
declare -A seen_checks=()
while IFS=$'\x1e' read -r check_name module envsig extrasig filter; do
    [[ -z "$filter" ]] && continue
    seen_key="$module"$'\x1e'"$envsig"$'\x1e'"$extrasig"$'\x1e'"$filter"
    [[ -z "${seen_checks[$seen_key]+x}" ]] || continue
    seen_checks[$seen_key]=1
    printf '%s\x1e%s\x1e%s\x1e%s\x1e%s\n' \
        "$check_name" "$module" "$envsig" "$extrasig" "$filter" >> "$dedup_manifest"
done < "$manifest"

sorted_manifest="$work_dir/checks-sorted.tsv"
LC_ALL=C sort -t $'\x1e' -k1,1 -k5,5 -k2,2 -k3,3 -k4,4 "$dedup_manifest" > "$sorted_manifest"

selected_manifest="$sorted_manifest"
if (( shard_enabled )); then
    selected_manifest="$work_dir/checks-shard.tsv"
    : > "$selected_manifest"
    row_index=0
    while IFS= read -r row; do
        [[ -z "$row" ]] && continue
        if (( (row_index % shard_count) + 1 == shard_index )); then
            printf '%s\n' "$row" >> "$selected_manifest"
        fi
        row_index=$((row_index + 1))
    done < "$sorted_manifest"
fi

# Group checks that share module, environment requirements, and forwarded
# arguments. `swift test` holds an exclusive lock on .build for its entire
# run, so separate invocations can never overlap; merging lets one SwiftPM
# startup cover many registrations. Filters are joined verbatim with `|`:
# each keeps its own `^` anchor inside the alternation, which is exactly the
# union the separate invocations used to compute.
declare -A group_filter=() group_names=() group_module=() group_env=() group_extra=()
group_order=()
while IFS=$'\x1e' read -r check_name module envsig extrasig filter; do
    [[ -z "$filter" ]] && continue
    group_key="$module"$'\x1e'"$envsig"$'\x1e'"$extrasig"
    if [[ -z "${group_names[$group_key]+x}" ]]; then
        group_order+=("$group_key")
        group_names[$group_key]="$check_name"
        group_module[$group_key]="$module"
        group_env[$group_key]="$envsig"
        group_extra[$group_key]="$extrasig"
        group_filter[$group_key]="$filter"
    else
        group_filter[$group_key]+="|$filter"
        group_names[$group_key]+=", $check_name"
    fi
done < "$selected_manifest"

# swiftbuild creates per-test-target products, so groups need an explicit
# product selection; mirror swift_test.sh's own build-system detection. The
# native build system uses the all-in-one PackageTests bundle instead, so its
# groups may also span test target modules.
build_system="${SWIFT_BUILD_SYSTEM:-}"
if [[ -z "$build_system" ]]; then
    default_build_system="$(swift test --help-hidden 2>/dev/null | grep -A1 -- '--build-system <build-system>' | tr '\n' ' ' || true)"
    if [[ "$default_build_system" == *'(default: swiftbuild)'* ]]; then
        build_system=swiftbuild
    fi
fi
use_swiftbuild_product=0
if [[ "$build_system" == "swiftbuild" ]]; then
    use_swiftbuild_product=1
fi

env_is_additive_oracle() {
    local envsig="$1" pair name
    local -a env_pairs=()
    [[ -z "$envsig" ]] && return 0
    IFS=$'\x1f' read -ra env_pairs <<< "$envsig"
    for pair in "${env_pairs[@]}"; do
        name="${pair%%=*}"
        [[ "$name" == *_ORACLE ]] || return 1
    done
    return 0
}

merge_envs() {
    local left="$1" right="$2"
    local -n merged_ref="$3"
    local envsig pair name value
    local -A values=()
    local -a order=() env_pairs=()

    for envsig in "$left" "$right"; do
        [[ -z "$envsig" ]] && continue
        IFS=$'\x1f' read -ra env_pairs <<< "$envsig"
        for pair in "${env_pairs[@]}"; do
            name="${pair%%=*}"
            value="${pair#*=}"
            if [[ -z "${values[$name]+x}" ]]; then
                values[$name]="$value"
                order+=("$name")
            elif [[ "${values[$name]}" != "$value" ]]; then
                return 1
            fi
        done
    done

    merged_ref=""
    for name in ${order[@]+"${order[@]}"}; do
        [[ -n "$merged_ref" ]] && merged_ref+=$'\x1f'
        merged_ref+="${name}=${values[$name]}"
    done
}

# Oracle variables are additive inputs: each one only enables the oracle-backed
# cases that read that variable, so disjoint oracle sets can be exported
# together. Behavioral flags (for example KSWIFTK_KIR_VERIFY) still require an
# exactly matching environment and remain isolated. In native builds the test
# module is not part of the compatibility key because one PackageTests bundle
# contains every test target.
declare -A merged_filter=() merged_names=() merged_module=() merged_env=() merged_extra=()
merged_order=()
for group_key in ${group_order[@]+"${group_order[@]}"}; do
    target_key=""
    combined_env=""
    for candidate_key in ${merged_order[@]+"${merged_order[@]}"}; do
        [[ "${merged_extra[$candidate_key]}" == "${group_extra[$group_key]}" ]] || continue
        if (( use_swiftbuild_product )) \
            && [[ "${merged_module[$candidate_key]}" != "${group_module[$group_key]}" ]]; then
            continue
        fi

        if [[ "${merged_env[$candidate_key]}" == "${group_env[$group_key]}" ]]; then
            target_key="$candidate_key"
            combined_env="${merged_env[$candidate_key]}"
            break
        fi
        if env_is_additive_oracle "${merged_env[$candidate_key]}" \
            && env_is_additive_oracle "${group_env[$group_key]}" \
            && merge_envs "${merged_env[$candidate_key]}" "${group_env[$group_key]}" combined_env; then
            target_key="$candidate_key"
            break
        fi
    done

    if [[ -n "$target_key" ]]; then
        merged_filter[$target_key]+="|${group_filter[$group_key]}"
        merged_names[$target_key]+=", ${group_names[$group_key]}"
        merged_env[$target_key]="$combined_env"
    else
        merged_order+=("$group_key")
        merged_names[$group_key]="${group_names[$group_key]}"
        merged_module[$group_key]="${group_module[$group_key]}"
        merged_env[$group_key]="${group_env[$group_key]}"
        merged_extra[$group_key]="${group_extra[$group_key]}"
        merged_filter[$group_key]="${group_filter[$group_key]}"
    fi
done

if [[ "$dry_run" == "1" ]]; then
    for group_key in ${merged_order[@]+"${merged_order[@]}"}; do
        printf 'group checks=[%s]\n  module=%s env=[%s] extra=[%s]\n  filter=%s\n' \
            "${merged_names[$group_key]}" "${merged_module[$group_key]}" \
            "${merged_env[$group_key]}" "${merged_extra[$group_key]}" \
            "${merged_filter[$group_key]}"
    done
    exit 0
fi

for group_key in ${merged_order[@]+"${merged_order[@]}"}; do
    echo "check_lean: ${merged_names[$group_key]}" >&2
    if (
        if [[ -n "${merged_env[$group_key]}" ]]; then
            IFS=$'\x1f' read -ra env_pairs <<< "${merged_env[$group_key]}"
            for env_pair in "${env_pairs[@]}"; do
                export "${env_pair%%=*}=${env_pair#*=}"
            done
        fi
        extra_args=()
        if [[ -n "${merged_extra[$group_key]}" ]]; then
            IFS=$'\x1f' read -ra extra_args <<< "${merged_extra[$group_key]}"
        fi
        if (( use_swiftbuild_product )) \
            && [[ "${merged_module[$group_key]}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
            export SWIFT_TEST_PRODUCT="${merged_module[$group_key]}"
        fi
        bash Scripts/swift_test.sh "${extra_args[@]+"${extra_args[@]}"}" \
            --filter "${merged_filter[$group_key]}"
    ); then
        echo "check_lean: PASS ${merged_names[$group_key]}" >&2
    else
        group_status=$?
        echo "check_lean: FAIL ${merged_names[$group_key]}" >&2
        exit "$group_status"
    fi
done
