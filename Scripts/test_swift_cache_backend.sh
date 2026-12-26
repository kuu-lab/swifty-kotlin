#!/usr/bin/env bash
# Exercise the cache environment on the actual Swift wrapper command paths.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
for f in swift_build.sh swift_test.sh build_swift_tests.sh; do cp "$script_dir/$f" "$tmp/Scripts/"; done
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export PATH="$tmp/bin:$PATH" FIXTURE_LOG="$tmp/call"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=1 SWIFT_CAS_PATH="$tmp/cas"
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_TEST_BUILD_TARGETS SWIFT_BUILD_DEFAULT_PRODUCTS
unset EnableSwiftCachingByDefault EnableClangCachingByDefault EnableSwiftExplicitModulesByDefault
cat > "$tmp/bin/swift" <<'STUB'
#!/usr/bin/env bash
printf '%s,%s,%s\n' "${EnableSwiftCachingByDefault:-unset}" "${EnableClangCachingByDefault:-unset}" "${EnableSwiftExplicitModulesByDefault:-unset}" > "$FIXTURE_LOG"
STUB
chmod +x "$tmp/bin/swift"
check() {
    local wrapper="$1" expected="$2"
    shift 2
    : > "$FIXTURE_LOG"
    bash "$tmp/Scripts/$wrapper" "$@" > "$tmp/output" 2>&1
    [[ "$(cat "$FIXTURE_LOG")" == "$expected" ]] || {
        echo "$wrapper $*: expected $expected, got $(cat "$FIXTURE_LOG")" >&2
        return 1
    }
}
on=true,true,true
off=unset,unset,unset
for wrapper in swift_build.sh swift_test.sh build_swift_tests.sh; do
    check "$wrapper" "$on" --build-system swiftbuild -j 2
    check "$wrapper" "$on" --build-system=swiftbuild -j 2
    check "$wrapper" "$off" --build-system native -j 2
    check "$wrapper" "$off" -Xswiftc --build-system=swiftbuild -j 2
    SWIFT_BUILD_SYSTEM=swiftbuild check "$wrapper" "$on" -j 2
    SWIFT_ENABLE_COMPILE_CACHE=0 check "$wrapper" "$off" --build-system=swiftbuild -j 2
done
# build_swift_tests appends its env override last; the other wrappers append CLI args last.
SWIFT_BUILD_SYSTEM=native check build_swift_tests.sh "$off" --build-system swiftbuild -j 2
SWIFT_BUILD_SYSTEM=swiftbuild check build_swift_tests.sh "$on" --build-system native -j 2
for wrapper in swift_build.sh swift_test.sh; do
    SWIFT_BUILD_SYSTEM=native check "$wrapper" "$on" --build-system swiftbuild -j 2
    SWIFT_BUILD_SYSTEM=swiftbuild check "$wrapper" "$off" --build-system native -j 2
done
echo 'Swift integrated cache defaults follow the effective backend.'
