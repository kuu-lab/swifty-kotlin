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
    )
]
generate_scalars(operations, out)
text = (out / "TypedScalar.c").read_text()
wide = re.findall(r"^extern uint64_t (kswiftk_scalar_[a-f0-9]+_compute)\(", text, re.M)
narrow = re.findall(r"^extern uint16_t (kswiftk_scalar_[a-f0-9]+_compute)\(", text, re.M)
assert len(wide) == len(narrow) == 1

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
#include "TypedScalar.c"

static bool prepared;
static unsigned calls;
static uint64_t receiverResult;
static uint16_t contextResult;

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

int main(void) {{
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == 0);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == UINT8_MAX);
    assert(calls == 0);
    prepared = true;
    receiverResult = UINT32_MAX;
    contextResult = 2;
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == UINT32_MAX);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == 2);
    receiverResult = UINT64_MAX;
    contextResult = UINT16_MAX;
    assert(kswiftk_lean_jvm_implicit_receiver_plan(1) == 0);
    assert(kswiftk_lean_parser_jvm_imported_context_arguments(1, 2, 3, 4, 1, 0) == UINT8_MAX);
    assert(calls == 4);
}}
""")
PY

"${CC:-cc}" -std=c11 -Wall -Wextra -Werror "$tmp/abi.c" -o "$tmp/abi"
"$tmp/abi"
echo "PASS: generated scalar legacy ABI and failure sentinels"
