#!/usr/bin/env bash
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts" "$tmp/Tests/CompilerCoreSemaTests/Fixtures" "$tmp/Tests/SharedFixtures"
cp "$script_dir/check_action_pins.py" "$tmp/Scripts/"
check() { python3 "$tmp/Scripts/check_action_pins.py"; }
tests="$tmp/Tests/CompilerCoreSemaTests"
touch "$tests/QualifiedCallsTests.swift" "$tests/Fixtures/KUU-1234.swift" "$tmp/Tests/SharedFixtures/KUU-5678.swift"
check
for name in CallableLeanMigrationTests.swift CallableLeanParityTests.swift 'KUU-1234+CallsTests.swift'; do
    touch "$tests/$name"
    if check >"$tmp/out" 2>&1; then
        echo "Retired migration/ticket test filename accepted: $name" >&2
        exit 1
    fi
    grep -F "$name" "$tmp/out"
    grep -F 'Use a feature or domain name for Swift tests' "$tmp/out"
    rm "$tests/$name"
done
check
# A hidden eligible subtree must never silently omit a retired test name.
mkdir -p "$tests/Hidden" "$tests/Fixtures/Hidden"
touch "$tests/Hidden/KUU-321.swift" "$tests/Fixtures/Hidden/KUU-654.swift"
python3 -B - "$tmp/Scripts" <<'PYTEST'
import errno
import io
import os
import subprocess
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_action_pins as guard

hidden = guard.ROOT / "Tests/CompilerCoreSemaTests/Hidden"
excluded = guard.ROOT / "Tests/CompilerCoreSemaTests/Fixtures"
assert any("KUU-321.swift" in line for line in guard.check_swift_test_names())
real_scandir = os.scandir
seen = []
def scan(path):
    path = Path(path)
    seen.append(path)
    if path in (hidden, excluded):
        raise PermissionError(errno.EACCES, "injected scan failure", str(path))
    return real_scandir(path)
with patch("os.scandir", side_effect=scan):
    violations = guard.check_swift_test_names()
assert any("Cannot enumerate Swift test names" in line and str(hidden) in line
           for line in violations), violations
assert excluded not in seen, seen
assert not any(str(excluded) in line for line in violations), violations

# Existing layout diagnostics still precede the new discovery failure.
retired = guard.ROOT / "Scripts/lean_checks"
retired.mkdir()
try:
    stdout, stderr = io.StringIO(), io.StringIO()
    with patch("os.scandir", side_effect=scan), redirect_stdout(stdout), redirect_stderr(stderr):
        assert guard.main() == 1
    assert not stdout.getvalue()
    assert stderr.getvalue().splitlines()[0].startswith("Scripts/lean_checks must not")
    assert "Cannot enumerate Swift test names" in stderr.getvalue()
finally:
    retired.rmdir()

hidden.chmod(0)
excluded.chmod(0)
try:
    if not os.access(hidden, os.R_OK | os.X_OK):
        result = subprocess.run([sys.executable, str(Path(guard.__file__))],
                                capture_output=True, text=True, timeout=10)
        assert result.returncode == 1 and not result.stdout, result
        assert "Cannot enumerate Swift test names" in result.stderr, result.stderr
        hidden.chmod(0o700)
        (hidden / "KUU-321.swift").unlink()
        # Only the deliberately excluded directory remains inaccessible.
        result = subprocess.run([sys.executable, str(Path(guard.__file__))],
                                capture_output=True, text=True, timeout=10)
        assert result.returncode == 0, result.stderr
finally:
    hidden.chmod(0o700)
    excluded.chmod(0o700)
PYTEST
rm -rf "$tests/Hidden" "$tests/Fixtures/Hidden"
# Root symlink remains traversable; nested directory symlinks are not.
mv "$tmp/Tests" "$tmp/ActualTests"
ln -s "$tmp/ActualTests" "$tmp/Tests"
mkdir -p "$tmp/Outside"
touch "$tmp/Outside/KUU-987.swift"
ln -s "$tmp/Outside" "$tests/Linked"
check
rm "$tests/Linked" "$tmp/Tests"
mv "$tmp/ActualTests" "$tmp/Tests"

# The guard sorts only eligible possible retired Swift names.
mkdir -p "$tests/GoldenCases" "$tests/Nested"
touch "$tests/ZZLeanParityTests.swift" "$tests/AAKUU-7+Calls.swift" \
      "$tests/GoldenCases/KUU-999.swift" "$tests/Nested/Fixtures.swift" \
      "$tests/Nested/kuu-123.swift" "$tests/Nested/Leanparity.swift"
ln -s missing "$tests/Nested/KUU-99.swift"
python3 -B - "$tmp/Scripts" <<'PY'
import sys
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import check_action_pins as guard

sorted_sizes = []
def observed_sorted(values):
    values = list(values)
    sorted_sizes.append(len(values))
    return sorted(values)

with patch.object(guard, "sorted", observed_sorted, create=True):
    violations = guard.check_swift_test_names()
assert [line.split(" uses a retired", 1)[0] for line in violations] == [
    "Tests/CompilerCoreSemaTests/AAKUU-7+Calls.swift",
    "Tests/CompilerCoreSemaTests/Nested/KUU-99.swift",
    "Tests/CompilerCoreSemaTests/ZZLeanParityTests.swift",
], violations
# Fixture directory descendants are excluded before scanning.
assert sorted_sizes == [3], sorted_sizes
print("PASS only possible retired Swift names sorted, diagnostics remain ordered")
PY
echo 'Swift test domain naming guard passed'
