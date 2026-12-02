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

build_parser=true
for argument in "$@"; do
    if [[ "$argument" == --skip-build ]]; then
        build_parser=false
    fi
done
if [[ "$build_parser" == true ]]; then
    LEAN="$lean_bin" bash Scripts/build_lean.sh
fi

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-lean-tests.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT

run_lean_check() {
    local filter=$1
    shift
    bash Scripts/swift_test.sh "$@" --no-parallel --filter "$filter"
}

run_lean_oracle_check() (
    local formal_test=$1 oracle_variable=$2 filter=$3
    local output="$work_dir/${formal_test%.lean}.json"
    shift 3
    if [[ ! -f "$output" ]]; then
        (
            cd Sources/LeanParser
            "$lake_bin" env "$lean_bin" --run "../../Tests/Formal/$formal_test" > "$output"
        )
    fi
    export "$oracle_variable=$output"
    run_lean_check "$filter" "$@"
)

lean_prefix=$(cd Sources/LeanParser && "$lean_bin" --print-prefix)
lake_bin="$lean_prefix/bin/lake"
(
    cd Sources/LeanParser
    "$lake_bin" build
)
<<<<<<< HEAD
<<<<<<< HEAD

for registration in "${registrations[@]}"; do
    (source "$registration" "$@")
done
||||||| c663812acc
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.TypeArgumentsLeanParityTests/'
KSWIFTK_FUNCTION_PARAMETER_BOUNDARIES_ORACLE="$function_parameters_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.FunctionParameterBoundariesLeanParityTests/'
KSWIFTK_PENDING_INFIX_ORACLE="$pending_infix_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.PendingInfixOperatorLeanTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.LexerIdentifierLeanParityTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreTests\.MavenVersionLeanParityTests/'
=======
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.TypeArgumentsLeanParityTests/'
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.BlockDispatchLeanParityTests/'
KSWIFTK_FUNCTION_PARAMETER_BOUNDARIES_ORACLE="$function_parameters_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.FunctionParameterBoundariesLeanParityTests/'
KSWIFTK_PENDING_INFIX_ORACLE="$pending_infix_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.PendingInfixOperatorLeanTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.LexerIdentifierLeanParityTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreTests\.MavenVersionLeanParityTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.LexerTriviaLeanParityTests/'
>>>>>>> origin/master
||||||| 4b374ecd1e
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.TypeArgumentsLeanParityTests/'
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.BlockDispatchLeanParityTests/'
KSWIFTK_FUNCTION_PARAMETER_BOUNDARIES_ORACLE="$function_parameters_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.FunctionParameterBoundariesLeanParityTests/'
KSWIFTK_PENDING_INFIX_ORACLE="$pending_infix_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.PendingInfixOperatorLeanTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.LexerIdentifierLeanParityTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreTests\.MavenVersionLeanParityTests/'
bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.LexerTriviaLeanParityTests/'
=======

for registration in "${registrations[@]}"; do
    (source "$registration" "$@")
done
>>>>>>> origin/master
