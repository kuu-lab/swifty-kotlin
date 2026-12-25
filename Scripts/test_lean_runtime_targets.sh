#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/test-lean-runtime-targets.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Verify RuntimeModules.py excludes proof-only / test / contract modules in the real repo.
modules_out="$TMP_DIR/repo_modules.txt"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/RuntimeModules.py" \
  --source-dir "$REPO_ROOT/Sources/LeanParser" \
  --exclude-generated \
  --format modules > "$modules_out"

if ! grep -qx 'ParserProofs\.MethodDescriptor' "$modules_out"; then
  echo "FAIL: ParserProofs.MethodDescriptor must be included in ParserRuntime modules" >&2
  exit 1
fi
if ! grep -qx 'BackendProofs\.WasmExportSelection' "$modules_out"; then
  echo "FAIL: separated backend model must remain reachable from ParserRuntime" >&2
  exit 1
fi
for model in SemaProofs.TypeConstraintBoundPlans KIRProofs.FinallyInstructionPlan; do
  if ! grep -Fxq "$model" "$modules_out"; then
    echo "FAIL: separated $model must remain runtime-reachable" >&2
    exit 1
  fi
done
if ! grep -q '^ParserProofs\.Runtime\.' "$modules_out"; then
  echo "FAIL: ParserProofs.Runtime.* modules must be included in ParserRuntime modules" >&2
  exit 1
fi
if grep -q '^ParserProofs\.Tests\.' "$modules_out"; then
  echo "FAIL: ParserProofs.Tests.* must not be included in ParserRuntime modules" >&2
  exit 1
fi
if grep -q '^ParserProofs\.Contracts\.' "$modules_out"; then
  echo "FAIL: ParserProofs.Contracts.* must not be included in ParserRuntime modules" >&2
  exit 1
fi
if grep -qx 'ParserProofs\.CleanupObservationalEquiv' "$modules_out"; then
  echo "FAIL: unimported proof module ParserProofs.CleanupObservationalEquiv must not be included in ParserRuntime modules" >&2
  exit 1
fi

# 2. Verify build_lean.sh --print-source-fingerprint ignores proof-only edits/additions
#    and invalidates on runtime or transitively imported definition edits.
fake_repo="$TMP_DIR/repo"
mkdir -p \
  "$fake_repo/Scripts/lean_bindings" \
  "$fake_repo/Sources/CompilerCore/Sema/Models" \
  "$fake_repo/Sources/CompilerCore/AST" \
  "$fake_repo/Sources/CompilerCore/Sema/TypeSystem" \
  "$fake_repo/Sources/CompilerCore/Sema/DataFlow" \
  "$fake_repo/Sources/CompilerCore/Parser/LeanFeatures" \
  "$fake_repo/Sources/CompilerCore/Parser" \
  "$fake_repo/Sources/CompilerCore/Driver" \
  "$fake_repo/Sources/LeanParser/ParserProofs/Runtime" \
  "$fake_repo/Sources/LeanParser/BackendProofs" \
  "$fake_repo/Sources/LeanParser/SemaProofs" \
  "$fake_repo/Sources/LeanParser/KIRProofs" \
  "$fake_repo/Sources/LeanParser/TestSources/ParserProofs/Tests" \
  "$fake_repo/Sources/LeanParser/Bridge"

cp "$REPO_ROOT/Scripts/build_lean.sh" "$fake_repo/Scripts/build_lean.sh"
cp "$REPO_ROOT/Scripts/lean_bindings/RuntimeModules.py" "$fake_repo/Scripts/lean_bindings/RuntimeModules.py"
cp "$REPO_ROOT/Scripts/lean_bindings/Describe.lean" "$fake_repo/Scripts/lean_bindings/Describe.lean"
cp "$REPO_ROOT/Sources/CompilerCore/Sema/Models/SemanticsModels.swift" "$fake_repo/Sources/CompilerCore/Sema/Models/SemanticsModels.swift"
cp "$REPO_ROOT/Sources/CompilerCore/AST/ASTModels.swift" "$fake_repo/Sources/CompilerCore/AST/ASTModels.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Sema/TypeSystem/TypeModels.swift" "$fake_repo/Sources/CompilerCore/Sema/TypeSystem/TypeModels.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Sema/NameMangler.swift" "$fake_repo/Sources/CompilerCore/Sema/NameMangler.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Sema/DataFlow/DeclarationPositionValidation.swift" \
  "$fake_repo/Sources/CompilerCore/Sema/DataFlow/DeclarationPositionValidation.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Parser/LeanFeatures/LeanFeaturesAnnotations.swift" \
  "$fake_repo/Sources/CompilerCore/Parser/LeanFeatures/LeanFeaturesAnnotations.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Parser/LeanEnumModels.swift" \
  "$fake_repo/Sources/CompilerCore/Parser/LeanEnumModels.swift"
cp "$REPO_ROOT/Sources/CompilerCore/Driver/JVMProgram.swift" \
  "$fake_repo/Sources/CompilerCore/Driver/JVMProgram.swift"
cp "$REPO_ROOT/Sources/CompilerCore/AST/ASTExprModels.swift" \
  "$fake_repo/Sources/CompilerCore/AST/ASTExprModels.swift"
cp "$REPO_ROOT/Sources/LeanParser/lakefile.toml" "$fake_repo/Sources/LeanParser/lakefile.toml"
cp "$REPO_ROOT/Sources/LeanParser/lake-manifest.json" "$fake_repo/Sources/LeanParser/lake-manifest.json"
cp "$REPO_ROOT/Sources/LeanParser/lean-toolchain" "$fake_repo/Sources/LeanParser/lean-toolchain"
printf '/* bridge */\n' > "$fake_repo/Sources/LeanParser/Bridge.c"
printf '/* header */\n' > "$fake_repo/Sources/LeanParser/BridgeSupport.h"
printf 'def sharedVal : Nat := 1\n' > "$fake_repo/Sources/LeanParser/ParserProofs/Shared.lean"
printf 'def mdVal : Nat := 2\n' > "$fake_repo/Sources/LeanParser/ParserProofs/MethodDescriptor.lean"
printf 'def backendVal : Nat := 3\n' > "$fake_repo/Sources/LeanParser/BackendProofs/SharedBackend.lean"
printf 'def semaVal : Nat := 5\n' > "$fake_repo/Sources/LeanParser/SemaProofs/SharedSema.lean"
printf 'def kirVal : Nat := 7\n' > "$fake_repo/Sources/LeanParser/KIRProofs/SharedKIR.lean"
printf '/- leading comment -/\n-- line comment\nimport ParserProofs.Shared\nimport BackendProofs.SharedBackend\nimport SemaProofs.SharedSema\nimport KIRProofs.SharedKIR\ndef runVal : Nat := sharedVal + backendVal + semaVal + kirVal\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/Run.lean"
printf 'import ParserProofs.Shared\ntheorem t : sharedVal = 1 := rfl\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/ProofOnly.lean"

fp_base="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"

# The new library is separate from ParserProofs, but its runtime-reachable
# model is part of the native bridge source identity.
printf 'def backendVal : Nat := 4\n' > "$fake_repo/Sources/LeanParser/BackendProofs/SharedBackend.lean"
fp_after_backend="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" == "$fp_after_backend" ]]; then
  echo "FAIL: editing a runtime-reachable backend model must change the fingerprint" >&2
  exit 1
fi
printf 'def backendVal : Nat := 3\n' > "$fake_repo/Sources/LeanParser/BackendProofs/SharedBackend.lean"

for domain_model in SemaProofs/SharedSema KIRProofs/SharedKIR; do
  file="$fake_repo/Sources/LeanParser/$domain_model.lean"
  cp "$file" "$file.original"
  printf '\n-- source identity witness\n' >> "$file"
  fp_after_domain="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
  if [[ "$fp_base" == "$fp_after_domain" ]]; then
    echo "FAIL: editing runtime-reachable $domain_model must change the fingerprint" >&2
    exit 1
  fi
  mv "$file.original" "$file"
done

printf 'enum LeanParser { static func bridgeOnly() {} }\n' \
  > "$fake_repo/Sources/CompilerCore/Parser/LeanParser.swift"
fp_after_bridge="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" != "$fp_after_bridge" ]]; then
  echo "FAIL: editing LeanParser.swift must not change build_lean.sh source fingerprint" >&2
  exit 1
fi
rm -f "$fake_repo/Sources/CompilerCore/Parser/LeanParser.swift"

printf '\n' >> "$fake_repo/Sources/CompilerCore/Parser/LeanEnumModels.swift"
fp_after_enum="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" == "$fp_after_enum" ]]; then
  echo "FAIL: editing LeanEnumModels.swift must change build_lean.sh source fingerprint" >&2
  exit 1
fi
cp "$REPO_ROOT/Sources/CompilerCore/Parser/LeanEnumModels.swift" \
  "$fake_repo/Sources/CompilerCore/Parser/LeanEnumModels.swift"

printf 'import ParserProofs.Shared\ntheorem t2 : sharedVal = 1 := rfl\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/NewProof.lean"
printf 'import ParserProofs.Shared\ntheorem t3 : sharedVal = 1 := rfl\n' \
  > "$fake_repo/Sources/LeanParser/TestSources/ParserProofs/Tests/NewTest.lean"
printf '\ntheorem extra : sharedVal = 1 := rfl\n' >> "$fake_repo/Sources/LeanParser/ParserProofs/ProofOnly.lean"

fp_after_proofs="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" != "$fp_after_proofs" ]]; then
  echo "FAIL: adding/editing proof-only modules must not change build_lean.sh source fingerprint" >&2
  exit 1
fi

printf 'def sharedVal : Nat := 2\n' > "$fake_repo/Sources/LeanParser/ParserProofs/Shared.lean"
fp_after_shared="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" == "$fp_after_shared" ]]; then
  echo "FAIL: editing a transitively imported definition must change build_lean.sh source fingerprint" >&2
  exit 1
fi

printf 'def sharedVal : Nat := 1\n' > "$fake_repo/Sources/LeanParser/ParserProofs/Shared.lean"
printf 'def extraRun : Nat := 3\n' > "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/Extra.lean"
fp_after_runtime="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" == "$fp_after_runtime" ]]; then
  echo "FAIL: adding a runtime module must change build_lean.sh source fingerprint" >&2
  exit 1
fi
rm -f "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/Extra.lean"

printf 'import Batteries.Data.List.Basic\ndef chunked : Nat := ([1, 2, 3].toChunks 2).length\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/UsesBatteries.lean"
if ! python3 -B "$fake_repo/Scripts/lean_bindings/RuntimeModules.py" --source-dir "$fake_repo/Sources/LeanParser" \
    --format modules | grep -qx 'Batteries\.Data\.List\.Basic'; then
  echo "FAIL: RuntimeModules.py must follow runtime imports into Batteries" >&2
  exit 1
fi
# IR lists must be all-or-nothing for both local and package modules.
runtime_source="$fake_repo/Sources/LeanParser"
runtime_modules="$fake_repo/Scripts/lean_bindings/RuntimeModules.py"
check_missing_ir() {
  if python3 -B "$runtime_modules" --source-dir "$runtime_source" --format ir \
      > "$TMP_DIR/ir-list" 2> "$TMP_DIR/ir-error"; then
    echo "FAIL: RuntimeModules.py must reject missing $1 IR" >&2
    exit 1
  fi
  if [[ -s "$TMP_DIR/ir-list" ]] || ! grep -Fq 'Missing Lean IR' "$TMP_DIR/ir-error"; then
    echo "FAIL: missing $1 IR must not emit a partial IR list" >&2
    exit 1
  fi
}
check_missing_ir local
python3 -B "$runtime_modules" --source-dir "$runtime_source" --format paths > "$TMP_DIR/local-lean-paths"
while IFS= read -r source; do
  ir="$runtime_source/.lake/build/ir/${source#"$runtime_source/"}"
  ir="${ir%.lean}.c"
  mkdir -p "$(dirname "$ir")"
  touch "$ir"
  printf '%s\n' "$ir"
done < "$TMP_DIR/local-lean-paths" > "$TMP_DIR/expected-ir"
check_missing_ir package
package_ir="$runtime_source/.lake/packages/batteries/.lake/build/ir/Batteries/Data/List/Basic.c"
mkdir -p "$(dirname "$package_ir")"
touch "$package_ir"
printf '%s\n' "$package_ir" >> "$TMP_DIR/expected-ir"
python3 -B "$runtime_modules" --source-dir "$runtime_source" --format ir > "$TMP_DIR/ir-list"
if ! cmp -s "$TMP_DIR/expected-ir" "$TMP_DIR/ir-list"; then
  echo "FAIL: complete IR list must preserve all paths in order" >&2
  exit 1
fi
rm -rf "$runtime_source/.lake"
rm -f "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/UsesBatteries.lean"

printf 'import ParserProofs.Shared\ntheorem viaMathlib : sharedVal = 1 := rfl\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.lean"
printf 'import Mathlib.Tactic.Linarith\n' | cat - "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.lean" \
  > "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.tmp"
mv "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.tmp" "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.lean"
fp_after_mathlib_proof="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint)"
if [[ "$fp_base" != "$fp_after_mathlib_proof" ]]; then
  echo "FAIL: proof-only modules may import Mathlib without changing the runtime fingerprint" >&2
  exit 1
fi
printf 'import ParserProofs.UsesMathlib\ndef leaked : Nat := 0\n' \
  > "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/Leak.lean"
if python3 -B "$fake_repo/Scripts/lean_bindings/RuntimeModules.py" --source-dir "$fake_repo/Sources/LeanParser" \
    --format modules >/dev/null 2>&1; then
  echo "FAIL: RuntimeModules.py must reject Mathlib reachable from ParserRuntime" >&2
  exit 1
fi
# A runtime discovery failure must not produce a partial source fingerprint.
if invalid_fp="$(bash "$fake_repo/Scripts/build_lean.sh" --print-source-fingerprint 2>"$TMP_DIR/fingerprint-error")"; then
  echo "FAIL: build_lean.sh fingerprint must reject a runtime-reachable proof-only import" >&2
  exit 1
fi
if [[ -n "$invalid_fp" ]] || ! grep -Fq 'proof-only' "$TMP_DIR/fingerprint-error"; then
  echo "FAIL: a failed runtime discovery must report the error without a fingerprint" >&2
  exit 1
fi
rm -f "$fake_repo/Sources/LeanParser/ParserProofs/Runtime/Leak.lean" "$fake_repo/Sources/LeanParser/ParserProofs/UsesMathlib.lean"

# 3. Verify Lake builds ParserRuntime independently of ParserProofs.
if command -v lake >/dev/null 2>&1; then
  if [[ -d "$REPO_ROOT/Sources/LeanParser/.lake/packages" ]]; then
    mkdir -p "$fake_repo/Sources/LeanParser/.lake"
    ln -s "$REPO_ROOT/Sources/LeanParser/.lake/packages" "$fake_repo/Sources/LeanParser/.lake/packages"
  fi
  printf 'import ParserProofs.Shared\ntheorem broken : sharedVal = 999 := rfl\n' \
    > "$fake_repo/Sources/LeanParser/ParserProofs/NewProof.lean"

  (cd "$fake_repo/Sources/LeanParser" && lake build ParserRuntime >/dev/null)

  if [[ ! -f "$fake_repo/Sources/LeanParser/.lake/build/ir/BackendProofs/SharedBackend.c" ]]; then
    echo "FAIL: ParserRuntime must emit IR for transitively imported BackendProofs model" >&2
    exit 1
  fi
  for domain_model in SemaProofs/SharedSema KIRProofs/SharedKIR; do
    if [[ ! -f "$fake_repo/Sources/LeanParser/.lake/build/ir/$domain_model.c" ]]; then
      echo "FAIL: ParserRuntime must emit IR for imported $domain_model" >&2
      exit 1
    fi
  done
  if [[ ! -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/Shared.c" ]]; then
    echo "FAIL: lake build ParserRuntime must emit IR for imported ParserProofs.Shared" >&2
    exit 1
  fi
  if [[ ! -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/Runtime/Run.c" ]]; then
    echo "FAIL: lake build ParserRuntime must emit IR for ParserProofs.Runtime.Run" >&2
    exit 1
  fi
  if [[ -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/ProofOnly.c" || \
        -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/NewProof.c" || \
        -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/Tests/NewTest.c" ]]; then
    echo "FAIL: lake build ParserRuntime must not build proof-only or test modules" >&2
    exit 1
  fi

  printf 'import ParserProofs.Shared\ntheorem fixed : sharedVal = 1 := rfl\n' \
    > "$fake_repo/Sources/LeanParser/ParserProofs/NewProof.lean"
  (cd "$fake_repo/Sources/LeanParser" && lake build ParserProofs >/dev/null)

  test_ir="$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/Tests/NewTest.c"
  if [[ ! -f "$fake_repo/Sources/LeanParser/.lake/build/ir/ParserProofs/ProofOnly.c" || -f "$test_ir" ]]; then
    echo "FAIL: lake build ParserProofs must compile proofs without compiling test modules" >&2
    exit 1
  fi
  (cd "$fake_repo/Sources/LeanParser" && lake build ParserProofsTests >/dev/null)
  if [[ ! -f "$test_ir" ]]; then
    echo "FAIL: lake build ParserProofsTests must compile test modules" >&2
    exit 1
  fi
  rm "$test_ir"
  (cd "$fake_repo/Sources/LeanParser" && lake build >/dev/null)
  if [[ ! -f "$test_ir" ]]; then
    echo "FAIL: default lake build must include test modules" >&2
    exit 1
  fi
fi

echo "PASS: Lake ParserRuntime/ParserProofs/ParserProofsTests separation verified"
