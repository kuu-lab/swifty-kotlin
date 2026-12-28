#!/usr/bin/env bash
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lean-compile-config-key.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
repo="$tmp/repo"
prefix="$tmp/toolchain"
bin="$tmp/bin"
mkdir -p "$repo/Scripts" "$repo/Sources/LeanParser" "$prefix/bin" "$prefix/include" "$bin"
cp "$REPO_ROOT/Scripts/build_lean.sh" "$repo/Scripts/build_lean.sh"
printf 'leanprover/lean4:v4.36.0\n' > "$repo/Sources/LeanParser/lean-toolchain"
printf '/* Lean header */\n' > "$prefix/include/lean.h"
printf '/* Bridge header */\n' > "$repo/Sources/LeanParser/BridgeSupport.h"
cat > "$prefix/bin/lean" <<'STUB'
#!/bin/bash
case "${1:-}" in
  --print-prefix) echo "$TEST_PREFIX";;
  --version) echo 'Lean (version 4.36.0, fixture)';;
esac
STUB
cat > "$bin/uname" <<'STUB'
#!/bin/bash
case "${1:-}" in
  -sm) echo "${TEST_PLATFORM:-Linux} x86_64";;
  *) echo "${TEST_PLATFORM:-Linux}";;
esac
STUB
# Keep SDK selection explicit: only the version probe is under test.
mkdir -p "$tmp/sdk/usr/include"
touch "$tmp/sdk/usr/include/pthread.h"
cat > "$bin/xcrun" <<'STUB'
#!/bin/bash
if [[ "$*" != '--sdk macosx --show-sdk-version' ]]; then exit 99; fi
case "${TEST_FAIL:-}" in
  sdk-partial) printf '15.0\n'; exit 9;;
  sdk-empty) exit 9;;
esac
printf '15.0\n'
STUB
cat > "$bin/fixture-cc" <<'STUB'
#!/bin/bash
if [[ "${TEST_FAIL:-}" == compiler ]]; then
  echo 'partial compiler version'
  exit 9
fi
printf 'fixture compiler version\nsecond line\n'
STUB
cat > "$bin/find" <<'STUB'
#!/bin/bash
if [[ "${TEST_FAIL:-}" == lean && "$1" == "." ]]; then
  echo './lean.h'
  echo 'fixture Lean header discovery failed' >&2
  exit 7
elif [[ "${TEST_FAIL:-}" == bridge && "$1" == Sources/LeanParser ]]; then
  echo 'Sources/LeanParser/BridgeSupport.h'
  echo 'fixture bridge header discovery failed' >&2
  exit 8
fi
exec /usr/bin/find "$@"
STUB
chmod +x "$prefix/bin/lean" "$bin/"*
key() {
  PATH="$bin:$PATH" LEAN="$prefix/bin/lean" CC="$bin/fixture-cc" TEST_PREFIX="$prefix" \
    TEST_FAIL="${TEST_FAIL:-}" TEST_PLATFORM="${TEST_PLATFORM:-Linux}" SDKROOT="$tmp/sdk" \
    bash "$repo/Scripts/build_lean.sh" --print-compile-config-key "$1"
}

ir="$(key ir)"
bridge="$(key bridge)"
[[ "$ir" =~ ^[0-9a-f]{64}$ && "$bridge" =~ ^[0-9a-f]{64}$ && "$ir" != "$bridge" ]]
[[ "$(key ir)" == "$ir" && "$(key bridge)" == "$bridge" ]]
printf '/* changed bridge */\n' >> "$repo/Sources/LeanParser/BridgeSupport.h"
[[ "$(key ir)" == "$ir" && "$(key bridge)" != "$bridge" ]]
bridge="$(key bridge)"
printf '/* changed Lean */\n' >> "$prefix/include/lean.h"
[[ "$(key ir)" != "$ir" && "$(key bridge)" != "$bridge" ]]

reject() {
  local stage="$1" scope="$2" status=0
  TEST_FAIL="$stage" key "$scope" > "$tmp/key" 2> "$tmp/error" || status=$?
  if [[ "$status" == 0 || -s "$tmp/key" ]] || ! grep -Fq "header discovery failed" "$tmp/error"; then
    echo "FAIL: $stage header discovery must reject a partial $scope compile key (status=$status)" >&2
    cat "$tmp/error" >&2
    cat "$tmp/key" >&2
    exit 1
  fi
}
reject lean ir
reject lean bridge
reject bridge bridge
# A failing version probe may emit partial stdout; that is not a compiler
# identity for either cache scope. Preserve successful output and keys.
for scope in ir bridge; do
  good="$(key "$scope")"
  status=0
  TEST_FAIL=compiler key "$scope" > "$tmp/key" 2> "$tmp/error" || status=$?
  if [[ "$status" == 0 || -s "$tmp/key" ]] || ! grep -Fq 'C compiler version probe failed' "$tmp/error"; then
    echo "FAIL: failed compiler version probe emitted a $scope compile key" >&2
    cat "$tmp/key" >&2
    exit 1
  fi
  [[ "$(key "$scope")" == "$good" ]]
done
# The bridge-specific header scan is intentionally excluded from IR keys.
[[ "$(TEST_FAIL=bridge key ir)" == "$(key ir)" ]]
# Darwin command fixtures exercise SDK version probe status on both cache
# scopes, without requiring a real macOS SDK in the script regression.
for scope in ir bridge; do
  good="$(TEST_PLATFORM=Darwin key "$scope")"
  [[ "$good" =~ ^[0-9a-f]{64}$ ]]
  for failure in sdk-partial sdk-empty; do
    status=0
    TEST_PLATFORM=Darwin TEST_FAIL="$failure" key "$scope" > "$tmp/key" 2> "$tmp/error" || status=$?
    if [[ "$status" == 0 || -s "$tmp/key" ]] || ! grep -Fq 'macOS SDK version probe failed' "$tmp/error"; then
      echo "FAIL: failed SDK version probe emitted a $scope compile key" >&2
      cat "$tmp/error" >&2
      exit 1
    fi
  done
  [[ "$(TEST_PLATFORM=Darwin key "$scope")" == "$good" ]]
  [[ "$(TEST_FAIL=sdk-partial key "$scope")" == "$(key "$scope")" ]]
done
echo 'PASS: complete compile keys and fail-closed header discovery'
