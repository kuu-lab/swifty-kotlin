#!/usr/bin/env bash
# Run every Scripts/test_*.sh regression test (except this file) and summarize.
# A new test_*.sh is picked up automatically, so it cannot be left out of CI.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
SELF="$(basename "${BASH_SOURCE[0]:-$0}")"
script_jobs="${KSWIFTK_SCRIPT_TEST_JOBS:-1}"
if ! [[ "$script_jobs" =~ ^[1-9][0-9]?$ ]]; then
  echo "KSWIFTK_SCRIPT_TEST_JOBS must be an integer from 1 to 99" >&2
  exit 2
fi

passed=0
failed=()
record_result() {
  if [[ "$2" == 0 ]]; then
    passed=$((passed + 1))
  else
    failed+=("$1")
  fi
}

if ((script_jobs == 1)); then
  # Keep streaming diagnostics and the existing execution order by default.
  for test_script in "$SCRIPT_DIR"/test_*.sh; do
    name="$(basename "$test_script")"
    [[ "$name" != "$SELF" ]] || continue
    echo "=== $name"
    bash "$test_script"
    record_result "$name" "$?"
  done
else
  # Run bounded batches; collect output in discovery order even when a later
  # script finishes first. Each regression test must own its scratch space.
  scratch="$(mktemp -d)" || exit 1
  trap 'rm -rf -- "$scratch"' EXIT
  pids=()
  names=()
  logs=()
  drain_batch() {
    local i status
    for ((i = 0; i < ${#names[@]}; i++)); do
      if wait "${pids[$i]}"; then status=0; else status=$?; fi
      echo "=== ${names[$i]}"
      cat "${logs[$i]}"
      record_result "${names[$i]}" "$status"
    done
    pids=()
    names=()
    logs=()
  }

  for test_script in "$SCRIPT_DIR"/test_*.sh; do
    name="$(basename "$test_script")"
    [[ "$name" != "$SELF" ]] || continue
    log="$scratch/$name.log"
    bash "$test_script" >"$log" 2>&1 &
    pids+=("$!")
    names+=("$name")
    logs+=("$log")
    if ((${#names[@]} == script_jobs)); then
      drain_batch
    fi
  done
  if ((${#names[@]})); then
    drain_batch
  fi
fi

echo
echo "Summary: passed=$passed failed=${#failed[@]}"
if ((${#failed[@]} > 0)); then
  printf 'FAILED: %s\n' "${failed[@]}" >&2
  exit 1
fi
