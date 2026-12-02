#!/usr/bin/env bash
set -euo pipefail
unset CDPATH

lean_bin=${LEAN:-lean}
case "$lean_bin" in
    /*) ;;
    */*) lean_bin="$PWD/$lean_bin" ;;
esac

cd "$(dirname "${BASH_SOURCE[0]}")/.."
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
type_arguments_oracle="$work_dir/type-arguments.json"
type_parameter_oracle="$work_dir/type-parameter-declarations.json"
function_parameters_oracle="$work_dir/function-parameter-boundaries.json"
pending_infix_oracle="$work_dir/pending-infix.json"
(
    cd Sources/LeanParser
    lean_prefix=$("$lean_bin" --print-prefix)
    "$lean_prefix/bin/lake" build
    "$lean_prefix/bin/lake" env "$lean_bin" --run ../../Tests/Formal/TypeArguments.lean > "$type_arguments_oracle"
    "$lean_prefix/bin/lake" env "$lean_bin" --run ../../Tests/Formal/TypeParameterDeclarations.lean > "$type_parameter_oracle"
    "$lean_prefix/bin/lake" env "$lean_bin" --run ../../Tests/Formal/FunctionParameterBoundaries.lean > "$function_parameters_oracle"
    "$lean_prefix/bin/lake" env "$lean_bin" --run ../../Tests/Formal/PendingInfixOperators.lean > "$pending_infix_oracle"
)
KSWIFTK_TYPE_ARGUMENTS_ORACLE="$type_arguments_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.TypeArgumentsLeanParityTests/'
KSWIFTK_TYPE_PARAMETER_ORACLE="$type_parameter_oracle" \
    bash Scripts/swift_test.sh "$@" --no-parallel \
    --filter '^CompilerCoreFrontendTests\.TypeParameterDeclarationsLeanTests/'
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
