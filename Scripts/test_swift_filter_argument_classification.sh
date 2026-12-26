#!/usr/bin/env bash
# A filter value named list/last is not a SwiftPM discovery subcommand.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Scripts/lib" "$tmp/Tests" "$tmp/bin"
cp "$script_dir/swift_test.sh" "$tmp/Scripts/"
cp "$script_dir/lib/common.sh" "$tmp/Scripts/lib/"
export PATH="$tmp/bin:$PATH" TRACE="$tmp/trace"
export SWIFT_BUILD_SYSTEM=native SWIFT_FRONTEND_THREADS=2 SWIFT_TEST_BUILD_JOBS=2
export KSWIFTK_CI_FAST_BUILD=0 KSWIFTK_USE_LLD=0 SWIFT_ENABLE_COMPILE_CACHE=0
unset SWIFT_TEST_WORKERS SWIFT_TEST_PRODUCT
cat > "$tmp/bin/swift" <<'SWIFT'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$TRACE"
printf 'Test run with %s tests passed\n' "$MATCHES"
SWIFT
chmod +x "$tmp/bin/swift"
run() { bash "$tmp/Scripts/swift_test.sh" --skip-build "$@"; }
export MATCHES=0
if [[ ${1:-} == old-witness ]]; then
    run --filter list
    ! grep -Fxq -- '--parallel' "$TRACE"
    ! grep -Fxq -- '-num-threads' "$TRACE"
    echo 'Old wrapper treated filter list as discovery and accepted zero tests'
    exit
fi
for name in list last; do
    rc=0
    run --filter "$name" > "$tmp/out" 2>&1 || rc=$?
    [[ "$rc" == 1 ]]
    grep -F 'no tests matched the filter' "$tmp/out"
    grep -Fxq -- '--parallel' "$TRACE"
    grep -Fxq -- '-num-threads' "$TRACE"
done
run list
! grep -Fxq -- '--parallel' "$TRACE"
! grep -Fxq -- '-num-threads' "$TRACE"
export MATCHES=1
run --filter list
grep -Fxq -- '--parallel' "$TRACE"
echo 'Swift filter argument classification verified'
