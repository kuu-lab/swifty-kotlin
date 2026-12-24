#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/lean-scalar-legacy-abi.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

python3 -B - "$root/Scripts/lean_bindings" "$tmp" <<'PY'
import copy
import re
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from Scalar import generate_scalars

out = Path(sys.argv[2])
module = "ParserProofs.Runtime.JVMCallsContextRuntime"
operations = [
    {
        "module": module,
        "signature": {
            "abi": "scalar",
            "function": f"ParserProofs.Runtime.{feature}.run",
            "input": {"name": f"ParserProofs.Runtime.{feature}.Input", "fields": inputs},
            "output": {"name": f"ParserProofs.Runtime.{feature}.Result", "fields": [output]},
        },
    }
    for feature, inputs, output in (
        ("JVMImplicitReceiverPlan", [["memberExtension", "Bool"]], ["candidates", "UInt32"]),
        ("JVMImportedContextArgumentMode", [
            ["contextCount", "UInt64"], ["sourceCount", "UInt64"],
            ["signatureContextCount", "UInt64"], ["signatureParameterCount", "UInt64"],
            ["hasReceiver", "Bool"], ["hasContextMapping", "Bool"],
        ], ["mode", "UInt8"]),
        ("ParserBeforeNewline", [["kind", "UInt8"]], ["continues", "Bool"]),
        ("ParserSplitOnNewline", [["kind", "UInt8"]], ["splits", "Bool"]),
        ("ParserStatementStop", [
            ["kind", "UInt8"], ["inBlock", "UInt8"], ["newline", "UInt8"],
        ], ["stops", "Bool"]),
        ("ParserControlFlowBody", [["kind", "UInt8"]], ["dispatch", "UInt8"]),
        ("KlibConstructorArgumentStorage", [["hasCurrent", "Bool"], ["hasPre240", "Bool"]], ["storage", "UInt8"]),
        *( (feature, [
            ["count", "UInt8"], ["first", "UInt8"], ["second", "UInt8"],
            ["third", "UInt8"], ["fourth", "UInt8"], ["fifth", "UInt8"],
        ], ["encoded", "UInt32"]) for feature in ("LexerUnicodeEscape", "LexerUTF8Scalar") ),
    )
]
generate_scalars(operations, out)
text = (out / "TypedScalar.c").read_text()
wide = re.findall(r"^extern uint64_t (kswiftk_scalar_[a-f0-9]+_compute)\(", text, re.M)
narrow = re.findall(r"^extern uint16_t (kswiftk_scalar_[a-f0-9]+_compute)\(", text, re.M)
small = re.findall(r"^extern uint8_t (kswiftk_scalar_[a-f0-9]+_compute)\(", text, re.M)
assert (len(wide), len(narrow), len(small)) == (3, 3, 3)

# The historical ABI is a pinned contract, not an alias of the wider generated ABI.
broken = copy.deepcopy(operations)
broken[1]["signature"]["input"]["fields"][:2] = reversed(
    broken[1]["signature"]["input"]["fields"][:2]
)
try:
    generate_scalars(broken, out)
except ValueError as error:
    assert "legacy scalar ABI shape changed" in str(error)
else:
    raise AssertionError("legacy scalar ABI silently changed")

(out / "BridgeSupport.h").write_text(
    "#include <stdint.h>\n#include <stdbool.h>\nbool kswiftk_lean_bridge_prepare_thread(void);\n"
)
(out / "abi.c").write_text(f"""
#include <assert.h>
#include "BridgeSupport.h"

uint32_t kswiftk_lean_jvm_implicit_receiver_plan(uint8_t);
uint8_t kswiftk_lean_parser_jvm_imported_context_arguments(uint64_t, uint64_t, uint64_t, uint64_t,
                                                       uint8_t, uint8_t);
int32_t kswiftk_lean_parser_classify_before_newline(uint8_t);
int32_t kswiftk_lean_parser_classify_split_on_newline(uint8_t);
int32_t kswiftk_lean_parser_classify_statement_stop(uint8_t, uint8_t, uint8_t);
int32_t kswiftk_lean_parser_dispatch_control_flow_body(uint8_t);
uint8_t kswiftk_lean_parser_klib_external_constructor_argument_storage(uint8_t, uint8_t);
uint64_t kswiftk_lean_parser_scan_unicode_escape(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
uint64_t kswiftk_lean_parser_scan_utf8_scalar(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
#include "TypedScalar.c"

static bool prepared;
static unsigned calls;
static uint64_t receiverResult;
static uint16_t contextResult;
static uint8_t boundaryResult;
static uint16_t bodyResult;
static uint16_t storageResult;
static uint64_t scanResult;

bool kswiftk_lean_bridge_prepare_thread(void) {{ return prepared; }}

uint64_t {wide[0]}(uint8_t extension) {{
    assert(extension == 1);
    ++calls;
    return receiverResult;
}}

uint16_t {narrow[0]}(uint64_t a, uint64_t b, uint64_t c, uint64_t d, uint8_t e, uint8_t f) {{
    assert(a == 1 && b == 2 && c == 3 && d == 4 && e == 1 && f == 0);
    ++calls;
    return contextResult;
}}

uint8_t {small[0]}(uint8_t kind) {{
    assert(kind == UINT8_MAX);
    ++calls;
    return boundaryResult;
}}

uint8_t {small[1]}(uint8_t kind) {{
    assert(kind == UINT8_MAX);
    ++calls;
    return boundaryResult;
}}

uint8_t {small[2]}(uint8_t kind, uint8_t inBlock, uint8_t newline) {{
    assert(kind == UINT8_MAX && inBlock == 2 && newline == UINT8_MAX);
    ++calls;
    return boundaryResult;
}}

uint16_t {narrow[1]}(uint8_t kind) {{
    assert(kind == UINT8_MAX);
    ++calls;
    return bodyResult;
}}

uint16_t {narrow[2]}(uint8_t hasCurrent, uint8_t hasPre240) {{
    assert(hasCurrent == 2 && hasPre240 == UINT8_MAX);
    ++calls;
    return storageResult;
}}

uint64_t {wide[1]}(uint8_t count, uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e) {{
    assert(count == 5 && a == 255 && b == 1 && c == 2 && d == 3 && e == 4);
    ++calls;
    return scanResult;
}}

uint64_t {wide[2]}(uint8_t count, uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e) {{
    assert(count == 5 && a == 255 && b == 1 && c == 2 && d == 3 && e == 4);
    ++calls;
    return scanResult;
}}

static void checkByteScans(uint64_t expected) {{
    assert(kswiftk_lean_parser_scan_unicode_escape(5, 255, 1, 2, 3, 4) == expected);
    assert(kswiftk_lean_parser_scan_utf8_scalar(5, 255, 1, 2, 3, 4) == expected);
}}

static void checkParser(int32_t predicate, int32_t dispatch) {{
    assert(kswiftk_lean_parser_classify_before_newline(UINT8_MAX) == predicate);
    assert(kswiftk_lean_parser_classify_split_on_newline(UINT8_MAX) == predicate);
    assert(kswiftk_lean_parser_classify_statement_stop(UINT8_MAX, 2, UINT8_MAX) == predicate);
    assert(kswiftk_lean_parser_dispatch_control_flow_body(UINT8_MAX) == dispatch);
}}

int main(void) {{
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == 0);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == UINT8_MAX);
    checkParser(-1, -1);
    assert(kswiftk_lean_parser_klib_external_constructor_argument_storage(2, UINT8_MAX) == UINT8_MAX);
    checkByteScans(UINT64_MAX);
    assert(calls == 0);
    prepared = true;
    boundaryResult = 1;
    bodyResult = 5;
    checkParser(1, 5);
    receiverResult = UINT32_MAX;
    contextResult = 2;
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == UINT32_MAX);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == 2);
    receiverResult = UINT64_MAX;
    contextResult = UINT16_MAX;
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == 0);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == UINT8_MAX);
    boundaryResult = UINT8_MAX;
    bodyResult = UINT16_MAX;
    checkParser(-1, -1);
    assert(calls == 12);
    storageResult = 2;
    assert(kswiftk_lean_parser_klib_external_constructor_argument_storage(2, UINT8_MAX) == 2);
    storageResult = UINT16_MAX;
    assert(kswiftk_lean_parser_klib_external_constructor_argument_storage(2, UINT8_MAX) == UINT8_MAX);
    assert(calls == 14);
    scanResult = 0x01020304;
    checkByteScans(0x01020304);
    scanResult = 0;
    checkByteScans(0);
    scanResult = UINT64_MAX;
    checkByteScans(UINT64_MAX);
    assert(calls == 20);
}}
""")
PY

"${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$tmp/abi.c" -o "$tmp/abi"
"$tmp/abi"
echo "PASS: generated scalar legacy ABI and failure sentinels"
