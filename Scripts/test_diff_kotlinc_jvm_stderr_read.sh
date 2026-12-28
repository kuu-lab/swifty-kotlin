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
selected=0
if [[ "$BAD_STDERR" == reference.jar && "$*" == *'/reference.jar:'* ]] ||
   [[ "$BAD_STDERR" == candidate && "$*" == *'/candidate HelloKt'* ]]; then
    selected=1
fi
kind=none
if [[ "$selected" == 1 ]]; then kind="${BAD_KIND:-text}"; fi
if [[ "$kind" == before ]]; then printf '\0' >&2; fi
if [[ ${JAVA_TOOL_OPTIONS+x} ]]; then
    case "$kind" in
        embedded) printf 'Picked up JAVA\0_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2 ;;
        missing-newline) printf 'Picked up JAVA_TOOL_OPTIONS: %s' "$JAVA_TOOL_OPTIONS" >&2 ;;
        wrong-note) printf 'Picked up JAVA_TOOL_OPTIONS: wrong\n' >&2 ;;
        duplicate) printf 'Picked up JAVA_TOOL_OPTIONS: %s\nPicked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" "$JAVA_TOOL_OPTIONS" >&2 ;;
        *) printf 'Picked up JAVA_TOOL_OPTIONS: %s\n' "$JAVA_TOOL_OPTIONS" >&2 ;;
    esac
fi
case "$kind" in
    text) printf 'actual program stderr\n' >&2 ;;
    after) printf '\0' >&2 ;;
    extra-newline) printf '\n' >&2 ;;
esac
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=jvm DIFF_JVM_STDLIB_JAR='' DIFF_KSWIFTC_FLAGS='' KOTLINC_CLASSPATH=''
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
export BAD_KIND=text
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
if [[ ${1:-} == old-witness ]]; then exit 0; fi
# A complete launcher note is allowed; any other actual program bytes are not.
# NUL must not disappear during command substitution at any position.
for stage in reference.jar candidate; do
    for kind in before embedded after missing-newline wrong-note duplicate extra-newline; do
        export BAD_STDERR="$stage" BAD_KIND="$kind"
        rc=0
        run > "$repo/out" 2> "$repo/err" || rc=$?
        [[ "$rc" == 1 ]]
        grep -aFq 'unexpected stderr' "$repo/out"
        printf 'PASS unexpected stderr: %s %s\n' "$stage" "$kind"
    done
done
unset JAVA_TOOL_OPTIONS
for stage in reference.jar candidate; do
    export BAD_STDERR="$stage" BAD_KIND=after
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    [[ "$rc" == 1 ]]
    grep -aFq 'unexpected stderr' "$repo/out"
    printf 'PASS unexpected NUL-only stderr: %s\n' "$stage"
done
# No launcher options and truly empty program stderr still pass.
export BAD_STDERR=none
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
echo 'Strict JVM stderr read status and exact binary identity verified'
