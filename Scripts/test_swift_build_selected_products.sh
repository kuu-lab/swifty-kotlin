#!/usr/bin/env bash
# Target names must match the effective SwiftPM backend, regardless of how it is supplied.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch/Scripts/lib" "$scratch/bin"
cp "$script_dir/build_swift_tests.sh" "$scratch/Scripts/"
cp "$script_dir/lib/common.sh" "$scratch/Scripts/lib/"
export PATH="$scratch/bin:$PATH" SWIFT_BUILD_FIXTURE_LOG="$scratch/calls"
export SWIFT_TEST_BUILD_TARGETS="FooTests BarTests"
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_BUILD_SYSTEM SWIFT_FRONTEND_THREADS SWIFT_BUILD_DEFAULT_PRODUCTS
cat > "$scratch/bin/swift" <<'STUB'
#!/usr/bin/env bash
set -eu
[[ "$1" == build ]]
shift
while (($#)); do
    if [[ "$1" == --target ]]; then
        printf '%s\n' "$2" >> "$SWIFT_BUILD_FIXTURE_LOG"
        shift
    fi
    shift
done
STUB
chmod +x "$scratch/bin/swift"
check() {
    local expected="$1"
    shift
    : > "$SWIFT_BUILD_FIXTURE_LOG"
    bash "$scratch/Scripts/build_swift_tests.sh" "$@" > "$scratch/output" 2>&1
    printf 'FooTests%s\nBarTests%s\n' "$expected" "$expected" > "$scratch/expected"
    diff -u "$scratch/expected" "$SWIFT_BUILD_FIXTURE_LOG"
}
check '' --build-system native
check '-test-runner' --build-system swiftbuild
check '-test-runner' --build-system=swiftbuild
SWIFT_BUILD_SYSTEM=swiftbuild check '-test-runner' --build-system native
SWIFT_BUILD_SYSTEM=native check '' --build-system swiftbuild
check '' -Xswiftc --build-system=swiftbuild
echo "Selected Swift test products follow the effective build system."
