#!/bin/sh
set -eu
run_lean_check '^CompilerCoreSemaTests\.VarianceCheckTests/(aliasPositionsAtStructuralDepthLimit|aliasStarProjectionHasNoChildAtDepthLimit|aliasIntersectionCombinesReceiverAndResultPositions)' "$@"
run_lean_integration_check '^CompilerCoreSemaTests\.VarianceCheckTests/(typeAliasVariance)' "$@"
