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
(cd "$repo/jar" && zip -q "$repo/mock.jar" META-INF/MANIFEST.MF)
printf '// DIFF_JVM\n// DIFF_SKIP_NATIVE\nfun main() {}\n' > "$repo/cases/a.kt"
printf '// DIFF_JVM\nfun main() {}\n' > "$repo/cases/b.kt"
export REAL_GREP="$(command -v grep)" PATH="$repo/bin:$PATH" TRACE="$repo/calls" MOCK_JAR="$repo/mock.jar" SCAN_COUNT="$repo/scan-count"
cat > "$repo/bin/grep" <<'GREP'
#!/usr/bin/env bash
if [[ "$FAIL_SCAN" != 0 && "$*" == *"/a.kt"* && ( "$*" == *DIFF_SKIP_NATIVE* || "$*" == *'DIFF_JVM('* ) ]]; then
    if [[ "$FAIL_SCAN" == 1 || -e "$SCAN_COUNT" ]]; then
        exit 2
    fi
    : > "$SCAN_COUNT"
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
echo 'Kotlin backend marker scan status verified'
