#!/usr/bin/env bash
# A shell setup or redirection error is not compiler diagnostic exit status 1.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/compile_fail" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'fun broken(): Int = "invalid"\n' > "$repo/compile_fail/probe.kt"
export REAL_MKDIR="$(command -v mkdir)" PATH="$repo/bin:$PATH" TRACE="$repo/calls"
cat > "$repo/bin/mkdir" <<'MKDIR'
#!/usr/bin/env bash
set -euo pipefail
if [[ "$*" == *kswiftk-diff.*/* ]]; then
    dir="${@: -1}"
    case "$FAIL_SETUP" in
        directory) exit 13 ;;
        reference) "$REAL_MKDIR" -p "$dir/reference-compile.out"; exit 0 ;;
        candidate) "$REAL_MKDIR" -p "$dir/candidate-compile.out"; exit 0 ;;
        both) "$REAL_MKDIR" -p "$dir/reference-compile.out" "$dir/candidate-compile.out"; exit 0 ;;
    esac
fi
exec "$REAL_MKDIR" "$@"
MKDIR
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
echo stock >> "$TRACE"
printf 'error: invalid source\n' >&2
exit 1
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
echo candidate >> "$TRACE"
printf 'error: invalid source\n' >&2
exit 1
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
exit 93
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=native DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/compile_fail/probe.kt"; }
for stage in directory reference candidate both; do
    export FAIL_SETUP="$stage"
    : > "$TRACE"
    rc=0
    run > "$repo/out" 2> "$repo/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 ]]
        grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
        case "$stage" in
            directory|both) [[ ! -s "$TRACE" ]] ;;
            reference) [[ "$(cat "$TRACE")" == candidate ]] ;;
            candidate) [[ "$(cat "$TRACE")" == stock ]] ;;
        esac
    else
        [[ "$rc" == 1 ]]
        grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
        case "$stage" in
            directory) grep -F 'could not create case work directory' "$repo/out"; [[ ! -s "$TRACE" ]] ;;
            reference|both) grep -F 'could not open reference compile logs' "$repo/out"; [[ ! -s "$TRACE" ]] ;;
            candidate) grep -F 'could not open candidate compile logs' "$repo/out"; [[ "$(cat "$TRACE")" == stock ]] ;;
        esac
    fi
done
export FAIL_SETUP=none
: > "$TRACE"
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate' ]]
echo 'Kotlin compile-fail log setup distinguished from compiler rejection'
