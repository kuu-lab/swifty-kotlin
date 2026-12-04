#!/bin/sh
set -eu
run_lean_check '^CompilerCoreSemaTests\.JavaPlatformNullReturnAdjustmentTests/' "$@"
