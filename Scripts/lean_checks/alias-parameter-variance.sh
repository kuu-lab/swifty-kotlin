#!/bin/sh
set -eu
# Only typeAliasVariance exercises the Lean alias-parameter traversal; the
# rest of the suite forces a shared stdlib artifact build without covering it.
run_lean_check '^CompilerCoreSemaTests\.VarianceCheckTests/typeAliasVariance' "$@"
