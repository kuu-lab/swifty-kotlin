#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.email test@example.invalid
git config user.name 'Wrapper fixture'
git config commit.gpgsign false
git commit -q --allow-empty -m base
base=$(git rev-parse HEAD)
mkdir -p Tests/CompilerBackendTests
cat > Tests/CompilerBackendTests/Fixture.swift <<'SWIFT'
@Test func pureInline() throws {
    try assertKotlinOutput("""
    fun main() { println("hello") }
    """, moduleName: "Inline", expected: "hello\n")
}

@Test
func pureLocal() throws {
    let source = """
    fun main() { println(42) }
    """
    try assertKotlinOutput(source, expected: """
    42
    """)
}

@Test func structural() throws {
    try assertKotlinOutput("""
    fun main() { println(42) }
    """, expected: "42\n")
    #expect(artifactContainsEntryPoint)
}

@Test func specialMode() throws {
    try assertKotlinOutput("""
    fun main() { println(42) }
    """, expected: "42\n", allowDefaultStdlibLibrary: false)
}

@Test(arguments: [0, 2]) func matrix(optimization: Int) throws {
    try assertKotlinOutput("""
    fun main() { println(42) }
    """, expected: "42\n")
}

@Test func interpolation() throws {
    try assertKotlinOutput("""
    fun main() { println(\(value)) }
    """, expected: "42\n")
}

@Test func nonMain() throws {
    try assertKotlinOutput("""
    fun helper() { println(42) }
    """, expected: "42\n")
}
SWIFT
cp Tests/CompilerBackendTests/Fixture.swift Tests/CompilerBackendTests/ExplicitABITest.swift
git add Tests
git commit -qm additions
output=$(python3 "$scripts/check_test_growth.py" "$base")
if [[ "$(wc -l <<< "$output" | tr -d ' ')" != 2 ]]; then
    printf 'unexpected wrapper advisories:\n%s\n' "$output" >&2
    exit 1
fi
grep -F 'Tests/CompilerBackendTests/Fixture.swift:1: warning: New simple stdout-only' <<< "$output"
grep -F 'Tests/CompilerBackendTests/Fixture.swift:7: warning: New simple stdout-only' <<< "$output"
echo 'Only simple default inline stdout fixtures receive E2E migration advisories'
