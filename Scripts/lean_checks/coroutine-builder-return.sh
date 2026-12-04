#!/usr/bin/env bash
# shellcheck disable=SC2148
run_lean_check '^CompilerCoreSemaTests\.CoroutineLauncherFunctionValueTests/' "$@"
run_lean_check '^CompilerCoreSemaTests\.GenericSuspendNullableReturnInferenceTests/' "$@"
