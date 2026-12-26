#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
git init -q
git config user.email test@example.invalid
git config user.name 'Pin fixture'
git config commit.gpgsign false
mkdir -p Tests/{CompilerBackendTests,CompilerCoreTests,CompilerCoreSemaTests,RuntimeTests}
printf '#expect(callees.contains("kk_existing"))\n' > Tests/CompilerCoreSemaTests/Existing.swift
git add Tests
git commit -qm base
base=$(git rev-parse HEAD)
cat > Tests/CompilerBackendTests/Codegen.swift <<'SWIFT'
#expect(ir.contains("@kk_new_codegen("))
#expect(!ir.contains("@kk_negative"))
#expect(result.stubbedCallees.contains("kk_stub_contract"))
#expect(ir.contains("@kk_contract"), "ABI route")
SWIFT
cat > Tests/CompilerCoreTests/Driver.swift <<'SWIFT'
#require(dump.contains("kk_new_driver"))
SWIFT
cat > Tests/CompilerCoreSemaTests/CallResolution.swift <<'SWIFT'
#expect(callees.contains("__kk_new_sema"))
SWIFT
printf '#expect(ir.contains("@kk_abi_export"))\n' > Tests/CompilerBackendTests/RuntimeABI.swift
printf '#expect(callees.contains("kk_runtime"))\n' > Tests/RuntimeTests/Runtime.swift
git add Tests
git commit -qm pins
output=$(python3 "$scripts/check_test_growth.py" "$base")
if [[ "$(wc -l <<< "$output" | tr -d ' ')" != 3 ]]; then
    printf 'unexpected pin advisories:\n%s\n' "$output" >&2
    exit 1
fi
for path in CompilerBackendTests/Codegen.swift CompilerCoreTests/Driver.swift CompilerCoreSemaTests/CallResolution.swift; do
    grep -F "Tests/$path:1: warning: Positive runtime-symbol name pin" <<< "$output"
done
echo 'Runtime name pin review covers the compiler test targets, not ABI or runtime tests'
