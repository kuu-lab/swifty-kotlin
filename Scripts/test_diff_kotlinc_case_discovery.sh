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
export ROOT_FIXTURE="$repo" PATH="$repo/bin:$PATH" TRACE="$repo/calls" ARG_TRACE="$repo/args"
cat > "$repo/bin/find" <<'FIND'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == find ]]; then
    if [[ "${@: -1}" == -print0 ]]; then
        printf '%s\0' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    else
        printf '%s\n' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    fi
    exit 17
fi
exec "$REAL_FIND" "$@"
FIND
cat > "$repo/bin/sort" <<'SORT'
#!/usr/bin/env bash
if [[ "$FAIL_STAGE" == truncated ]]; then
    cat >/dev/null
    printf '%s' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    exit 0
fi
if [[ "$FAIL_STAGE" == sort ]]; then
    cat >/dev/null
    if [[ "${1:-}" == -z ]]; then
        printf '%s\0' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    else
        printf '%s\n' "$ROOT_FIXTURE/cases with spaces/compile_fail/a.kt"
    fi
    exit 18
fi
exec "$REAL_SORT" "$@"
SORT
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
echo stock >> "$TRACE"
for arg; do
    if [[ "$arg" == *.kt ]]; then
        printf '%s\0' "$arg" >> "$ARG_TRACE"
        if grep -Fq 'fun actual()' "$arg"; then exit 0; fi
    fi
done
printf 'error: invalid source\n' >&2
exit 1
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
echo candidate >> "$TRACE"
for arg; do
    if [[ "$arg" == *.kt ]]; then
        printf '%s\0' "$arg" >> "$ARG_TRACE"
        if grep -Fq 'fun actual()' "$arg"; then exit 0; fi
    fi
done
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
stages=(find sort)
if [[ ${1:-} != old-witness ]]; then stages+=(truncated); fi
for stage in "${stages[@]}"; do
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
: > "$ARG_TRACE"
run "$repo/cases with spaces" > "$repo/out"
[[ "$(cat "$TRACE")" == $'stock\ncandidate\nstock\ncandidate' ]]
grep -F 'Summary: total=2 failed=0 passed=2' "$repo/out"
printf '%s\0' "$repo/cases with spaces/compile_fail/a.kt" "$repo/cases with spaces/compile_fail/a.kt" \
    "$repo/cases with spaces/compile_fail/b.kt" "$repo/cases with spaces/compile_fail/b.kt" > "$repo/expected"
cmp "$repo/expected" "$ARG_TRACE"
: > "$TRACE"
rc=0
run "$repo/empty" > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 && ! -s "$TRACE" ]]
grep -F 'No .kt files found' "$repo/err"
export FAIL_STAGE=find
run "$repo/cases with spaces/compile_fail/a.kt" > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
if [[ ${1:-} == old-witness ]]; then exit 0; fi
# Preserve C byte ordering and literal bytes for existing unusual names.
export FAIL_STAGE=none
ordinary_dir="$repo/ordinary/compile_fail"
mkdir -p "$ordinary_dir"
ordinary_names=($'a\tb.kt' 'a\b.kt' '日本.kt')
for name in "${ordinary_names[@]}"; do
    printf 'fun broken(): Int = "invalid"\n' > "$ordinary_dir/$name"
done
: > "$ARG_TRACE"
run "$repo/ordinary" > "$repo/out"
: > "$repo/expected"
for name in "${ordinary_names[@]}"; do
    printf '%s\0' "$ordinary_dir/$name" "$ordinary_dir/$name" >> "$repo/expected"
done
cmp "$repo/expected" "$ARG_TRACE"
grep -F 'Summary: total=3 failed=0 passed=3' "$repo/out"
# Both newline-free aliases exist, but only the requested directory's paths
# may run. The actual LF path is a compile_fail case that deliberately accepts.
export FAIL_STAGE=none
lf_dir="$repo/cases with spaces/compile_fail/"$'a.kt\nx/compile_fail'
mkdir -p "$lf_dir" "$repo/x/compile_fail"
printf 'fun actual(): Int = 42\n' > "$lf_dir/b.kt"
printf 'fun broken(): Int = "invalid"\n' > "$repo/x/compile_fail/b.kt"
: > "$TRACE"
: > "$ARG_TRACE"
rc=0
(cd "$repo" && run "$repo/cases with spaces") > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
printf '%s\0' "$repo/cases with spaces/compile_fail/a.kt" "$repo/cases with spaces/compile_fail/a.kt" \
    "$lf_dir/b.kt" "$lf_dir/b.kt" \
    "$repo/cases with spaces/compile_fail/b.kt" "$repo/cases with spaces/compile_fail/b.kt" > "$repo/expected"
cmp "$repo/expected" "$ARG_TRACE"
grep -F 'Summary: total=3 failed=1 passed=2' "$repo/out"
# Explicit LF-containing paths must bypass discovery, still running exactly
# the requested case and preserving the compile-failure outcome.
export FAIL_STAGE=find
: > "$ARG_TRACE"
rc=0
run "$lf_dir/b.kt" > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
printf '%s\0' "$lf_dir/b.kt" "$lf_dir/b.kt" > "$repo/expected"
cmp "$repo/expected" "$ARG_TRACE"
grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
echo 'Kotlin differential directory discovery status and literal path identity verified'
