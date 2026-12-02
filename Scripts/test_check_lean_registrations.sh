#!/usr/bin/env bash
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-lean-registrations.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT

for registration in "$script_dir"/lean_checks/*.sh; do
    bash -n "$registration"
done

mkdir -p "$test_dir/repo/Scripts/lean_checks" "$test_dir/repo/Sources/LeanParser" "$test_dir/bin"
cp "$script_dir/check_lean.sh" "$test_dir/repo/Scripts/"

export TEST_LEAN_PREFIX="$test_dir" TEST_LEAN_LOG="$test_dir/log"
cat > "$test_dir/bin/lean" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ "$1" == --print-prefix && "$PWD" == */Sources/LeanParser ]]
printf '%s\n' "$TEST_LEAN_PREFIX"
EOF
cat > "$test_dir/bin/lake" <<'EOF'
#!/usr/bin/env bash
set -eu
[[ "$PWD" == */Sources/LeanParser ]]
if [[ "$1" == build ]]; then
    echo 'lake build' >> "$TEST_LEAN_LOG"
else
    [[ "$1" == env && "$3" == --run && "$4" == ../../Tests/Formal/*.lean ]]
    echo "oracle ${4##*/}" >> "$TEST_LEAN_LOG"
    echo "${4##*/}"
fi
EOF
cat > "$test_dir/repo/Scripts/build_lean.sh" <<'EOF'
set -eu
[[ "$LEAN" == /* && "$LEAN" -ef "$TEST_LEAN_PREFIX/bin/lean" ]]
echo 'build resource' >> "$TEST_LEAN_LOG"
EOF
cat > "$test_dir/repo/Scripts/swift_test.sh" <<'EOF'
set -eu
if [[ "${EXPECT_FORWARDED_ARGS:-}" == yes ]]; then
    [[ "$1" == --skip-build && "$2" == -Xswiftc && "$3" == 'argument with spaces' ]]
    shift 3
fi
[[ "$#" == 3 && "$1" == --no-parallel && "$2" == --filter ]]
oracle=none
if [[ -n "${TEST_ORACLE:-}" ]]; then
    oracle=$(cat "$TEST_ORACLE")
fi
printf 'swift %s oracle=%s kir=%s\n' "$3" "$oracle" "${KSWIFTK_KIR_VERIFY:-unset}" >> "$TEST_LEAN_LOG"
[[ "$3" != "${FAIL_TEST_FILTER:-}" ]] || exit 4
EOF
chmod +x "$test_dir/bin/lean" "$test_dir/bin/lake"
cat > "$test_dir/repo/Scripts/lean_checks/01-oracle.sh" <<'EOF'
run_lean_oracle_check Example.lean TEST_ORACLE '^CompilerCoreFrontendTests\.ExampleLeanCheck/' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/02-shared-oracle.sh" <<'EOF'
run_lean_oracle_check Example.lean TEST_ORACLE '^CompilerCoreFrontendTests\.SharedOracleLeanCheck/' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/03-kir-labels.sh" <<'EOF'
KSWIFTK_KIR_VERIFY=1 run_lean_check '^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels' "$@"
EOF
cat > "$test_dir/repo/Scripts/lean_checks/04-following-check.sh" <<'EOF'
run_lean_check '^CompilerCoreTests\.FollowingLeanCheck/' "$@"
EOF

unset TEST_ORACLE KSWIFTK_KIR_VERIFY
run_checks() {
    (cd "$test_dir" && LEAN=bin/lean bash repo/Scripts/check_lean.sh "$@")
}

cat > "$test_dir/expected" <<'EOF'
lake build
oracle Example.lean
swift ^CompilerCoreFrontendTests\.ExampleLeanCheck/ oracle=Example.lean kir=unset
swift ^CompilerCoreFrontendTests\.SharedOracleLeanCheck/ oracle=Example.lean kir=unset
swift ^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels oracle=none kir=1
swift ^CompilerCoreTests\.FollowingLeanCheck/ oracle=none kir=unset
EOF

EXPECT_FORWARDED_ARGS=yes run_checks --skip-build -Xswiftc 'argument with spaces'
diff -u "$test_dir/expected" "$TEST_LEAN_LOG"

rm "$TEST_LEAN_LOG"
run_checks
{ echo 'build resource'; cat "$test_dir/expected"; } | diff -u - "$TEST_LEAN_LOG"

rm "$TEST_LEAN_LOG"
status=0
EXPECT_FORWARDED_ARGS=yes FAIL_TEST_FILTER='^CompilerCoreKIRLoweringTests\.KIRVerifierTests/leanLabels' \
    run_checks --skip-build -Xswiftc 'argument with spaces' || status=$?
[[ "$status" == 4 ]]
sed -n '1,5p' "$test_dir/expected" | diff -u - "$TEST_LEAN_LOG"

mv "$test_dir/repo/Scripts/lean_checks" "$test_dir/registrations"
rm "$TEST_LEAN_LOG"
if run_checks > "$test_dir/output" 2>&1; then
    echo 'FAIL: accepted missing Lean check registrations' >&2
    exit 1
fi
grep -qF 'No Lean regression checks registered' "$test_dir/output"
[[ ! -e "$TEST_LEAN_LOG" ]]

echo 'Lean check registration tests passed.'
