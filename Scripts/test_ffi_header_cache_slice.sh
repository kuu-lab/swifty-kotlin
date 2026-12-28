#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

python3 -B - "$REPO_ROOT/Scripts/lean_bindings/FFIHeader.py" <<'PY'
import importlib.util
from pathlib import Path
import sys
import subprocess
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
        "kswiftk_lean_real": ("lean_obj_res", ["lean_obj_arg", "uint64_t"]),
        "kswiftk_lean_flag": ("uint8_t", []),
    }:
        raise SystemExit("FFI prototype discovery changed on mixed IR")
    # The four ownership aliases must survive generation. Raw-pointer
    # declarations refine to the explicit ownership aliases in either order.
    annotated = (
        "LEAN_EXPORT lean_obj_res kswiftk_lean_owned(lean_obj_arg, b_lean_obj_arg);\n"
        "extern b_lean_obj_res kswiftk_lean_borrowed(b_lean_obj_arg);\n"
    )
    raw = (
        "extern lean_object *kswiftk_lean_owned(lean_object *, lean_object *);\n"
        "extern lean_object* kswiftk_lean_borrowed(lean_object*);\n"
    )
    expected = {
        "kswiftk_lean_owned": ("lean_obj_res", ["lean_obj_arg", "b_lean_obj_arg"]),
        "kswiftk_lean_borrowed": ("b_lean_obj_res", ["b_lean_obj_arg"]),
    }
    for left, right in ((raw, annotated), (annotated, raw)):
        ir.write_text(left + right)
        assert module.prototypes(ir) == expected
        other = Path(tmp) / "other.c"
        out = Path(tmp) / "GeneratedLeanFFI.h"
        ir.write_text(left)
        other.write_text(right)
        command = [sys.executable, sys.argv[1], "--output", str(out), str(ir), str(other)]
        subprocess.run(command, check=True)
        assert out.read_text() == module.render(expected)
        assert "lean_obj_res kswiftk_lean_owned(lean_obj_arg, b_lean_obj_arg);" in out.read_text()
        assert "b_lean_obj_res kswiftk_lean_borrowed(b_lean_obj_arg);" in out.read_text()
        key = module.referenced_prototype_key("kswiftk_lean_owned(0, 0)",
                                              module.generated_prototype_lines(out.read_text()))
        assert key == "lean_obj_res kswiftk_lean_owned(lean_obj_arg, b_lean_obj_arg);"
    # Reject conflicting explicit ownership, different ABI types and arity,
    # within a module and across modules. No truncated header is published.
    for conflicting in (
        "lean_obj_res kswiftk_lean_owned(b_lean_obj_arg, b_lean_obj_arg);\n",
        "lean_obj_res kswiftk_lean_owned(lean_obj_arg, uint64_t);\n",
        "lean_obj_res kswiftk_lean_owned(lean_obj_arg);\n",
    ):
        ir.write_text(annotated + conflicting)
        try:
            module.prototypes(ir)
        except ValueError as error:
            assert "conflicting prototypes" in str(error)
        else:
            raise SystemExit("conflicting in-module declarations accepted")
        ir.write_text(annotated)
        other.write_text(conflicting)
        before = out.read_bytes()
        result = subprocess.run(command, capture_output=True, text=True)
        assert result.returncode != 0 and "conflicting prototypes" in result.stderr
        assert out.read_bytes() == before
    # Keep original splitlines semantics including CRLF and Unicode
    # separators. Full decode must still precede any prototype error.
    import tracemalloc
    split = getattr(module, "source_lines", str.splitlines)
    for sep in ("\n", "\r", "\r\n", "\v", "\f", "\x1c", "\x1d", "\x1e", "\x85", "\u2028", "\u2029"):
        for prefix in (65534, 65535, 65536, 65537):
            text = "x" * prefix + sep + "\r\n" + sep + "tail"
            assert list(split(text)) == text.splitlines()
        mixed = "ordinary\r\n" + sep + annotated.replace("\n", sep) + raw
        ir.write_text(mixed)
        assert module.prototypes(ir) == expected
    assert list(split("")) == []
    long_line = "x" * 300000
    assert list(split(long_line)) == [long_line]
    ir.write_bytes(b"extern unsupported_type kswiftk_lean_invalid(void);\n" + b"x" * 100000 + b"\xff")
    try:
        module.prototypes(ir)
    except UnicodeDecodeError:
        pass
    else:
        raise AssertionError("UTF-8 decoding must precede prototype validation")

    # A generated-C-sized sparse fixture; the decoded source itself is
    # retained, but the ordinary lines must not remain in a full list.
    ir.write_text(("int ordinary = 0; /* generated ordinary code */\n" * 100000) + annotated + raw)
    tracemalloc.start()
    result = module.prototypes(ir)
    _, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    assert result == expected
    assert peak < 12 * 1024 * 1024, peak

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
