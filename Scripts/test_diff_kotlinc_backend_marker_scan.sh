#!/usr/bin/env bash
# Unreadable marker metadata is neither an included nor an excluded case.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/cases" "$repo/jar/META-INF" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'Manifest-Version: 1.0\nMain-Class: HelloKt\n\n' > "$repo/jar/META-INF/MANIFEST.MF"
printf mock > "$repo/jar/HelloKt.class" # mocked Java only; entry must exist
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF HelloKt.class)
printf '// DIFF_JVM\n// DIFF_SKIP_NATIVE\nfun main() {}\n' > "$repo/cases/a.kt"
printf '// DIFF_JVM\nfun main() {}\n' > "$repo/cases/b.kt"
export REAL_GREP="$(command -v grep)" PATH="$repo/bin:$PATH" TRACE="$repo/calls" MOCK_JAR="$repo/mock.jar" SCAN_COUNT="$repo/scan-count"
export COROUTINE_SCAN_TRACE="$repo/coroutine-scan"
unset FAIL_COROUTINES_PATH
cat > "$repo/bin/grep" <<'GREP'
#!/usr/bin/env bash
if [[ "$FAIL_SCAN" != 0 && "$*" == *"/a.kt"* && ( "$*" == *DIFF_SKIP_NATIVE* || "$*" == *'DIFF_JVM('* ) ]]; then
    if [[ "$FAIL_SCAN" == 1 || -e "$SCAN_COUNT" ]]; then
        exit 2
    fi
    : > "$SCAN_COUNT"
fi
if [[ "$*" == *'kotlinx\.coroutines'* ]]; then
    for arg do file="$arg"; done
    printf '%s\n' "$file" >> "$COROUTINE_SCAN_TRACE"
    if [[ "${FAIL_COROUTINES_PATH:-}" == "$file" ]]; then
        echo "injected failed coroutine source read" >&2
        exit 2
    fi
fi
exec "$REAL_GREP" "$@"
GREP
# Observe only the redundant backend-name conversion, not the unrelated
# manifest normalization via tr -d.
export REAL_TR="$(command -v tr)" MARKER_TR_TRACE="$repo/marker-tr"
cat > "$repo/bin/tr" <<'TR'
#!/usr/bin/env bash
if [[ "$*" == '[:lower:] [:upper:]' ]]; then
    echo conversion >> "$MARKER_TR_TRACE"
fi
exec "$REAL_TR" "$@"
TR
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
        else printf '#!/usr/bin/env bash\nprintf "OK\\n"\n' > "$2"; chmod +x "$2"; fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf 'OK\n'
TOOL
cat > "$repo/bin/curl" <<'TOOL'
#!/usr/bin/env bash
echo dependency-download >> "$TRACE"
exit 88
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib" DIFF_JVM_STDLIB_JAR="$repo/mock.jar"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/cases"; }
for backend in native jvm; do
    export DIFF_BACKEND="$backend" FAIL_SCAN=1
    : > "$TRACE"
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 ]]
        if [[ "$backend" == native ]]; then grep -F 'Summary: total=2 failed=0 passed=2' "$repo/out"
        else grep -F 'Summary: total=1 failed=0 passed=1 xfailed=0 skipped=1' "$repo/out"; fi
    else
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F 'could not scan backend case marker' "$repo/err"
    fi
    export FAIL_SCAN=2
    rm -f "$SCAN_COUNT"
    : > "$TRACE"
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 ]]
    else
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F 'could not scan backend case marker' "$repo/err"
    fi
    export FAIL_SCAN=0
    : > "$TRACE"
    run > "$repo/out"
    if [[ "$backend" == native ]]; then grep -F 'Summary: total=1 failed=0 passed=1 xfailed=0 skipped=1' "$repo/out"
    else grep -F 'Summary: total=2 failed=0 passed=2' "$repo/out"; fi
done
# Check Wasm selection without reaching the compiler: the selected case
# reaches the invalid explicit artifact gate, while the unmarked case skips.
export DIFF_BACKEND=wasm FAIL_SCAN=0 DIFF_WASM_STDLIB="$repo/stdlib.kklib"
printf '// DIFF_WASM: selected\nfun main() {}\n' > "$repo/wasm.kt"
for file in "$repo/wasm.kt" "$repo/cases/b.kt"; do
    : > "$TRACE"
    rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$file" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" ]]
    if [[ "$file" == "$repo/wasm.kt" ]]; then
        grep -F 'Invalid WASM stdlib artifact' "$repo/err"
    else
        grep -F 'No cases selected for DIFF_BACKEND=wasm' "$repo/err"
    fi
done
[[ ! -s "$MARKER_TR_TRACE" ]] || {
    echo 'Unexpected backend marker case-conversion subprocess' >&2
    exit 1
}
# Only scan selected files for coroutine prerequisites, stop on a read
# failure before any compiler/dependency provisioning, and preserve the
# existing short circuit after the first import is found.
mkdir "$repo/coroutine-cases"
first="$repo/coroutine-cases/a.kt"
second="$repo/coroutine-cases/b.kt"
printf '// DIFF_JVM\n// DIFF_WASM\nimport kotlinx.coroutines.*\nfun main() {}\n' > "$first"
printf '// DIFF_JVM\n// DIFF_WASM\nfun main() {}\n' > "$second"
unselected="$repo/unselected.kt"
printf '// DIFF_SKIP_NATIVE\nimport kotlinx.coroutines.*\nfun main() {}\n' > "$unselected"
for backend in native jvm wasm; do
    # A read failure must stop before even considering dependency downloads.
    unset KOTLINC_CLASSPATH
    export DIFF_BACKEND="$backend" FAIL_COROUTINES_PATH="$first"
    : > "$TRACE"; : > "$COROUTINE_SCAN_TRACE"
    rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$first" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" ]] || {
        printf 'Coroutine read failure accepted or compiler invoked for %s (exit %s)\n' "$backend" "$rc" >&2
        exit 1
    }
    grep -F 'could not scan coroutine dependency marker' "$repo/err"
    [[ "$(cat "$COROUTINE_SCAN_TRACE")" == "$first" ]]

    export FAIL_COROUTINES_PATH="$unselected"
    : > "$TRACE"; : > "$COROUTINE_SCAN_TRACE"
    rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$unselected" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 && ! -s "$TRACE" && ! -s "$COROUTINE_SCAN_TRACE" ]]
    grep -F "No cases selected for DIFF_BACKEND=$backend" "$repo/err"

    # An explicit classpath avoids all downloads for positive cases.
    export KOTLINC_CLASSPATH="$repo/mock.jar"
    # Once the first import is recognized, the second source is not scanned
    # for this prerequisite, even if its scan would fail.
    export FAIL_COROUTINES_PATH="$second"
    : > "$TRACE"; : > "$COROUTINE_SCAN_TRACE"
    rc=0
    bash "$repo/Scripts/diff_kotlinc.sh" "$repo/coroutine-cases" > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$(cat "$COROUTINE_SCAN_TRACE")" == "$first" ]]
    if [[ "$backend" == wasm ]]; then
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F 'Invalid WASM stdlib artifact' "$repo/err"
    else
        [[ "$rc" == 0 ]]
        grep -F 'Summary: total=2 failed=0 passed=2' "$repo/out"
    fi
done
# The strict own-reference mode deliberately bypasses coroutine discovery.
own="$repo/own-reference.kt"
printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference\nimport kotlinx.coroutines.*\nfun main() {}\n' > "$own"
export DIFF_BACKEND=jvm FAIL_COROUTINES_PATH="$own"
: > "$COROUTINE_SCAN_TRACE"
bash "$repo/Scripts/diff_kotlinc.sh" "$own" > "$repo/out" 2> "$repo/err" || :
[[ ! -s "$COROUTINE_SCAN_TRACE" ]]
unset FAIL_COROUTINES_PATH KOTLINC_CLASSPATH
echo 'Kotlin backend marker scan status verified'
