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
        ("ParserTypeRefArgumentStep", [["phase", "UInt8"], ["kind", "UInt8"]], ["action", "UInt8"]),
        ("LSPReferenceSymbol", [
            ["identifier", "UInt8"], ["call", "UInt8"], ["callableTarget", "UInt8"], ["callableValue", "UInt8"],
        ], ["source", "UInt8"]),
        ("CallableConflictFFI", [
            ["incoming", "UInt8"], ["existing", "UInt8"], ["context", "UInt8"],
        ], ["comparison", "UInt8"]),
        ("WhenCoverageInputActions", [
            ["conditionKind", "UInt8"], ["conditionValue", "UInt8"], ["conditionTypeIsBoolean", "UInt8"],
            ["checksSubject", "UInt8"], ["hasTargetType", "UInt8"], ["isNegated", "UInt8"],
            ["isGuarded", "UInt8"],
        ], ["actions", "UInt8"]),
        ("MemberTransformInferenceFFI", [
            ["operation", "UInt8"], ["expectedUseful", "UInt8"], ["expectedSequence", "UInt8"],
            ["iterableAvailable", "UInt8"], ["sequenceAvailable", "UInt8"], ["isFallback", "UInt8"],
            ["emittedError", "UInt8"],
        ], ["decision", "UInt32"]),
        ("PropertyReferenceGetDelegatePlanFFI", [
            ["receiverArity", "UInt8"], ["hasParameterReceiver", "Bool"], ["hasCapturedReceiver", "Bool"],
            ["hasDelegateStorage", "Bool"], ["ownerKind", "UInt8"], ["hasMemberStorageOffset", "Bool"],
            ["hasStorageName", "Bool"],
        ], ["encodedTestOnly", "Bool"]),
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
assert (len(wide), len(narrow), len(small)) == (4, 6, 4)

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

forward = next(op for op in operations if op["signature"]["function"].endswith("PropertyReferenceGetDelegatePlanFFI.run"))
broken_forward = copy.deepcopy(forward)
broken_forward["signature"]["input"]["fields"][0][0] = "renamedArity"
try:
    generate_scalars([broken_forward], out)
except ValueError as error:
    assert "legacy scalar forwarding ABI shape changed" in str(error)
else:
    raise AssertionError("legacy scalar forwarding ABI silently changed")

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
int32_t kswiftk_lean_parser_type_ref_argument_step(uint8_t, uint8_t);
uint8_t kswiftk_lean_lsp_reference_symbol(uint8_t, uint8_t, uint8_t, uint8_t);
uint8_t kswiftk_lean_parser_callable_conflict_comparison(uint8_t, uint8_t, uint8_t);
int32_t kswiftk_lean_parser_when_coverage_input_selection(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
uint32_t kswiftk_lean_member_transform_inference(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
uint64_t kswiftk_lean_parser_scan_unicode_escape(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
uint64_t kswiftk_lean_parser_scan_utf8_scalar(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
uint8_t kswiftk_lean_property_reference_get_delegate_plan(uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t);
#include "TypedScalar.c"

static bool prepared;
static unsigned calls;
static uint64_t receiverResult;
static uint16_t contextResult;
static uint8_t boundaryResult;
static uint16_t bodyResult;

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

uint16_t {narrow[2]}(uint8_t phase, uint8_t kind) {{
    assert(phase == 2 && kind == UINT8_MAX);
    ++calls;
    return bodyResult;
}}

uint16_t {narrow[3]}(uint8_t a, uint8_t b, uint8_t c, uint8_t d) {{
    assert(a == 0 && b == 2 && c == UINT8_MAX && d == 1);
    ++calls;
    return bodyResult;
}}

uint16_t {narrow[4]}(uint8_t incoming, uint8_t existing, uint8_t context) {{
    assert(incoming == 65 && existing == UINT8_MAX && context == 7);
    ++calls;
    return bodyResult;
}}

uint16_t {narrow[5]}(uint8_t k, uint8_t v, uint8_t t, uint8_t c, uint8_t h, uint8_t n, uint8_t g) {{
    assert(k == 5 && v == 1 && t == 2 && c == UINT8_MAX && h == 4 && n == 5 && g == 0);
    ++calls;
    return bodyResult;
}}

uint64_t {wide[1]}(uint8_t o, uint8_t u, uint8_t s, uint8_t i, uint8_t q, uint8_t f, uint8_t e) {{
    assert(o == 4 && u == 0 && s == 2 && i == UINT8_MAX && q == 4 && f == 5 && e == 1);
    ++calls;
    return receiverResult;
}}

uint64_t {wide[2]}(uint8_t count, uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e) {{
    assert(count == 5 && a == 255 && b == 1 && c == 2 && d == 3 && e == 4);
    ++calls;
    return receiverResult;
}}

uint64_t {wide[3]}(uint8_t count, uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e) {{
    assert(count == 5 && a == 255 && b == 1 && c == 2 && d == 3 && e == 4);
    ++calls;
    return receiverResult;
}}

uint8_t kswiftk_lean_property_reference_get_delegate_plan_compute(
    uint8_t arity, uint8_t parameter, uint8_t capture, uint8_t storage,
    uint8_t owner, uint8_t offset, uint8_t name
) {{
    assert(arity == 1 && parameter == 255 && capture == 2 && storage == 3 &&
           owner == 1 && offset == 4 && name == 5);
    ++calls;
    return 5;
}}

/* The typed codec must not be used to implement the legacy forwarder. */
uint8_t {small[3]}(uint8_t a, uint8_t b, uint8_t c, uint8_t d, uint8_t e, uint8_t f, uint8_t g) {{
    (void)a; (void)b; (void)c; (void)d; (void)e; (void)f; (void)g;
    assert(0);
    return 0;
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
    assert(kswiftk_lean_parser_type_ref_argument_step(2, UINT8_MAX) == dispatch);
}}

int main(void) {{
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == 0);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == UINT8_MAX);
    checkParser(-1, -1);
    assert(kswiftk_lean_lsp_reference_symbol(0, 2, UINT8_MAX, 1) == UINT8_MAX);
    assert(kswiftk_lean_parser_callable_conflict_comparison(65, UINT8_MAX, 7) == UINT8_MAX);
    assert(kswiftk_lean_parser_when_coverage_input_selection(5, 1, 2, UINT8_MAX, 4, 5, 0) == -1);
    assert(kswiftk_lean_member_transform_inference(4, 0, 2, UINT8_MAX, 4, 5, 1) == UINT32_MAX);
    checkByteScans(UINT64_MAX);
    assert(kswiftk_lean_property_reference_get_delegate_plan(1, 255, 2, 3, 1, 4, 5) == UINT8_MAX);
    assert(calls == 0);
    prepared = true;
    boundaryResult = 1;
    bodyResult = 5;
    checkParser(1, 5);
    bodyResult = 2;
    assert(kswiftk_lean_lsp_reference_symbol(0, 2, UINT8_MAX, 1) == 2);
    assert(kswiftk_lean_parser_callable_conflict_comparison(65, UINT8_MAX, 7) == 2);
    bodyResult = 32;
    assert(kswiftk_lean_parser_when_coverage_input_selection(5, 1, 2, UINT8_MAX, 4, 5, 0) == 32);
    receiverResult = 0x01020304;
    assert(kswiftk_lean_member_transform_inference(4, 0, 2, UINT8_MAX, 4, 5, 1) == 0x01020304);
    checkByteScans(0x01020304);
    receiverResult = 0;
    checkByteScans(0);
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
    assert(kswiftk_lean_lsp_reference_symbol(0, 2, UINT8_MAX, 1) == UINT8_MAX);
    assert(kswiftk_lean_parser_callable_conflict_comparison(65, UINT8_MAX, 7) == UINT8_MAX);
    assert(kswiftk_lean_parser_when_coverage_input_selection(5, 1, 2, UINT8_MAX, 4, 5, 0) == -1);
    assert(kswiftk_lean_member_transform_inference(4, 0, 2, UINT8_MAX, 4, 5, 1) == UINT32_MAX);
    checkByteScans(UINT64_MAX);
    assert(kswiftk_lean_property_reference_get_delegate_plan(1, 255, 2, 3, 1, 4, 5) == 5);
    assert(calls == 29);
}}
""")
PY

"${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$tmp/abi.c" -o "$tmp/abi"
"$tmp/abi"
echo "PASS: generated scalar legacy ABI and failure sentinels"
