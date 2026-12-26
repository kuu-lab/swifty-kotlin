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
echo 'test_all regression runner: PASS'
