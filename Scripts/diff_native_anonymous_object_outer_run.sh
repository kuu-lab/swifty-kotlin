#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 || ( "$1" != O0 && "$1" != O2 ) ]]; then
  echo "Usage: bash Scripts/diff_native_anonymous_object_outer_run.sh O0|O2" >&2
  exit 1
fi
if [[ -z "${DIFF_STDLIB_LIBRARY:-}" || ! -f "$DIFF_STDLIB_LIBRARY/manifest.json" ]]; then
  echo "Set DIFF_STDLIB_LIBRARY to the fresh Native stdlib built with KSWIFTC" >&2
  exit 1
fi
if ! command -v timeout >/dev/null && ! command -v gtimeout >/dev/null; then
  echo "Native source runs require timeout or gtimeout" >&2
  exit 1
fi

scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fixtures="$scripts/../Tests/SharedFixtures/Kotlin"
export DIFF_BACKEND=native DIFF_PARALLEL_NATIVE_COMPILE=0 DIFF_RUN_TIMEOUT=10
export DIFF_KSWIFTC_FLAGS="-$1 -m AnonymousObjectOuterRun --no-incremental"
compile_override="${DIFF_COMPILE_TIMEOUT:-}"
export DIFF_COMPILE_TIMEOUT="${compile_override:-900}"
if [[ ! "$DIFF_COMPILE_TIMEOUT" =~ ^[1-9][0-9]*$ ]]; then
  echo "DIFF_COMPILE_TIMEOUT must be a positive number of seconds" >&2
  exit 1
fi
unset DIFF_ORACLE_CACHE_DIR KSWIFTK_STDLIB_LIBRARY
for mode in artifact source; do
  export DIFF_NATIVE_STDLIB_MODE="$mode"
  if [[ "$mode" == source ]]; then
    unset DIFF_STDLIB_LIBRARY
    # Release builds including the stdlib took up to 917s at O0 and 2167s at O2.
    source_timeout=2100
    if [[ "$1" == O2 ]]; then source_timeout=4200; fi
    export DIFF_COMPILE_TIMEOUT="${compile_override:-$source_timeout}" DIFF_RUN_TIMEOUT=60
  fi
  for case_name in anonymous_object_outer_run anonymous_object_outer_run_controls; do
    echo "Native $mode $1 $case_name"
    DIFF_NATIVE_EXPECT_STDOUT="$fixtures/$case_name.expected" \
      bash "$scripts/diff_kotlinc.sh" "$fixtures/$case_name.kt"
  done
done
