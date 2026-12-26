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
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF)
export REAL_GREP="$(command -v grep)" REAL_SED="$(command -v sed)" PATH="$repo/bin:$PATH"
export MOCK_JAR="$repo/mock.jar" TRACE="$repo/calls" SED_COUNT="$repo/sed-count"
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
case "$FAIL_READ" in
    stderr) [[ "$*" != *DIFF_EXPECT_STDERR_EMPTY* ]] || exit 2 ;;
    parity-count)
        [[ "$*" != *-Ec*DIFF_JVM_RUNTIME_PARITY* ]] || exit 2
        ;;
esac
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
echo 'Kotlin runtime expectation read status verified'
