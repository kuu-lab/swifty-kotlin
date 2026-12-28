#!/usr/bin/env bash
# A read failure must never erase a declared differential expectation.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/jar/META-INF" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$repo/jar/META-INF/MANIFEST.MF"
printf 'mock' > "$repo/jar/HelloKt.class" # Java execution is mocked below.
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF HelloKt.class)
export REAL_GREP="$(command -v grep)" REAL_SED="$(command -v sed)" PATH="$repo/bin:$PATH"
export MOCK_JAR="$repo/mock.jar" TRACE="$repo/calls" SED_COUNT="$repo/sed-count"
export PARITY_COMPAT_TRACE="$repo/parity-compat-count"
unset RUNTIME_EXIT
cat > "$repo/bin/sed" <<'SED'
#!/usr/bin/env bash
case "$FAIL_READ" in
    xfail) [[ "$*" != *XFAIL:* ]] || exit 2 ;;
    exit) [[ "$*" != *DIFF_EXPECT_EXIT* ]] || exit 2 ;;
    parity)
        if [[ "$*" == *DIFF_JVM_RUNTIME_PARITY:* ]]; then
            n=0
            [[ ! -f "$SED_COUNT" ]] || n=$(cat "$SED_COUNT")
            printf '%s\n' "$((n+1))" > "$SED_COUNT"
            [[ "$n" -lt 2 ]] || exit 2
        fi
        ;;
esac
exec "$REAL_SED" "$@"
SED
cat > "$repo/bin/grep" <<'GREP'
#!/usr/bin/env bash
if [[ "$*" == *-Eq*DIFF_JVM_RUNTIME_PARITY* ]]; then
    echo scan >> "$PARITY_COMPAT_TRACE"
    [[ "$FAIL_READ" != parity-compat ]] || exit 2
fi
case "$FAIL_READ" in
    exit) [[ "$*" != *DIFF_EXPECT_EXIT* ]] || exit 2 ;;
    stderr) [[ "$*" != *DIFF_EXPECT_STDERR_EMPTY* ]] || exit 2 ;;
    parity-count)
        [[ "$*" != *-Ec*DIFF_JVM_RUNTIME_PARITY* ]] || exit 2
        ;;
esac
if [[ "$FAIL_READ" == xfail && "$*" == *XFAIL:* ]]; then exit 2; fi
exec "$REAL_GREP" "$@"
GREP
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
echo stock >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
echo candidate >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
        if [[ "$DIFF_BACKEND" == jvm ]]; then cp "$MOCK_JAR" "$2"
        else cat > "$2" <<'PROGRAM'
#!/usr/bin/env bash
printf 'OK\n'
printf '%s' "$RUNTIME_STDERR" >&2
exit "${RUNTIME_EXIT:-0}"
PROGRAM
             chmod +x "$2"
        fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf 'OK\n'
printf '%s' "$RUNTIME_STDERR" >&2
exit "${RUNTIME_EXIT:-0}"
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib" DIFF_JVM_STDLIB_JAR="$repo/mock.jar"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
for marker in xfail exit stderr parity parity-count; do
    export FAIL_READ="$marker" DIFF_BACKEND=native RUNTIME_STDERR=''
    case "$marker" in
        xfail) header='// XFAIL: expected mismatch'; expected=XFAIL ;;
        exit) header='// DIFF_EXPECT_EXIT: 3'; expected=DIFF_EXPECT_EXIT ;;
        stderr) header='// DIFF_EXPECT_STDERR_EMPTY'; expected=DIFF_EXPECT_STDERR_EMPTY; export RUNTIME_STDERR=unexpected ;;
        parity|parity-count) header=$'// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: official-class'; expected='JVM runtime parity'; export DIFF_BACKEND=jvm; rm -f "$SED_COUNT" ;;
    esac
    printf '%s\nfun main() {}\n' "$header" > "$repo/probe.kt"
    : > "$TRACE"
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    export FAIL_READ=0
    if [[ ${1:-} == old-witness ]]; then
        if [[ "$marker" == parity-count ]]; then
            # Existing count mismatch rejects this particular empty grep result.
            [[ "$rc" != 0 ]]
        else
            [[ "$rc" == 0 && "$(cat "$TRACE")" == $'stock\ncandidate' ]]
            grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
        fi
    else
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F "could not read $expected marker" "$repo/out" "$repo/err"
    fi
done
# Every XFAIL declaration must be a single tracked header with a reason.
# A late declaration must not silently turn a stale XFAIL into ordinary PASS.
export FAIL_READ=0 DIFF_BACKEND=native RUNTIME_STDERR=''
reject_xfail_header() {
    : > "$TRACE"; rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" ]] || {
        echo "Invalid XFAIL header accepted (exit $rc)" >&2
        cat "$repo/out" >&2
        exit 1
    }
    grep -F 'expected one XFAIL header' "$repo/out"
}
printf '\n\n\n\n\n\n\n\n// XFAIL: tracked mismatch\nfun main() {}\n' > "$repo/probe.kt"
reject_xfail_header
printf '// XFAIL: tracked mismatch\n\n\n\n\n\n\n\n// XFAIL: later claim\nfun main() {}\n' > "$repo/probe.kt"
reject_xfail_header
printf '// XFAIL: first claim\n// XFAIL: second claim\nfun main() {}\n' > "$repo/probe.kt"
reject_xfail_header
printf '// XFAIL: \t  \nfun main() {}\n' > "$repo/probe.kt"
reject_xfail_header
# A nonempty eighth-line reason is trimmed on the left exactly as before;
# equal successful output remains an XPASS (failure), not ordinary PASS.
printf '\n\n\n\n\n\n\n// XFAIL: \t tracked mismatch  \nfun main() {}\n' > "$repo/probe.kt"
: > "$TRACE"; rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 && "$(cat "$TRACE")" == $'stock\ncandidate' ]]
grep -F 'XPASS' "$repo/out" | grep -F '(tracked mismatch  )'
# Similar comment text outside the header is not an XFAIL declaration.
printf '\n\n\n\n\n\n\n\n// XFAILED: other text\nfun main() {}\n' > "$repo/probe.kt"
: > "$TRACE"
run > "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
export FAIL_READ=0 DIFF_BACKEND=native
printf '// DIFF_EXPECT_STDERR_EMPTY\nfun main() {}\n' > "$repo/probe.kt"
export RUNTIME_STDERR=unexpected
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
grep -F 'expected empty runtime stderr' "$repo/out"
export RUNTIME_STDERR=''
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
# The compatibility check itself must not reinterpret grep read failure
# as absent parity metadata, for either runtime expectation.
export DIFF_BACKEND=native RUNTIME_STDERR=''
mkdir "$repo/compile_fail"
for marker in exit stderr; do
    if [[ "$marker" == exit ]]; then
        header='// DIFF_EXPECT_EXIT: 3'
        export RUNTIME_EXIT=3
        incompatible='DIFF_EXPECT_EXIT cannot be used with compile_fail, XFAIL, or JVM runtime parity'
    else
        header='// DIFF_EXPECT_STDERR_EMPTY'
        export RUNTIME_EXIT=0
        incompatible='DIFF_EXPECT_STDERR_EMPTY cannot be used with compile_fail, XFAIL, or strict JVM runtime parity'
    fi
    printf '%s\n// DIFF_JVM_RUNTIME_PARITY: official-class\nfun main() {}\n' "$header" > "$repo/probe.kt"
    export FAIL_READ=parity-compat
    : > "$TRACE"; : > "$PARITY_COMPAT_TRACE"; rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" ]] || {
        echo "Parity compatibility read error accepted for $marker (exit $rc)" >&2
        exit 1
    }
    [[ "$(cat "$PARITY_COMPAT_TRACE")" == scan ]]
    grep -F 'could not read JVM runtime parity marker' "$repo/out" "$repo/err"

    # A real match retains the original expectation-specific rejection.
    export FAIL_READ=0
    : > "$TRACE"; : > "$PARITY_COMPAT_TRACE"; rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" && "$(cat "$PARITY_COMPAT_TRACE")" == scan ]]
    grep -F "$incompatible" "$repo/out"

    # Compile-fail and XFAIL retain rejection priority without a parity scan.
    export FAIL_READ=parity-compat
    printf '%s\nfun main() {}\n' "$header" > "$repo/compile_fail/probe.kt"
    : > "$TRACE"; : > "$PARITY_COMPAT_TRACE"; rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/compile_fail/probe.kt" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" && ! -s "$PARITY_COMPAT_TRACE" ]]
    grep -F "$incompatible" "$repo/out"
    printf '%s\n// XFAIL: documented mismatch\nfun main() {}\n' "$header" > "$repo/probe.kt"
    : > "$TRACE"; : > "$PARITY_COMPAT_TRACE"; rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" && ! -s "$PARITY_COMPAT_TRACE" ]]
    grep -F "$incompatible" "$repo/out"

    # Status 1 is an ordinary no-match, not a failed scan.
    export FAIL_READ=0
    printf '%s\nfun main() {}\n' "$header" > "$repo/probe.kt"
    : > "$TRACE"; : > "$PARITY_COMPAT_TRACE"
    run > "$repo/out"
    [[ "$(cat "$TRACE")" == $'stock\ncandidate' && "$(cat "$PARITY_COMPAT_TRACE")" == scan ]]
    grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
done
# Two compatible runtime expectations still perform their two checks.
printf '// DIFF_EXPECT_EXIT: 3\n// DIFF_EXPECT_STDERR_EMPTY\nfun main() {}\n' > "$repo/probe.kt"
export RUNTIME_EXIT=3 FAIL_READ=0
: > "$TRACE"; : > "$PARITY_COMPAT_TRACE"
run > "$repo/out"
[[ "$(cat "$PARITY_COMPAT_TRACE")" == $'scan\nscan' ]]
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
# The full-source marker discovery must reject late claims before compiling,
# including a duplicate outside an otherwise valid eight-line header.
export FAIL_READ=0 RUNTIME_STDERR=''
reject_exit_header() {
    : > "$TRACE"; rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" ]] || {
        echo "Late or duplicate exit expectation accepted (exit $rc)" >&2
        cat "$repo/out" >&2
        exit 1
    }
    grep -F 'expected one DIFF_EXPECT_EXIT header' "$repo/out"
}
export RUNTIME_EXIT=0
printf '\n\n\n\n\n\n\n\n// DIFF_EXPECT_EXIT: 3\nfun main() {}\n' > "$repo/probe.kt"
reject_exit_header
printf '\n\n\n\n\n\n\n\n// DIFF_EXPECT_EXIT:\nfun main() {}\n' > "$repo/probe.kt"
reject_exit_header
export RUNTIME_EXIT=3
printf '// DIFF_EXPECT_EXIT: 3\n\n\n\n\n\n\n\n// DIFF_EXPECT_EXIT: 3\nfun main() {}\n' > "$repo/probe.kt"
reject_exit_header
# A valid eighth-line claim is still accepted. A similar identifier is
# ordinary source text and must not be mistaken for this marker.
printf '\n\n\n\n\n\n\n// DIFF_EXPECT_EXIT: 3\nfun main() {}\n' > "$repo/probe.kt"
: > "$TRACE"
run > "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
export RUNTIME_EXIT=0
printf '\n\n\n\n\n\n\n\n// DIFF_EXPECT_EXITED: 3\nfun main() {}\n' > "$repo/probe.kt"
: > "$TRACE"
run > "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
unset RUNTIME_EXIT
echo 'Kotlin runtime expectation read status verified'
