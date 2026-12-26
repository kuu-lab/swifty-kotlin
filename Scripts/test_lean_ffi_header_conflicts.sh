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

# An independent producer's staging file must not be consumed by this
# invocation. The old fixed .tmp path overwrites and renames this witness.
printf 'another producer temporary bytes\n' > "$header.tmp"
cp "$header.tmp" "$tmp/staging-expected"
printf 'extern uint8_t kswiftk_lean_new(uint64_t);\n' > "$tmp/new.c"
python3 -B "$tool" --output "$header" "$tmp/new.c"
cmp "$tmp/staging-expected" "$header.tmp"
grep -Fq 'kswiftk_lean_new(' "$header"
python3 -B "$tool" --output "$tmp/independent.h" "$tmp/new.c"
cmp "$tmp/independent.h" "$header"

# Unchanged rendered bytes still skip replacement (inode/mtime and mode).
python3 -B - "$tool" "$header" "$tmp/new.c" "$tmp/independent.h" <<'PY'
from pathlib import Path
import stat
import subprocess
import sys

tool, header, source, independent = map(Path, sys.argv[1:])
before = header.stat()
assert stat.S_IMODE(before.st_mode) == stat.S_IMODE(independent.stat().st_mode)
subprocess.run([sys.executable, "-B", str(tool), "--output", str(header), str(source)], check=True)
after = header.stat()
assert (before.st_ino, before.st_mtime_ns, before.st_mode) == (after.st_ino, after.st_mtime_ns, after.st_mode)
assert not list(header.parent.glob(f".{header.name}.*"))
PY
cmp "$tmp/staging-expected" "$header.tmp"
echo 'PASS: private atomic replacement preserves other staging files and unchanged header identity'
