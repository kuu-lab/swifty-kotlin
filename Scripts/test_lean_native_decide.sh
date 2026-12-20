#!/usr/bin/env bash
# Check the real repository and exercise the ratchet against an isolated fixture.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
python3 "$scripts/check_lean_native_decide.py"

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
proofs="$fixture/Sources/LeanParser/ParserProofs"
tests="$fixture/Sources/LeanParser/TestSources/ParserProofs/Tests"
mkdir -p "$fixture/Scripts" "$proofs/Runtime" "$tests"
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
example : true = true := by native_decide
EOF
printf 'example : true = true := by native_decide\n' > "$tests/TestOnly.lean"
check

printf 'example : true = true := by native_decide\n' >> "$proofs/Existing.lean"
expect_error '2 native_decide uses exceed the reviewed limit of 1'
sed 's/by native_decide/by decide/' "$proofs/Existing.lean" > "$proofs/Replacement.lean"
mv "$proofs/Replacement.lean" "$proofs/Existing.lean"
check

printf 'example : true = true := by\n  native_decide\n' > "$proofs/Runtime/New.lean"
expect_error 'Runtime/New.lean:2: 1 native_decide uses exceed the reviewed limit of 0'
rm "$proofs/Runtime/New.lean"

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
