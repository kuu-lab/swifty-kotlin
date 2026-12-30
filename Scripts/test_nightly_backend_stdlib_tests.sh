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
    *JVMBackendTests*)
        [[ -z "${CALLER_TEMP:-}" || "$TMPDIR" == "$CALLER_TEMP" ]] || exit 93
        [[ -z "${KSWIFTK_TEST_ARTIFACT_TMPDIR:-}" ]] || exit 94
        echo "Test run with 2 tests in 1 suite passed"
        ;;
    *StdlibArtifactRegressionTests*)
        [[ -d "$TMPDIR" && "$TMPDIR" != "$CALLER_TEMP" &&
           "$KSWIFTK_TEST_ARTIFACT_TMPDIR" == "$TMPDIR" ]] || exit 92
        printf '%s\n' "$TMPDIR" > "$ARTIFACT_TRACE"
        mkdir -p "$TMPDIR/fresh.kklib/objects"
        printf 'fixture\n' > "$TMPDIR/fresh.kklib/objects/example.o"
        mkdir -p "$TMPDIR/link-prelinked"
        printf 'merged\n' > "$TMPDIR/link-prelinked/prelinked-example.o"
        case "$ARTIFACT_MODE" in
            failure) exit 17 ;;
            empty) echo "Test run with 0 tests in 0 suites passed" ;;
            silent) : ;;
            interrupted)
                touch "$ARTIFACT_READY"
                while [[ ! -f "$ARTIFACT_RELEASE" ]]; do sleep .02; done
                echo "Test run with 2 tests in 1 suite passed"
                ;;
            *) echo "Test run with 2 tests in 1 suite passed" ;;
        esac
        ;;
    *) echo "Test run with 2 tests in 1 suite passed" ;;
esac
FAKE
export TRACE="$tmp/trace" GITHUB_STEP_SUMMARY="$tmp/summary" SWIFT_TEST_SCRIPT="$tmp/fake_swift_test.sh"
unset KSWIFTK_TEST_ARTIFACT_TMPDIR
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

# The artifact child owns a private temporary directory, not the caller's
# containing directory. Spaces in a legitimate TMPDIR are preserved.
export CALLER_TEMP="$tmp/caller temp" ARTIFACT_TRACE="$tmp/artifact-trace"
mkdir -p "$CALLER_TEMP"
printf 'untouched\n' > "$CALLER_TEMP/sentinel"
export TMPDIR="$CALLER_TEMP"
bash "$tmp/nightly_backend_stdlib_tests.sh" run jvm > "$tmp/out" 2>&1
[[ ! -e "$ARTIFACT_TRACE" && "$(cat "$CALLER_TEMP/sentinel")" == untouched ]]

export ARTIFACT_MODE=success
bash "$tmp/nightly_backend_stdlib_tests.sh" run artifact > "$tmp/out" 2>&1
success_dir="$(cat "$ARTIFACT_TRACE")"
[[ "$success_dir" == "$CALLER_TEMP"/kswiftk-backend-artifact.* ]]
[[ ! -e "$success_dir" && "$(cat "$CALLER_TEMP/sentinel")" == untouched ]]
grep -F '| StdlibArtifactRegressionTests | passed |' "$tmp/summary"

for mode in failure empty silent; do
    export ARTIFACT_MODE="$mode"
    rc=0
    bash "$tmp/nightly_backend_stdlib_tests.sh" run artifact > "$tmp/out" 2>&1 || rc=$?
    [[ "$rc" == 1 ]]
    retained="$(cat "$ARTIFACT_TRACE")"
    [[ "$retained" != "$success_dir" && -f "$retained/fresh.kklib/objects/example.o" &&
       -f "$retained/link-prelinked/prelinked-example.o" ]]
    grep -F "retained artifact suite temporary directory: $retained" "$tmp/out"
    [[ "$(cat "$CALLER_TEMP/sentinel")" == untouched ]]
done
grep -F '| StdlibArtifactRegressionTests | unconfirmed test selection |' "$tmp/summary"

# Simulate a cleanup failure without altering any actual permissions or paths
# outside the owned mock directory. All other rm invocations behave normally.
mkdir -p "$tmp/mock-bin"
cat > "$tmp/mock-bin/rm" <<'FAKE_RM'
#!/usr/bin/env bash
if [[ "$#" == 3 && "$1" == -rf && "$2" == -- &&
      "$3" == "$CALLER_TEMP"/kswiftk-backend-artifact.* ]]; then
    exit 19
fi
exec /bin/rm "$@"
FAKE_RM
chmod +x "$tmp/mock-bin/rm"
export ARTIFACT_MODE=success
rc=0
PATH="$tmp/mock-bin:$PATH" bash "$tmp/nightly_backend_stdlib_tests.sh" run artifact > "$tmp/out" 2>&1 || rc=$?
[[ "$rc" == 1 ]]
retained="$(cat "$ARTIFACT_TRACE")"
[[ -f "$retained/fresh.kklib/objects/example.o" && -f "$retained/link-prelinked/prelinked-example.o" ]]
grep -F '| StdlibArtifactRegressionTests | failed (temporary cleanup) |' "$tmp/summary"
grep -F "retained artifact suite temporary directory: $retained" "$tmp/out"

# A real TERM against only the mock runner process must leave its child-owned
# diagnostics untouched. Release the mock child after the signal so no process
# or shared workspace cleanup is needed.
export ARTIFACT_MODE=interrupted ARTIFACT_READY="$tmp/ready" ARTIFACT_RELEASE="$tmp/release"
bash "$tmp/nightly_backend_stdlib_tests.sh" run artifact > "$tmp/out" 2>&1 &
runner_pid=$!
for (( i=0; i<100; i++ )); do
    [[ -f "$ARTIFACT_READY" ]] && break
    sleep .02
done
if [[ ! -f "$ARTIFACT_READY" ]]; then
    touch "$ARTIFACT_RELEASE"
    wait "$runner_pid" || :
    exit 1
fi
kill -TERM "$runner_pid"
touch "$ARTIFACT_RELEASE"
rc=0
wait "$runner_pid" || rc=$?
[[ "$rc" == 143 ]]
retained="$(cat "$ARTIFACT_TRACE")"
[[ -f "$retained/fresh.kklib/objects/example.o" && -f "$retained/link-prelinked/prelinked-example.o" ]]
grep -F "retained artifact suite temporary directory: $retained" "$tmp/out"
[[ "$(cat "$CALLER_TEMP/sentinel")" == untouched ]]
echo PASS
