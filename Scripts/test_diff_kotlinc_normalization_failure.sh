#!/usr/bin/env bash
# Failed stdout normalization cannot turn distinct outputs into a parity pass.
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
printf 'fun main() {}\n' > "$repo/probe.kt"
export REAL_TR="$(command -v tr)" PATH="$repo/bin:$PATH" MOCK_JAR="$repo/mock.jar"
cat > "$repo/bin/tr" <<'TR'
#!/usr/bin/env bash
set -euo pipefail
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
cat > "$tmp"
if [[ "$*" == '-d \r' ]]; then
    if [[ "$FAIL_NORMALIZE" != 0 && "$(cat "$tmp")" == REFERENCE ]] ||
       [[ "$FAIL_NORMALIZE" == 1 && "$(cat "$tmp")" == CANDIDATE ]]; then
        exit 42
    fi
fi
"$REAL_TR" "$@" < "$tmp"
TR
cat > "$repo/bin/kotlinc" <<'TOOL'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -d ]]; then cp "$MOCK_JAR" "$2"; exit 0; fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/compiler" <<'TOOL'
#!/usr/bin/env bash
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
        cat > "$2" <<'PROGRAM'
#!/usr/bin/env bash
printf '%b' "$CANDIDATE_OUTPUT"
PROGRAM
        chmod +x "$2"
        if [[ "${FAIL_DIFF_SETUP:-0}" == 1 ]]; then
            mkdir "$(dirname "$2")/stdout.diff"
        fi
        exit 0
    fi
    shift
done
exit 2
TOOL
cat > "$repo/bin/java" <<'TOOL'
#!/usr/bin/env bash
printf '%b' "$REFERENCE_OUTPUT"
TOOL
chmod +x "$repo/bin/"*
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc" JAVA_BIN="$repo/bin/java"
export DIFF_BACKEND=native DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib"
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH
run() { bash "$repo/Scripts/diff_kotlinc.sh" "$repo/probe.kt"; }
export FAIL_NORMALIZE=1 REFERENCE_OUTPUT='REFERENCE\n' CANDIDATE_OUTPUT='CANDIDATE\n'
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
if [[ ${1:-} == old-witness ]]; then
    [[ "$rc" == 0 ]]
    grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
else
    [[ "$rc" == 1 ]]
    grep -F 'could not normalize runtime stdout' "$repo/out"
    grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
fi
export FAIL_NORMALIZE=0
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
grep -F 'Summary: total=1 failed=1 passed=0' "$repo/out"
printf '// XFAIL: documented mismatch\nfun main() {}\n' > "$repo/probe.kt"
export FAIL_NORMALIZE=2
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
if [[ ${1:-} == old-witness ]]; then
    [[ "$rc" == 0 ]]
    grep -F 'xfailed=1' "$repo/out"
else
    [[ "$rc" == 1 ]]
    grep -F 'could not normalize runtime stdout' "$repo/out"
    grep -F 'xfailed=0' "$repo/out"
fi
export FAIL_NORMALIZE=0
run > "$repo/out"
grep -F 'xfailed=1' "$repo/out"
printf 'fun main() {}\n' > "$repo/probe.kt"
export REFERENCE_OUTPUT='SAME\r\n' CANDIDATE_OUTPUT='SAME\n'
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1' "$repo/out"
# The actual diff process must run for an output mismatch to count as
# an expected failure. A failed output redirection is not diff exit 1.
export REAL_DIFF="$(command -v diff)" DIFF_TRACE="$repo/diff-trace"
cat > "$repo/bin/diff" <<'DIFF'
#!/usr/bin/env bash
printf 'diff\n' >> "$DIFF_TRACE"
if [[ "${FAIL_DIFF_SCAN:-0}" == 1 ]]; then exit 2; fi
exec "$REAL_DIFF" "$@"
DIFF
chmod +x "$repo/bin/diff"
printf '// XFAIL: documented mismatch\nfun main() {}\n' > "$repo/probe.kt"
export REFERENCE_OUTPUT='REFERENCE\n' CANDIDATE_OUTPUT='CANDIDATE\n' FAIL_DIFF_SETUP=1
: > "$DIFF_TRACE"
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ ! -s "$DIFF_TRACE" ]]
if [[ "$rc" != 1 ]]; then cat "$repo/out" "$repo/err"; echo "unexpected diff setup exit: $rc"; exit 1; fi
grep -F 'could not open runtime stdout diff log' "$repo/out"
grep -F 'Summary: total=1 failed=1 passed=0 xfailed=0' "$repo/out"
export FAIL_DIFF_SETUP=0
run > "$repo/out"
grep -F 'xfailed=1' "$repo/out"
[[ "$(cat "$DIFF_TRACE")" == diff ]]
export FAIL_DIFF_SCAN=1
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
grep -F 'Summary: total=1 failed=1 passed=0 xfailed=0' "$repo/out"
export FAIL_DIFF_SCAN=0 CANDIDATE_OUTPUT='REFERENCE\n'
rc=0
run > "$repo/out" 2> "$repo/err" || rc=$?
[[ "$rc" == 1 ]]
grep -F 'XPASS' "$repo/out"
printf 'fun main() {}\n' > "$repo/probe.kt"
run > "$repo/out"
grep -F 'Summary: total=1 failed=0 passed=1 xfailed=0' "$repo/out"
echo 'Kotlin differential stdout normalization status verified'
