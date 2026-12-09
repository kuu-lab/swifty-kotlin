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

if [[ -z "$key_a" ]]; then
  echo "FAIL: compile config key must not be empty" >&2
  exit 1
fi

if [[ "$key_a" != "$key_b" ]]; then
  echo "FAIL: compile config key must be independent of lean_prefix path ($key_a != $key_b)" >&2
  exit 1
fi

if [[ "$key_a" == "$key_c" ]]; then
  echo "FAIL: compile config key must change when Lean headers change ($key_a == $key_c)" >&2
  exit 1
fi

echo "PASS: compile config key is path-independent and header-sensitive"
