#!/usr/bin/env bash
# Verify the repository checks reject retired Lean paths.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir -p "$fixture/Scripts" \
  "$fixture/Sources/LeanParser/ParserProofs" \
  "$fixture/Sources/LeanParser/TestSources/ParserProofs/Tests" \
  "$fixture/Sources/CompilerCore/Parser/LeanFeatures"
cp "$repo_root/Scripts/check_action_pins.py" "$fixture/Scripts/"
touch "$fixture/Sources/LeanParser/TestSources/ParserProofs/Tests/Example.lean" \
  "$fixture/Sources/CompilerCore/Parser/LeanFeatures/LeanFeaturesExample.swift"

check() {
  python3 "$fixture/Scripts/check_action_pins.py"
}

expect_layout_error() {
  local message="$1" output
  if output="$(check 2>&1)"; then
    echo "Repository check unexpectedly accepted a retired Lean path" >&2
    exit 1
  fi
  grep -Fq "$message" <<< "$output"
}

check
old_tests="$fixture/Sources/LeanParser/ParserProofs/Tests"
mkdir "$old_tests"
expect_layout_error 'Put Lean tests in Sources/LeanParser/TestSources/ParserProofs/Tests/'
rmdir "$old_tests"
ln -s missing "$old_tests"
expect_layout_error 'Put Lean tests in Sources/LeanParser/TestSources/ParserProofs/Tests/'
rm "$old_tests"

old_feature="$fixture/Sources/CompilerCore/Parser/LeanFeatures/LeanParser+Example.swift"
touch "$old_feature"
expect_layout_error 'Add the implementation to the appropriate LeanFeatures*.swift domain file'
rm "$old_feature"
check

old_checks="$fixture/Scripts/lean_checks"
mkdir "$old_checks"
printf '#!/usr/bin/env bash\nexit 0\n' > "$old_checks/Example.sh"
expect_layout_error 'Register Lean checks in Scripts/lean_checks.tsv instead'
rm -rf "$old_checks"
ln -s missing "$old_checks"
expect_layout_error 'Register Lean checks in Scripts/lean_checks.tsv instead'
rm "$old_checks"
check
