#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 -B - "$REPO_ROOT/Scripts/lean_bindings/FFIHeader.py" <<'PY'
import importlib.util
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

spec = importlib.util.spec_from_file_location("ffi_header", sys.argv[1])
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)

header = """
#ifndef KSWIFTK_GENERATED_LEAN_FFI_H
#define KSWIFTK_GENERATED_LEAN_FFI_H
uint64_t kswiftk_lean_used(uint64_t);
lean_object *kswiftk_lean_object_used(lean_object *);
uint64_t kswiftk_lean_other(uint64_t);
#endif
"""
source = """
#include "../BridgeSupport.h"
uint64_t kswiftk_lean_parser_decode(void) {
    return kswiftk_lean_used(1) + (uint64_t)kswiftk_lean_object_used(0);
}
"""
base = module.referenced_prototype_key(source, module.generated_prototype_lines(header))
other_changed = header.replace(
    "uint64_t kswiftk_lean_other(uint64_t);",
    "uint64_t kswiftk_lean_other(uint64_t, uint64_t);",
)
used_changed = header.replace(
    "uint64_t kswiftk_lean_used(uint64_t);",
    "uint64_t kswiftk_lean_used(uint64_t, uint64_t);",
)
unreferenced = "int main(void) { return 0; }\n"

if base != module.referenced_prototype_key(source, module.generated_prototype_lines(other_changed)):
    raise SystemExit("unreferenced prototype change must not affect a bridge cache key")
if base == module.referenced_prototype_key(source, module.generated_prototype_lines(used_changed)):
    raise SystemExit("referenced prototype change must affect a bridge cache key")
if "kswiftk_lean_other" in base or "kswiftk_lean_used" not in base:
    raise SystemExit(f"cache key must contain only the prototypes the bridge names:\n{base}")
if "lean_object *kswiftk_lean_object_used(lean_object *);" not in base:
    raise SystemExit("pointer prototypes must stay in the cache key")
if module.referenced_prototype_key(unreferenced, module.generated_prototype_lines(header)) != "":
    raise SystemExit("a bridge that names no FFI entry must not depend on the header")
if module.referenced_prototype_key(unreferenced, module.generated_prototype_lines(used_changed)) != "":
    raise SystemExit("an unused header change must not affect a bridge that names no FFI entry")

# Generated-C discovery must skip ordinary lines without weakening the
# prototype parser or unsupported-type rejection for the actual FFI names.
with TemporaryDirectory() as tmp:
    ir = Path(tmp) / "mixed.c"
    ir.write_text("""extern uint64_t ordinary(uint64_t);
// uint64_t kswiftk_lean_comment(uint64_t);
LEAN_EXPORT lean_obj_res kswiftk_lean_real(lean_obj_arg, uint64_t);
extern uint8_t kswiftk_lean_flag(void);
uint64_t kswiftk_lean_call(void) { return 0; }
""")
    if module.prototypes(ir) != {
        "kswiftk_lean_real": ("lean_object *", ["lean_object *", "uint64_t"]),
        "kswiftk_lean_flag": ("uint8_t", []),
    }:
        raise SystemExit("FFI prototype discovery changed on mixed IR")
    ir.write_text("extern unsupported_type kswiftk_lean_invalid(void);\n")
    try:
        module.prototypes(ir)
    except ValueError as error:
        if "unsupported C type" not in str(error):
            raise
    else:
        raise SystemExit("unsupported FFI prototype must still fail")
PY

if grep -q 'enum LeanParserBuildIdentity' "$REPO_ROOT/Scripts/build_lean.sh"; then
  echo "FAIL: build_lean.sh must not compile the Lean build id into Swift" >&2
  exit 1
fi
if grep -q 'LeanParserSourceInputs' "$REPO_ROOT/Package.swift" || grep -q 'copy("ParserProofs")' "$REPO_ROOT/Package.swift"; then
  echo "FAIL: Package.swift must not copy ParserProofs for an unused target" >&2
  exit 1
fi

echo "PASS: bridge object keys follow referenced FFI prototypes"
