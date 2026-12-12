#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TOOLCHAIN="$(<"$REPO_ROOT/Sources/LeanParser/lean-toolchain")"
LEAN_VERSION="${TOOLCHAIN##*:v}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/test-build-lean-cache-key.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

make_fake_lean() {
  local prefix="$1"
  local header_body="$2"
  mkdir -p "$prefix/bin" "$prefix/include/lean"
  printf '%s\n' "$header_body" > "$prefix/include/lean/lean.h"
  cat > "$prefix/bin/lean" <<EOF
#!/usr/bin/env bash
case "\${1:-}" in
  --print-prefix) printf '%s\n' "$prefix" ;;
  --version) printf 'Lean (version %s, test)\n' "$LEAN_VERSION" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$prefix/bin/lean"
}

prefix_a="$TMP_DIR/lean.AAA111"
prefix_b="$TMP_DIR/lean.BBB222"
prefix_c="$TMP_DIR/lean.CCC333"

make_fake_lean "$prefix_a" "/* header v1 */"
make_fake_lean "$prefix_b" "/* header v1 */"
make_fake_lean "$prefix_c" "/* header v2 */"

key_a="$(LEAN="$prefix_a/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key)"
key_b="$(LEAN="$prefix_b/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key)"
key_c="$(LEAN="$prefix_c/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key)"
ir_a="$(LEAN="$prefix_a/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key ir)"
ir_b="$(LEAN="$prefix_b/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key ir)"
ir_c="$(LEAN="$prefix_c/bin/lean" bash "$REPO_ROOT/Scripts/build_lean.sh" --print-compile-config-key ir)"

if [[ -z "$key_a" || -z "$ir_a" ]]; then
  echo "FAIL: compile config keys must not be empty" >&2
  exit 1
fi

if [[ "$key_a" != "$key_b" || "$ir_a" != "$ir_b" ]]; then
  echo "FAIL: compile config keys must be independent of lean_prefix path" >&2
  exit 1
fi

if [[ "$key_a" == "$key_c" || "$ir_a" == "$ir_c" ]]; then
  echo "FAIL: compile config keys must change when Lean headers change" >&2
  exit 1
fi

if [[ "$key_a" == "$ir_a" ]]; then
  echo "FAIL: bridge and ir compile config keys must be distinct" >&2
  exit 1
fi

# Verify that source-header changes (BridgeSupport.h) invalidate only bridge
# objects and leave Lean IR objects reusable.
copy_repo="$TMP_DIR/repo"
mkdir -p "$copy_repo/Scripts" "$copy_repo/Sources/LeanParser"
cp "$REPO_ROOT/Scripts/build_lean.sh" "$copy_repo/Scripts/build_lean.sh"
cp "$REPO_ROOT/Sources/LeanParser/lean-toolchain" "$copy_repo/Sources/LeanParser/lean-toolchain"
cp "$REPO_ROOT/Sources/LeanParser/BridgeSupport.h" "$copy_repo/Sources/LeanParser/BridgeSupport.h"

bridge_before="$(LEAN="$prefix_a/bin/lean" bash "$copy_repo/Scripts/build_lean.sh" --print-compile-config-key bridge)"
ir_before="$(LEAN="$prefix_a/bin/lean" bash "$copy_repo/Scripts/build_lean.sh" --print-compile-config-key ir)"
printf '\n/* header edit */\n' >> "$copy_repo/Sources/LeanParser/BridgeSupport.h"
bridge_after="$(LEAN="$prefix_a/bin/lean" bash "$copy_repo/Scripts/build_lean.sh" --print-compile-config-key bridge)"
ir_after="$(LEAN="$prefix_a/bin/lean" bash "$copy_repo/Scripts/build_lean.sh" --print-compile-config-key ir)"

if [[ "$bridge_before" == "$bridge_after" ]]; then
  echo "FAIL: bridge compile config key must change when BridgeSupport.h changes" >&2
  exit 1
fi

if [[ "$ir_before" != "$ir_after" ]]; then
  echo "FAIL: ir compile config key must remain stable when BridgeSupport.h changes" >&2
  exit 1
fi

echo "PASS: compile config keys are path-independent, header-sensitive, and IR/bridge-isolated"
