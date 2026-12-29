#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
cp "$scripts/test_all.sh" "$scratch/"
export TEST_ALL_SCRATCH="$scratch"

cat > "$scratch/test_01_slow.sh" <<'STUB'
#!/usr/bin/env bash
if [[ "${KSWIFTK_SCRIPT_TEST_JOBS:-1}" == 2 ]]; then
  # The later script must have started while this one is active.
  for ((i=0; i<100; i++)); do
    [[ ! -e "$TEST_ALL_SCRATCH/started" ]] || break
    sleep .05
  done
  [[ -e "$TEST_ALL_SCRATCH/started" ]] || exit 8
fi
echo first-output
exit 0
STUB

cat > "$scratch/test_02_fast.sh" <<'STUB'
#!/usr/bin/env bash
touch "$TEST_ALL_SCRATCH/started"
echo second-output
echo second-stderr >&2
exit 7
STUB

cat > "$scratch/test_03_after_failure.sh" <<'STUB'
#!/usr/bin/env bash
echo third-output
exit 0
STUB

check_run() {
  local mode="$1" status=0
  rm -f "$scratch/started"
  KSWIFTK_SCRIPT_TEST_JOBS="$mode" bash "$scratch/test_all.sh" >"$scratch/output" 2>&1 || status=$?
  [[ "$status" == 1 ]]
  diff -u "$scratch/expected" "$scratch/output"
}

cat > "$scratch/expected" <<'OUT'
=== test_01_slow.sh
first-output
=== test_02_fast.sh
second-output
second-stderr
=== test_03_after_failure.sh
third-output

Summary: passed=2 failed=1
FAILED: test_02_fast.sh
OUT
check_run 1
check_run 2

# A passing batch reports success, and invalid worker counts fail before
# launching a test script (the marker is absent).
sed 's/exit 7/exit 0/' "$scratch/test_02_fast.sh" >"$scratch/replace"
mv "$scratch/replace" "$scratch/test_02_fast.sh"
KSWIFTK_SCRIPT_TEST_JOBS=2 bash "$scratch/test_all.sh" >"$scratch/output" 2>&1
grep -qx 'Summary: passed=3 failed=0' "$scratch/output"
for invalid in 0 -1 08 2x 100; do
  rm -f "$scratch/started"
  status=0
  KSWIFTK_SCRIPT_TEST_JOBS="$invalid" bash "$scratch/test_all.sh" >"$scratch/output" 2>&1 || status=$?
  [[ "$status" == 2 && ! -e "$scratch/started" ]]
done
# A free slot must be refilled even when the earlier test is still running.
# The third fixture signals the first; a fixed batch cannot satisfy this.
cat > "$scratch/test_01_slow.sh" <<'STUB'
#!/usr/bin/env bash
for ((i=0; i<60; i++)); do
  [[ ! -e "$TEST_ALL_SCRATCH/third-started" ]] || break
  sleep .05
done
[[ -e "$TEST_ALL_SCRATCH/third-started" ]] || exit 9
echo first-output
STUB
cat > "$scratch/test_03_after_failure.sh" <<'STUB'
#!/usr/bin/env bash
touch "$TEST_ALL_SCRATCH/third-started"
echo third-output
STUB
rm -f "$scratch/third-started"
status=0
KSWIFTK_SCRIPT_TEST_JOBS=2 bash "$scratch/test_all.sh" >"$scratch/output" 2>&1 || status=$?
if [[ "$status" != 0 ]]; then
  cat "$scratch/output" >&2
  echo 'FAIL: idle worker was not refilled' >&2
  exit 1
fi
grep -qx 'Summary: passed=3 failed=0' "$scratch/output"
grep '^=== ' "$scratch/output" > "$scratch/order"
printf '%s\n' '=== test_01_slow.sh' '=== test_02_fast.sh' '=== test_03_after_failure.sh' >"$scratch/expected-order"
cmp "$scratch/order" "$scratch/expected-order"
# A discovered special script is a failed test, not a skipped test or
# an unbounded Bash read. The other scripts must still run in either mode.
python3 - "$scripts" <<'PYFILES'
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    shutil.copy(Path(sys.argv[1]) / "test_all.sh", root)
    (root / "test_01_good.sh").write_text("echo first-output\n")
    (root / "good-target").write_text("echo linked-output\n")
    (root / "test_02_link.sh").symlink_to(root / "good-target")
    (root / "test_04_failure.sh").write_text("echo ordinary-failure >&2\nexit 7\n")
    (root / "test_06_after.sh").write_text("echo after-output\n")
    fifo = root / "fifo-target"
    os.mkfifo(fifo)

    def run(jobs):
        with subprocess.Popen(["bash", str(root / "test_all.sh")],
                              env={**os.environ, "KSWIFTK_SCRIPT_TEST_JOBS": str(jobs),
                                   "LC_ALL": "C"},
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, start_new_session=True) as child:
            try:
                output, _ = child.communicate(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(child.pid, signal.SIGKILL)
                child.communicate()
                raise AssertionError("test_all blocked reading a special script") from None
            return child.returncode, output

    bad = root / "test_03_invalid.sh"
    second_bad = root / "test_05_bad.sh"
    for kind in ("fifo", "symlink-fifo", "broken-symlink", "directory"):
        if kind == "fifo":
            os.mkfifo(bad)
        elif kind == "symlink-fifo":
            bad.symlink_to(fifo)
        elif kind == "broken-symlink":
            bad.symlink_to(root / "missing")
        else:
            bad.mkdir()
        second_bad.symlink_to(root / "missing2")
        expected = (
            "=== test_01_good.sh\nfirst-output\n"
            "=== test_02_link.sh\nlinked-output\n"
            "=== test_03_invalid.sh\ntest_all.sh: not a regular test script\n"
            "=== test_04_failure.sh\nordinary-failure\n"
            "=== test_05_bad.sh\ntest_all.sh: not a regular test script\n"
            "=== test_06_after.sh\nafter-output\n"
            "\nSummary: passed=3 failed=3\n"
            "FAILED: test_03_invalid.sh\nFAILED: test_04_failure.sh\nFAILED: test_05_bad.sh\n"
        )
        for jobs in (1, 2):
            status, output = run(jobs)
            assert (status, output) == (1, expected), (kind, jobs, status, output)
        second_bad.unlink()
        if kind == "directory":
            bad.rmdir()
        else:
            bad.unlink()
PYFILES
# Self aliases must not recursively invoke the harness. A Bash startup
# depth guard makes the old failure finite even in parallel mode.
python3 - "$scripts" <<'PYSELF'
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    own = root / "test_all.sh"
    shutil.copy(Path(sys.argv[1]) / "test_all.sh", own)
    alias = root / "test_self_alias.sh"
    alias.symlink_to(own)
    (root / "test_01_good.sh").write_text("echo first-output\n")
    (root / "good-target").write_text("echo linked-output\n")
    (root / "test_02_link.sh").symlink_to(root / "good-target")
    guard = root / "depth-guard"
    trace = root / "trace"
    guard.write_text(
        'export RECURSION_DEPTH=$((${RECURSION_DEPTH:-0}+1))\n'
        'printf "%s:%s\\n" "$RECURSION_DEPTH" "$0" >> "$TRACE"\n'
        'if ((RECURSION_DEPTH > 3)); then exit 23; fi\n'
    )
    expected = ("=== test_01_good.sh\nfirst-output\n"
                "=== test_02_link.sh\nlinked-output\n"
                "\nSummary: passed=2 failed=0\n")
    for entry in (own, alias):
        for jobs in (1, 2):
            trace.write_text("")
            with subprocess.Popen(
                ["bash", str(entry)],
                env={**os.environ, "BASH_ENV": str(guard), "TRACE": str(trace),
                     "RECURSION_DEPTH": "0", "KSWIFTK_SCRIPT_TEST_JOBS": str(jobs), "LC_ALL": "C"},
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                text=True, start_new_session=True,
            ) as child:
                try:
                    output, _ = child.communicate(timeout=10)
                except subprocess.TimeoutExpired:
                    os.killpg(child.pid, signal.SIGKILL)
                    child.communicate()
                    raise AssertionError("runner self alias blocked") from None
            events = trace.read_text().splitlines()
            assert (child.returncode, output) == (0, expected), (jobs, entry, output, events)
            assert len(events) == 3 and events[0] == "1:" + str(entry), events
            assert set(events[1:]) == {
                "2:" + str(root / "test_01_good.sh"), "2:" + str(root / "test_02_link.sh")
            }, events
print("PASS only the runner's own identity is excluded in both modes and alias entry")
PYSELF
echo 'test_all regression runner: PASS'
