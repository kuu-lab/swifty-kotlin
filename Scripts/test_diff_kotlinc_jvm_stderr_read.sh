#!/usr/bin/env bash
# Strict JVM runtime parity cannot accept an unreadable stderr stream.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/lib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
touch "$repo/lib/kotlin-stdlib.jar" "$repo/lib/kotlin-reflect.jar"
printf '// DIFF_JVM\n// DIFF_JVM_RUNTIME_PARITY: standalone-class\nfun main() {}\n' > "$repo/probe.kt"
export REAL_CAT="$(command -v cat)" PATH="$repo/bin:$PATH" JAVA_TOOL_OPTIONS='-Dfixture=on'
cat > "$repo/bin/cat" <<'CAT'
#!/usr/bin/env bash
if [[ "${1:-}" == */"$FAIL_READ".err && "$FAIL_READ" != none ]]; then
    exit 2
fi
exec "$REAL_CAT" "$@"
CAT
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
exit 0
TOOL
cp "$repo/bin/compiler" "$repo/bin/kotlinc"
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf 'OK\n'
printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2
if [[ "$BAD_STDERR" == reference.jar && "$*" == *'/reference.jar:'* ]] ||
   [[ "$BAD_STDERR" == candidate && "$*" == *'/candidate HelloKt'* ]]; then
    printf 'actual program stderr\n' >&2
fi
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR='' DIFF_KSWIFTC_FLAGS='' KOTLINC_CLASSPATH=''
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
for stage in reference.jar candidate; do
    export FAIL_READ="$stage" BAD_STDERR="$stage"
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 ]]
        grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
    else
        [[ "$rc" == 1 ]]
        grep -F 'could not read JVM runtime stderr' "$repo/err"
        grep -F 'unexpected stderr' "$repo/out"
    fi
done
export FAIL_READ=none BAD_STDERR=candidate
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
grep -F 'unexpected stderr' "$repo/out"
export BAD_STDERR=none
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
echo 'Strict JVM stderr read status verified'
