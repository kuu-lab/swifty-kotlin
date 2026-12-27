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
# The guard must traverse all Swift paths but only sort possible violations.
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
# Include the three reported names and the three names in fixture directories.
assert sorted_sizes == [6], sorted_sizes
print("PASS only possible retired Swift names sorted, diagnostics remain ordered")
PY
echo 'Swift test domain naming guard passed'
