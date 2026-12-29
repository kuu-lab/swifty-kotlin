#!/usr/bin/env bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp "$scripts/nightly_backend_stdlib_tests.sh" "$tmp/"
printf '# comment\nWholeSuite\nPartSuite/one\nPartSuite/two\nLastSuite\n' > "$tmp/nightly_backend_stdlib_tests.txt"

bash "$tmp/nightly_backend_stdlib_tests.sh" exclude-patterns > "$tmp/patterns"
ids() { printf 'CompilerBackendTests.%s\n' "$@"; }
excluded="$(ids 'WholeSuite/a()' 'PartSuite/one()' 'PartSuite/two(mode:)' 'LastSuite/b()' | grep -Ecf "$tmp/patterns")"
[[ "$excluded" == 4 ]]
if ids 'PartSuite/oneMore()' 'PartSuite/three()' 'OtherWholeSuite/a()' 'WholeSuiteTwo/a()' | grep -Ef "$tmp/patterns"; then
    exit 1
fi

cat > "$tmp/fake_swift_test.sh" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >> "$TRACE"
case "$*" in
    *WholeSuite*) exit 134 ;;
    *PartSuite*) echo "Test run with 0 tests in 0 suites passed" ;;
    *) echo "Test run with 2 tests in 1 suite passed" ;;
esac
FAKE
export TRACE="$tmp/trace" GITHUB_STEP_SUMMARY="$tmp/summary" SWIFT_TEST_SCRIPT="$tmp/fake_swift_test.sh"
rc=0
bash "$tmp/nightly_backend_stdlib_tests.sh" run others --flag > "$tmp/out" || rc=$?
[[ "$rc" == 1 && "$(grep -c . "$TRACE")" == 3 ]]
grep -F '| WholeSuite | failed (exit 134) |' "$tmp/summary"
grep -F '| PartSuite | matched no test |' "$tmp/summary"
grep -F '| LastSuite | passed |' "$tmp/summary"
: > "$TRACE"
printf 'JVMBackendTests/x\nStdlibArtifactRegressionTests\n' >> "$tmp/nightly_backend_stdlib_tests.txt"
bash "$tmp/nightly_backend_stdlib_tests.sh" run jvm > "$tmp/out"
[[ "$(grep -c . "$TRACE")" == 1 ]]
grep -q JVMBackendTests "$TRACE"
echo PASS
