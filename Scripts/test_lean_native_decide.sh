#!/usr/bin/env bash
# Check the real repository and exercise the ratchet against an isolated fixture.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 "$scripts/check_lean_native_decide.py"

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
proofs="$fixture/Sources/LeanParser/ParserProofs"
tests="$fixture/Sources/LeanParser/TestSources/ParserProofs/Tests"
backend="$fixture/Sources/LeanParser/BackendProofs"
sema="$fixture/Sources/LeanParser/SemaProofs"
kir="$fixture/Sources/LeanParser/KIRProofs"
mkdir -p "$fixture/Scripts" "$proofs/Runtime" "$tests" "$backend" "$sema" "$kir"
cp "$scripts/check_lean_native_decide.py" "$fixture/Scripts/"
baseline="$fixture/Scripts/lean_native_decide_baseline.tsv"
printf 'Existing.lean\t1\n' > "$baseline"

check() {
  python3 "$fixture/Scripts/check_lean_native_decide.py"
}

expect_error() {
  local message="$1" output
  if output="$(check 2>&1)"; then
    echo "native_decide check unexpectedly succeeded: $message" >&2
    exit 1
  fi
  grep -Fq "$message" <<< "$output"
}

cat > "$proofs/Existing.lean" <<'EOF'
/- native_decide
    /- nested native_decide -/
-/
-- native_decide
def note := "native_decide"
def raw := r#"native_decide: "quoted""#
def rawWithSlash := r"\"
def quote : Char := '"'
def native_decide_count := 1
def syntaxExamples := "decide +native; decide (config := {native := true})"
-- decide +native
/- by decide (config := {native := true}) -/
example : true = true := by decide
example : true = true := by decide +kernel
example : true = true := by decide -native
example : true = true := by decide (config := { native := false, kernel := true })
example : true = true := by native_decide
EOF
printf 'example : true = true := by native_decide\n' > "$tests/TestOnly.lean"
check

printf 'example : true = true := by native_decide\n' >> "$proofs/Existing.lean"
expect_error '2 native decision uses exceed the reviewed limit of 1'
sed 's/by native_decide/by decide/' "$proofs/Existing.lean" > "$proofs/Replacement.lean"
mv "$proofs/Replacement.lean" "$proofs/Existing.lean"
check

printf 'example : true = true := by\n  native_decide\n' > "$proofs/Runtime/New.lean"
expect_error 'Runtime/New.lean:2: 1 native decision uses exceed the reviewed limit of 0'
rm "$proofs/Runtime/New.lean"

# The separated backend library is still covered, with a distinct budget.
printf 'example : true = true := by native_decide\n' > "$backend/Existing.lean"
expect_error 'BackendProofs/Existing.lean:1: 1 native decision uses exceed the reviewed limit of 0'
rm "$backend/Existing.lean"
for domain in "$sema" "$kir"; do
  printf 'example : true = true := by native_decide\n' > "$domain/Existing.lean"
  expect_error "$(basename "$domain")/Existing.lean:1: 1 native decision uses exceed the reviewed limit of 0"
  rm "$domain/Existing.lean"
done

cat > "$proofs/Runtime/ExplicitOptions.lean" <<'EOF'
example : true = true := by decide +native
example : true = true := by decide -revert /- preserved comment -/ +native
example : true = true := by
  decide (config := { revert := false, native := true })
example : true = true := by decide (config := { native := (Bool.true) })
EOF
expect_error 'Runtime/ExplicitOptions.lean:1: 4 native decision uses exceed the reviewed limit of 0 (lines 1, 2, 4, 5)'
rm "$proofs/Runtime/ExplicitOptions.lean"
check

# Lean identifier characters include letter-like Unicode symbols. Names
# containing those characters are not the standalone native_decide token.
cat > "$proofs/Runtime/LetterLikeIdentifiers.lean" <<'EOF'
def ℘native_decide : Nat := 42
def helper℘native_decide : Nat := 43
#eval ℘native_decide + helper℘native_decide
example : 42 = 42 := by decide
EOF
check
printf 'example : true = true := by native_decide\n' >> "$proofs/Runtime/LetterLikeIdentifiers.lean"
expect_error 'Runtime/LetterLikeIdentifiers.lean:5: 1 native decision uses exceed the reviewed limit of 0'
rm "$proofs/Runtime/LetterLikeIdentifiers.lean"

printf '/- unfinished\n' > "$proofs/Malformed.lean"
expect_error 'unterminated Lean block comment'
rm "$proofs/Malformed.lean"

printf '../Escaped.lean\t2\n' >> "$baseline"
expect_error 'invalid relative Lean path'
printf 'Existing.lean\t1\nExisting.lean\t2\n' > "$baseline"
expect_error 'duplicate path Existing.lean'
rm "$baseline"
expect_error 'lean_native_decide_baseline.tsv'
printf 'Existing.lean\t1\n' > "$baseline"
ln -s "$tests" "$proofs/Alias"
expect_error 'cannot check a symlinked proof source'
rm "$proofs/Alias"
mv "$proofs" "$fixture/moved"
expect_error 'missing or symlinked production proof root'
