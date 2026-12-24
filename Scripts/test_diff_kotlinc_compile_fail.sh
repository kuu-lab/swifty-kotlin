#!/usr/bin/env bash
# A negative source fixture must not pass just because a compiler crashed.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/compile_fail" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'fun broken(): Int = "invalid"\n' > "$repo/compile_fail/probe.kt"

cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
set -eu
echo stock >> "$DIFF_TEST_CALLS"
case "${DIFF_TEST_STOCK_EXIT:-1}" in
    signal) kill -TERM "$$" ;;
    *) printf 'error: invalid source\n' >&2; exit "$DIFF_TEST_STOCK_EXIT" ;;
esac
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
set -eu
echo candidate >> "$DIFF_TEST_CALLS"
case "${DIFF_TEST_CANDIDATE_EXIT:-1}" in
    signal) kill -TERM "$$" ;;
    *) printf 'error: invalid source\n' >&2; exit "$DIFF_TEST_CANDIDATE_EXIT" ;;
esac
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
echo unexpected-java >> "$DIFF_TEST_CALLS"
exit 93
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=native DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib" DIFF_TEST_CALLS="$repo/calls"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() {
    : > "$DIFF_TEST_CALLS"
    DIFF_TEST_STOCK_EXIT="$1" DIFF_TEST_CANDIDATE_EXIT="$2" \
        bash "$repo/Scripts/diff_kotlinc.sh" "$repo/compile_fail/probe.kt"
}
assert_both_compilers() {
    [[ "$(cat "$DIFF_TEST_CALLS")" == $'stock\ncandidate' ]]
}

output="$(run 1 1 2>&1)"
grep -Fq 'Summary: total=1 failed=0 passed=1' <<< "$output"
assert_both_compilers

reject() {
    local stock="$1" candidate="$2" expected_stock="$3" expected_candidate="$4" output
    if output="$(run "$stock" "$candidate" 2>&1)"; then
        printf 'unexpected compile-fail PASS: stock=%s candidate=%s\n%s\n' "$stock" "$candidate" "$output" >&2
        return 1
    fi
    grep -Fq "compile acceptance: kotlinc=$expected_stock kswiftc=$expected_candidate" <<< "$output"
    grep -Fq 'Summary: total=1 failed=1 passed=0' <<< "$output"
    assert_both_compilers
}

# Real SIGTERM of a controlled compiler subprocess (shell exit status 143).
reject 1 signal 1 143
reject signal 1 143 1
reject signal signal 143 143
# Exit0 is accidental acceptance. 2/3 are non-compilation-error Kotlin
# statuses; 124–127 and 128+ statuses cover timeouts, launch and signal errors.
for status in 0 2 3 124 125 126 127 130 133 134 137 139 143; do
    reject 1 "$status" 1 "$status"
    reject "$status" 1 "$status" 1
done
reject 0 0 0 0
reject 2 2 2 2
reject 137 137 137 137
echo 'PASS: negative source fixtures accept only both compiler error statuses'
