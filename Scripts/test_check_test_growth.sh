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

@Test func pureInline() throws {
    let source = try diffCaseSource("inline.kt", file: #filePath)
    try assertKotlinOutput(source, moduleName: "Inline", expected: "ok")
}

@Test func mixedInline() throws {
    let source = try diffCaseSource("mixed-inline.kt")
    try assertKotlinOutput(source, expected: "ok")
    #expect(artifactContainsEntryPoint)
}

@Test(arguments: [0, 2]) func matrix(optimization: Int) throws {
    let source = try diffCaseSource("matrix.kt")
    try assertKotlinOutput(source, expected: "ok", optLevel: optimization)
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
cat > Tests/CompilerCoreSemaTests/Sema/LeanFFIStdlibContractTests.swift <<'EOF'
let ffi = fixture(includeStdlib: true)
let safe = fixture(includeStdlib: false) // includeStdlib: true is not allowed here
EOF
cat > Tests/CompilerCoreSemaTests/Sema/Domain.swift <<'EOF'
let integration = fixture(includeStdlib: true)
EOF
git add Tests
git commit -q -m additions
output="$(python3 "$scripts/check_test_growth.py" "$base")"
[[ "$(wc -l <<< "$output" | tr -d ' ')" == 5 ]]
grep -q '^Tests/CompilerBackendTests/Fixture.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerBackendTests/Fixture.swift:17: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreKIRLoweringTests/KIR.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreSemaTests/Sema/LeanFFIStdlibContractTests.swift:1: warning:' <<< "$output"
grep -q '^Tests/CompilerCoreSemaTests/Sema/Domain.swift:1: warning: Net stdlib opt-in growth: +1' <<< "$output"
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD)" ]]

git mv Tests/CompilerBackendTests/Fixture.swift Tests/CompilerBackendTests/Renamed.swift
git commit -q -m move
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD^)" ]]

# Moving an existing opt-in into another suite is not a net increase.
printf 'let replacement = fixture(includeStdlib: true)\n' > Tests/CompilerCoreSemaTests/Sema/Domain.swift
printf '// includeStdlib: true in a comment\nlet note = "includeStdlib: true"\n' >> Tests/CompilerCoreSemaTests/Sema/Domain.swift
mkdir -p Tests/CompilerCoreSemaTests/Fixtures
printf 'let source = fixture(includeStdlib: true)\n' > Tests/CompilerCoreSemaTests/Fixtures/NonTest.swift
git add Tests
git commit -q -m relocation
[[ -z "$(python3 "$scripts/check_test_growth.py" HEAD^)" ]]
mkdir -p Tests/CompilerCoreFrontendTests
printf 'let a = fixture(includeStdlib: true)\nlet b = fixture(includeStdlib: true)\n' > Tests/CompilerCoreFrontendTests/Domain.swift
git rm -q Tests/CompilerCoreSemaTests/Sema/Domain.swift
git add Tests
git commit -q -m growth
output="$(python3 "$scripts/check_test_growth.py" HEAD^)"
[[ "$(wc -l <<< "$output" | tr -d ' ')" == 1 ]]
grep -F 'Net stdlib opt-in growth: +1' <<< "$output"
