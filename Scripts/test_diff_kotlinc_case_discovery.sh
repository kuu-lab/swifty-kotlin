#!/usr/bin/env bash
# A partial directory result must not become a successful differential run.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/cases with spaces/compile_fail" "$repo/empty" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
for f in a b; do printf 'fun broken(): Int = "invalid"\n' > "$repo/cases with spaces/compile_fail/$f.kt"; done
export REAL_FIND="$(command -v find)" REAL_SORT="$(command -v sort)"
export ROOT_FIXTURE="$repo" PATH="$repo/bin:$PATH" TRACE="$repo/calls"
cat > "$repo/bin/find" <<'FIND'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == find ]]; then
    printf '%s\n' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    exit 17
fi
exec "$REAL_FIND" "$@"
FIND
cat > "$repo/bin/sort" <<'SORT'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == sort ]]; then
    cat >/dev/null
    printf '%s\n' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    exit 18
fi
exec "$REAL_SORT" "$@"
SORT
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
echo unexpected-java >> "$TRACE"
exit 93
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=native DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$1"; }
for stage in find sort; do
    export FAIL_STAGE="$stage"
    : > "$TRACE"
    rc=0
    run "$repo/cases with spaces" > "$repo/out" 2> "$repo/err" || rc=$?
    if [[ ${1:-} == old-witness ]]; then
        [[ "$rc" == 0 && "$(cat "$TRACE")" == $'stock\ncandidate' ]]
        grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
    else
        [[ "$rc" == 1 && ! -s "$TRACE" ]]
        grep -F 'Failed to discover .kt cases' "$repo/err"
    fi
done
export FAIL_STAGE=none
: > "$TRACE"
run "$repo/cases with spaces" > "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate\nstock\ncandidate' ]]
grep -F 'Summary: total=2 failed=0 passed=2' "$repo/out"
: > "$TRACE"
rc=0
run "$repo/empty" > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 && ! -s "$TRACE" ]]
grep -F 'No .kt files found' "$repo/err"
export FAIL_STAGE=find
run "$repo/cases with spaces/compile_fail/a.kt" > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
echo 'Kotlin differential directory discovery status verified'
