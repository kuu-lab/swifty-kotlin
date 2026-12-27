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
    # A link to this runner is also self, even under another test name.
    if [[ "$name" == "$SELF" || "$test_script" -ef "$SCRIPT_DIR/$SELF" ]]; then
      continue
    fi
    echo "=== $name"
    # Do not open a FIFO/device as Bash source or silently omit a test.
    # Symlinks to ordinary regular scripts retain the existing behavior.
    if [[ ! -f "$test_script" ]]; then
      echo "test_all.sh: not a regular test script" >&2
      record_result "$name" 1
      continue
    fi
    bash "$test_script"
    record_result "$name" "$?"
  done
else
  # Refill a free worker immediately; waiting for a whole batch leaves idle
  # workers when one script is slow. Keep logs and results in discovery order.
  exec python3 - "$script_jobs" "$SCRIPT_DIR/$SELF" "$SCRIPT_DIR"/test_*.sh <<'PYPOOL'
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from tempfile import TemporaryDirectory
import shutil
import subprocess
import sys

jobs, own_path, *paths = sys.argv[1:]
own = Path(own_path)

def is_other_script(path):
    if path.name == own.name:
        return False
    try:
        return not path.samefile(own)
    except OSError:
        # Keep vanished/broken paths for the normal per-test failure logic.
        return True

scripts = [path for path in map(Path, paths) if is_other_script(path)]
failed = []
with TemporaryDirectory() as scratch:
    def run(script):
        log = Path(scratch) / (script.name + ".log")
        with log.open("wb") as output:
            # Match the serial branch: a discovered special script is a
            # failed test, not a skipped test or an unbounded Bash read.
            try:
                regular = script.is_file()
            except OSError:
                regular = False
            if not regular:
                output.write(b"test_all.sh: not a regular test script\n")
                return script.name, 1, log
            try:
                status = subprocess.run(
                    ["bash", str(script)], stdout=output, stderr=subprocess.STDOUT
                ).returncode
            except OSError as error:
                output.write(f"could not launch test script: {error}\n".encode())
                status = 1
        return script.name, status, log

    with ThreadPoolExecutor(max_workers=int(jobs)) as workers:
        for name, status, log in workers.map(run, scripts):
            print(f"=== {name}", flush=True)
            with log.open("rb") as stream:
                shutil.copyfileobj(stream, sys.stdout.buffer)
                sys.stdout.buffer.flush()
            if status:
                failed.append(name)

print(f"\nSummary: passed={len(scripts) - len(failed)} failed={len(failed)}", flush=True)
for name in failed:
    print(f"FAILED: {name}", file=sys.stderr)
sys.exit(bool(failed))
PYPOOL
fi

echo
echo "Summary: passed=$passed failed=${#failed[@]}"
if ((${#failed[@]} > 0)); then
  printf 'FAILED: %s\n' "${failed[@]}" >&2
  exit 1
fi
