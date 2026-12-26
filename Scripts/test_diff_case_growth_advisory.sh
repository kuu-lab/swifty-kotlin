#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.email test@example.invalid
git config user.name 'Case fixture'
git config commit.gpgsign false
mkdir -p Scripts/diff_cases/compile_fail
printf 'fun main() { println("existing") }\n' > Scripts/diff_cases/domain.kt
printf 'fun main() { println("rename") }\n' > Scripts/diff_cases/old.kt
git add Scripts
git commit -qm base
base=$(git rev-parse HEAD)
git mv Scripts/diff_cases/old.kt Scripts/diff_cases/renamed.kt
printf 'fun main() { println("small") }\n' > Scripts/diff_cases/small.kt
printf '// DIFF_JVM_RUNTIME_PARITY: standalone-class\nfun main() {}\n' > Scripts/diff_cases/strict.kt
printf '// DIFF_WASM\nfun main() {}\n' > Scripts/diff_cases/wasm.kt
printf '// DIFF_EXPECT_EXIT: 1\nfun main() {}\n' > Scripts/diff_cases/exits.kt
printf '// XFAIL: known\nfun main() {}\n' > Scripts/diff_cases/xfail.kt
printf 'invalid syntax\n' > Scripts/diff_cases/compile_fail/invalid.kt
printf '// new case absorbed into existing suite\n' >> Scripts/diff_cases/domain.kt
for n in $(seq 1 66); do printf '// domain observation %s\n' "$n"; done > Scripts/diff_cases/large.kt
git add Scripts
git commit -qm change
output=$(python3 "$scripts/check_test_growth.py" "$base")
if [[ "$(wc -l <<< "$output" | tr -d ' ')" != 1 ]] ||
   ! grep -Fq 'Scripts/diff_cases/small.kt:1: warning: New small ordinary differential file' <<< "$output"; then
    printf 'unexpected advisories:\n%s\n' "$output" >&2
    exit 1
fi
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD)" ]]
echo 'Only new small ordinary standalone cases receive the domain-suite advisory'
