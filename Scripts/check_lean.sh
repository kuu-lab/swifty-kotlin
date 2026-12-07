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

run_lean_check() {
    local filter="$1"
    shift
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

run_lean_oracle_check() (
    local formal_test=$1 oracle_variable=$2 filter=$3
    local output="$work_dir/${formal_test%.lean}.json"
    shift 3
    if [[ ! -f "$output" && "$dry_run" != "1" ]]; then
        local tmp_output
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

if [[ "$dry_run" == "1" ]]; then
    lake_bin="lake"
else
    lean_prefix=$(cd Sources/LeanParser && "$lean_bin" --print-prefix)
    lake_bin="$lean_prefix/bin/lake"
    oracle_modules=()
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
fi

# Discovery pass: source every registration with the recording helpers above.
# Each file still runs in its own subshell so top-level state cannot leak
# between registrations, exactly as the serial runner did.
for registration in "${registrations[@]}"; do
    (
        current_check_name="$(basename "$registration" .sh)"
        source "$registration" "$@"
    )
done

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
done < "$manifest"

if [[ "$dry_run" == "1" ]]; then
    for group_key in ${group_order[@]+"${group_order[@]}"}; do
        printf 'group checks=[%s]\n  module=%s env=[%s] extra=[%s]\n  filter=%s\n' \
            "${group_names[$group_key]}" "${group_module[$group_key]}" \
            "${group_env[$group_key]}" "${group_extra[$group_key]}" \
            "${group_filter[$group_key]}"
    done
    exit 0
fi

# swiftbuild creates per-test-target products, so groups need an explicit
# product selection; mirror swift_test.sh's own build-system detection.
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

for group_key in ${group_order[@]+"${group_order[@]}"}; do
    echo "check_lean: ${group_names[$group_key]}" >&2
    if (
        if [[ -n "${group_env[$group_key]}" ]]; then
            IFS=$'\x1f' read -ra env_pairs <<< "${group_env[$group_key]}"
            for env_pair in "${env_pairs[@]}"; do
                export "${env_pair%%=*}=${env_pair#*=}"
            done
        fi
        extra_args=()
        if [[ -n "${group_extra[$group_key]}" ]]; then
            IFS=$'\x1f' read -ra extra_args <<< "${group_extra[$group_key]}"
        fi
        if (( use_swiftbuild_product )) \
            && [[ "${group_module[$group_key]}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]; then
            export SWIFT_TEST_PRODUCT="${group_module[$group_key]}"
        fi
        bash Scripts/swift_test.sh "${extra_args[@]+"${extra_args[@]}"}" \
            --filter "${group_filter[$group_key]}"
    ); then
        echo "check_lean: PASS ${group_names[$group_key]}" >&2
    else
        group_status=$?
        echo "check_lean: FAIL ${group_names[$group_key]}" >&2
        exit "$group_status"
    fi
done
