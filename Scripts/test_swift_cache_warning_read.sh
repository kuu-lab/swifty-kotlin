#!/usr/bin/env bash
# Successful cached builds must distinguish an absent warning from a failed scan.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/bin" "$tmp/logs"
cp "$script_dir/build_swift_tests.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export REAL_GREP="$(command -v grep)" PATH="$tmp/bin:$PATH"
export BUILD_TRACE="$tmp/build-trace" SCAN_TRACE="$tmp/scan-trace" TMPDIR="$tmp/logs"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_CAS_PATH="$tmp/cas"
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_TEST_BUILD_TARGETS SWIFT_BUILD_DEFAULT_PRODUCTS
cat > "$tmp/bin/swift" <<'MOCK'
#!/usr/bin/env bash
set -eu
printf 'build\n' >> "$BUILD_TRACE"
case "$BUILD_MODE" in
    warning) echo 'warning: turn off caching' >&2 ;;
    error) echo 'compile failed' >&2; exit 19 ;;
    retry)
        if [[ "$(wc -l < "$BUILD_TRACE")" -eq 1 ]]; then
            echo 'compiler signal' >&2
            exit 139
        fi ;;
esac
MOCK
cat > "$tmp/bin/grep" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == -q && "$2" == 'turn off caching' ]]; then
    printf 'scan\n' >> "$SCAN_TRACE"
    if [[ "$SCAN_MODE" == error ]]; then
        echo 'injected warning log read failure' >&2
        exit 2
    fi
fi
exec "$REAL_GREP" "$@"
MOCK
chmod +x "$tmp/bin/swift" "$tmp/bin/grep"
run() {
    local enabled="$1" build="$2" scan="$3" expected="$4" builds="$5" scans="$6"
    local rc=0
    : > "$BUILD_TRACE"; : > "$SCAN_TRACE"
    SWIFT_ENABLE_COMPILE_CACHE="$enabled" BUILD_MODE="$build" SCAN_MODE="$scan" \
        bash "$tmp/Scripts/build_swift_tests.sh" --build-system swiftbuild -j 2 > "$tmp/output" 2>&1 || rc=$?
    [[ "$rc" == "$expected" ]] || {
        cat "$tmp/output"
        echo "FAIL $enabled/$build/$scan: exit $rc, expected $expected" >&2
        exit 1
    }
    [[ "$(wc -l < "$BUILD_TRACE")" -eq "$builds" ]]
    [[ "$(wc -l < "$SCAN_TRACE")" -eq "$scans" ]]
    # The preexisting per-attempt log cleanup remains in place.
    [[ -z "$(find "$TMPDIR" -name 'kswiftk_build_swift_tests_*.log' -print)" ]]
}
run 1 quiet normal 0 1 1
run 1 warning normal 1 1 1
grep -Fq 'swift-driver disabled compilation caching' "$tmp/output"
run 1 warning error 1 1 1
grep -Fq 'could not read compilation cache warning log' "$tmp/output"
run 1 quiet error 1 1 1
grep -Fq 'could not read compilation cache warning log' "$tmp/output"
run 0 warning error 0 1 0
run 1 error error 19 1 0
grep -Fq 'compile failed' "$tmp/output"
run 1 retry normal 0 2 1
grep -Fq 'crashed with signal 139 on attempt 1; retrying' "$tmp/output"
run 1 retry error 1 2 1
grep -Fq 'could not read compilation cache warning log' "$tmp/output"
echo 'PASS successful cache warning scan/read errors, disabled cache, compiler failure and retry'
