#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
trap 'rm -rf "$repo"' EXIT
cd "$repo"
git init -q
git config user.email test@example.invalid
git config user.name "Test fixture"
git config commit.gpgsign false
git commit -q --allow-empty -m base
base="$(git rev-parse HEAD)"

mkdir -p Tests/{CompilerBackendTests,CompilerCoreKIRLoweringTests,CompilerCoreSemaTests/Sema}
cat > Tests/CompilerBackendTests/Fixture.swift <<'EOF'
@Test
func pure() throws {
    let source = try diffCaseSource("pure.kt")
    try assertKotlinOutput(
        source,
        expected: "ok\n"
    )
}

@Test
func mixed() throws {
    let source = try diffCaseSource("mixed.kt")
    try assertKotlinOutput(source, expected: "ok")
    #expect(artifactContainsEntryPoint)
}
EOF
cat > Tests/CompilerCoreKIRLoweringTests/KIR.swift <<'EOF'
#expect(callees.contains("kk_simple"))
#expect(!callees.contains("kk_negative"))
#expect(callees.contains("kk_with_contract"), semanticReason)
EOF
cat > Tests/CompilerCoreKIRLoweringTests/ABISuite.swift <<'EOF'
#expect(callees.contains("kk_abi"))
EOF
cat > Tests/CompilerCoreSemaTests/Sema/LeanFFITests.swift <<'EOF'
let ffi = fixture(includeStdlib: true)
let safe = fixture(includeStdlib: false) // includeStdlib: true is not allowed here
EOF
cat > Tests/CompilerCoreSemaTests/Sema/Domain.swift <<'EOF'
let integration = fixture(includeStdlib: true)
EOF
git add Tests
git commit -q -m additions
output="$(python3 "$scripts/check_test_growth.py" "$base")"
[[ "$(wc -l <<< "$output" | tr -d ' ')" == 3 ]]
grep -q '^Tests/CompilerBackendTests/Fixture.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreKIRLoweringTests/KIR.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreSemaTests/Sema/LeanFFITests.swift:1: warning:' <<< "$output"
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD)" ]]

git mv Tests/CompilerBackendTests/Fixture.swift Tests/CompilerBackendTests/Renamed.swift
git commit -q -m move
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD^)" ]]
