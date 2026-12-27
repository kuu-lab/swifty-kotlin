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
echo 'Swift test domain naming guard passed'
