#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
header="$tmp/GeneratedLeanFFI.h"
tool="$root/Scripts/lean_bindings/FFIHeader.py"
cat > "$tmp/identical.c" <<'C'
LEAN_EXPORT uint64_t kswiftk_lean_scalar(uint64_t);
extern uint64_t kswiftk_lean_scalar(uint64_t);
LEAN_EXPORT lean_obj_res kswiftk_lean_object(lean_obj_arg);
extern lean_object* kswiftk_lean_object(lean_object*);
C
python3 -B "$tool" --output "$header" "$tmp/identical.c" || exit 1
[[ "$(grep -c 'kswiftk_lean_scalar(' "$header")" == 1 ]] || exit 1
[[ "$(grep -c 'kswiftk_lean_object(' "$header")" == 1 ]] || exit 1
cp "$header" "$tmp/expected"
cat > "$tmp/conflict.c" <<'C'
LEAN_EXPORT uint64_t kswiftk_lean_scalar(uint64_t);
extern uint8_t kswiftk_lean_scalar(uint64_t);
C
if python3 -B "$tool" --output "$header" "$tmp/conflict.c" >"$tmp/out" 2>"$tmp/error"; then
  echo 'FAIL: conflicting prototypes in one IR file were silently replaced' >&2
  exit 1
fi
grep -Fq 'conflicting prototypes within Lean module' "$tmp/error" || exit 1
cmp "$tmp/expected" "$header" || exit 1
printf 'extern uint8_t kswiftk_lean_scalar(uint64_t);\n' > "$tmp/other.c"
if python3 -B "$tool" --output "$header" "$tmp/identical.c" "$tmp/other.c" >"$tmp/out" 2>"$tmp/error"; then
  echo 'FAIL: conflicting module prototypes must remain rejected' >&2
  exit 1
fi
grep -Fq 'conflicting prototypes across Lean modules' "$tmp/error" || exit 1
cmp "$tmp/expected" "$header" || exit 1
echo 'PASS: identical duplicates accepted, conflicting duplicates fail without replacing header'
