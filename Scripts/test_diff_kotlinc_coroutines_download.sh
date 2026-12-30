#!/usr/bin/env bash
# A rate-limited coroutines jar download is retried instead of ending the run.
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
repo="$(mktemp -d)"
repo="$(cd "$repo" && pwd -P)"
trap 'rm -rf "$repo"' EXIT
mkdir -p "$repo/Scripts" "$repo/bin" "$repo/cases" "$repo/stdlib.kklib"
cp "$scripts/diff_kotlinc.sh" "$repo/Scripts/"
printf '{}\n' > "$repo/stdlib.kklib/manifest.json"
printf 'import kotlinx.coroutines.runBlocking\nfun main() {}\n' > "$repo/cases/a.kt"

cat > "$repo/bin/curl" <<'TOOL'
#!/usr/bin/env bash
echo curl >> "$TRACE"
while [[ $# -gt 0 ]]; do
    if [[ "$1" == -o ]]; then output="$2"; shift; fi
    shift
done
printf 'partial' > "$output"
[[ "$(grep -c curl "$TRACE")" -gt "$CURL_FAILURES" ]] || exit 22
TOOL
printf '#!/usr/bin/env bash\n' > "$repo/bin/sleep"
printf '#!/usr/bin/env bash\nexit 2\n' > "$repo/bin/kotlinc"
printf '#!/usr/bin/env bash\nexit 2\n' > "$repo/bin/compiler"
chmod +x "$repo/bin/"*

export PATH="$repo/bin:$PATH" TRACE="$repo/calls"
export KSWIFTC="$repo/bin/compiler" KOTLINC="$repo/bin/kotlinc"
export DIFF_STDLIB_LIBRARY="$repo/stdlib.kklib" KOTLINC_COROUTINES_JAR="$repo/coroutines.jar"
export DIFF_BACKEND=native
unset DIFF_KSWIFTC_FLAGS KOTLINC_CLASSPATH

run() {
    : > "$TRACE"
    rm -f "$KOTLINC_COROUTINES_JAR"
    rc=0
    CURL_FAILURES="$1" bash "$repo/Scripts/diff_kotlinc.sh" "$repo/cases" > "$repo/out" 2> "$repo/err" || rc=$?
}

# Two failures, then success: the download reaches the checksum gate.
run 2
[[ "$(grep -c curl "$TRACE")" == 3 ]]
grep -F 'Coroutines jar checksum mismatch' "$repo/err"

run 100
[[ "$rc" == 1 && "$(grep -c curl "$TRACE")" == 6 && ! -e "$KOTLINC_COROUTINES_JAR" ]]
grep -F 'Could not download the coroutines jar after 6 attempts' "$repo/err"
echo PASS
