#!/usr/bin/env bash
# A failed build-log capture is not a retryable Swift compiler signal.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/bin" "$tmp/logs"
cp "$script_dir/build_swift_tests.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export REAL_TEE="$(command -v tee)" REAL_GREP="$(command -v grep)"
export PATH="$tmp/bin:$PATH" BUILD_TRACE="$tmp/build-trace" TEE_TRACE="$tmp/tee-trace"
export SCAN_TRACE="$tmp/scan-trace" TMPDIR="$tmp/logs"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_CAS_PATH="$tmp/cas"
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_TEST_BUILD_TARGETS SWIFT_BUILD_DEFAULT_PRODUCTS
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
set -euo pipefail
if [[ -s "$BUILD_TRACE" ]]; then
    echo retry >> "$BUILD_TRACE"
    exit 0
fi
echo first >> "$BUILD_TRACE"
printf '%s\n' "$FIRST_OUTPUT"
exit "$FIRST_STATUS"
SWIFT
cat > "$tmp/bin/tee" <<'TEE'
#!/usr/bin/env bash
set -euo pipefail
"$REAL_TEE" "$@"
if [[ "$TEE_STATUS" != 0 && ! -s "$TEE_TRACE" ]]; then
    echo failed >> "$TEE_TRACE"
    if [[ "$TEE_STATUS" == signal ]]; then
        # Exercise a real signal on this owned fixture process only.
        ulimit -c 0
        kill -SEGV "$$"
    fi
    exit "$TEE_STATUS"
fi
echo complete >> "$TEE_TRACE"
TEE
cat > "$tmp/bin/grep" <<'GREP'
#!/usr/bin/env bash
if [[ "$1" == -q && "$2" == 'turn off caching' ]]; then echo scan >> "$SCAN_TRACE"; fi
exec "$REAL_GREP" "$@"
GREP
chmod +x "$tmp/bin/"*
run() {
    local expected="$1" builds="$2" tees="$3" scans="$4" rc=0
    : > "$BUILD_TRACE"; : > "$TEE_TRACE"; : > "$SCAN_TRACE"
    bash "$tmp/Scripts/build_swift_tests.sh" --build-system swiftbuild -j 2 > "$tmp/output" 2>&1 || rc=$?
    [[ "$rc" == "$expected" ]] || { cat "$tmp/output"; echo "unexpected exit: $rc"; exit 1; }
    [[ "$(cat "$BUILD_TRACE")" == "$builds" ]]
    [[ "$(cat "$TEE_TRACE")" == "$tees" ]]
    [[ "$(wc -l < "$SCAN_TRACE")" -eq "$scans" ]]
    [[ -z "$(find "$TMPDIR" -name 'kswiftk_build_swift_tests_*.log' -print)" ]]
}
export SWIFT_ENABLE_COMPILE_CACHE=1 FIRST_OUTPUT='ordinary compile failure' FIRST_STATUS=7
for status in 132 138 139 signal 19; do
    export TEE_STATUS="$status"
    expected="$status"; [[ "$status" != signal ]] || expected=139
    run "$expected" first failed 0
    grep -Fq "unable to capture Swift build output (tee exit $expected)" "$tmp/output"
    ! grep -Fq 'retrying...' "$tmp/output"
done
export FIRST_STATUS=0 FIRST_OUTPUT='build successful' TEE_STATUS=139
run 139 first failed 0
# Real Swift statuses still determine retry when capture succeeds.
export TEE_STATUS=0 FIRST_OUTPUT='compiler signal'
for status in 132 138 139; do
    export FIRST_STATUS="$status"
    run 0 $'first\nretry' $'complete\ncomplete' 1
    grep -Fq "crashed with signal $status on attempt 1; retrying" "$tmp/output"
done
export FIRST_STATUS=7 FIRST_OUTPUT='compile failed'
run 7 first complete 0
export FIRST_STATUS=0 FIRST_OUTPUT='warning: turn off caching'
run 1 first complete 1
grep -Fq 'swift-driver disabled compilation caching' "$tmp/output"
export FIRST_OUTPUT='build successful'
run 0 first complete 1
# Disabled cache never invokes tee or scans warning logs.
export SWIFT_ENABLE_COMPILE_CACHE=0 TEE_STATUS=139 FIRST_STATUS=139
run 0 $'first\nretry' '' 0
export FIRST_STATUS=7
run 7 first '' 0
echo 'Swift build retry distinguishes capture failure from compiler exit'
