#!/bin/sh
set -eu
run_lean_integration_check '^CompilerCoreSemaTests\.JavaPlatformNullReturnAdjustmentTests/' "$@"
