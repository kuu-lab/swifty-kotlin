#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESCRIBE_LEAN="$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
GENERATE_PY="$REPO_ROOT/Scripts/lean_bindings/Generate.py"

work_dir="$(mktemp -d "${TMPDIR:-/tmp}/kswiftk-describe-test.XXXXXX")"
trap 'rm -rf "$work_dir"' EXIT

python3 -B - "$GENERATE_PY" "$work_dir" <<'PY'
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]).parent))
import Generate

out = Path(sys.argv[2]) / "gen"
out.mkdir()

color_enum = {
    "kind": "enum",
    "name": "ParserProofs.Demo.Color",
    "cases": ["default", "class", "red"],
}
mode_enum = {
    "kind": "enum",
    "name": "ParserProofs.Runtime.DemoScalar.Mode",
    "cases": ["fast", "slow"],
}

ops = [
    {
        "module": "ParserProofs.Runtime.DemoWord",
        "signature": {
            "abi": "word",
            "function": "ParserProofs.Runtime.DemoWord.run",
            "input": {
                "name": "ParserProofs.Runtime.DemoWord.Input",
                "fields": [
                    ["color", color_enum],
                    ["optColor", {"kind": "option", "inner": color_enum}],
                    ["optBool", {"kind": "option", "inner": "Bool"}],
                    ["optU8", {"kind": "option", "inner": "UInt8"}],
                    ["optU64", {"kind": "option", "inner": "UInt64"}],
                    ["optNat", {"kind": "option", "inner": "Nat"}],
                ],
            },
            "output": {
                "name": "ParserProofs.Runtime.DemoWord.Result",
                "fields": [
                    ["color", color_enum],
                    ["optColor", {"kind": "option", "inner": color_enum}],
                    ["optU64", {"kind": "option", "inner": "UInt64"}],
                    ["optNat", {"kind": "option", "inner": "Nat"}],
                ],
            },
        },
    },
    {
        "module": "ParserProofs.Runtime.DemoScan",
        "signature": {
            "abi": "word",
            "function": "ParserProofs.Runtime.DemoScan.run",
            "input": {
                "name": "ParserProofs.Runtime.DemoScan.Input",
                "fields": [
                    ["items", "Array UInt64"],
                    ["color", color_enum],
                    ["optIndex", {"kind": "option", "inner": "Nat"}],
                ],
            },
            "output": {
                "name": "ParserProofs.Runtime.DemoScan.Result",
                "fields": [
                    ["optIndex", {"kind": "option", "inner": "Nat"}],
                    ["color", color_enum],
                ],
            },
        },
    },
    {
        "module": "ParserProofs.Runtime.DemoScalar",
        "signature": {
            "abi": "scalar",
            "function": "ParserProofs.Runtime.DemoScalar.run",
            "input": {
                "name": "ParserProofs.Runtime.DemoScalar.Input",
                "fields": [
                    ["flag", "Bool"],
                    ["mode", mode_enum],
                    ["optColor", {"kind": "option", "inner": color_enum}],
                    ["optBool", {"kind": "option", "inner": "Bool"}],
                    ["optU8", {"kind": "option", "inner": "UInt8"}],
                ],
            },
            "output": {
                "name": "ParserProofs.Runtime.DemoScalar.Result",
                "fields": [
                    ["flag", "Bool"],
                    ["mode", mode_enum],
                    ["optColor", {"kind": "option", "inner": color_enum}],
                    ["optU8", {"kind": "option", "inner": "UInt8"}],
                ],
            },
        },
    },
]

Generate.generate(ops, out)

generated_swift = (out / "Generated.swift").read_text()
scalar_swift = (out / "Scalar.swift").read_text()
typed_scalar_lean = (out / "TypedScalar.lean").read_text()

# Shared enum emitted once with escaped Swift keywords.
assert generated_swift.count("enum LeanDemoColor:") == 1
assert "case `default` = 0" in generated_swift
assert "case `class` = 1" in generated_swift
assert "case red = 2" in generated_swift
assert "enum LeanDemoScalarMode: UInt8" in generated_swift

# Word batch widths: color(1) + optColor(1) + optBool(1) + optU8(1) + optU64(2) + optNat(2) = 8
assert "static let inputWidth = 8" in generated_swift
# Word output widths: color(1) + optColor(1) + optU64(2) + optNat(2) = 6
assert "static let outputWidth = 6" in generated_swift
# Scan fixed output widths: optIndex(2) + color(1) = 3
assert "static var fixedOutputWidth: Int { 3 }" in generated_swift

# Scalar ABI checks: 1 + 1 + 2 + 9 = 13 bits -> UInt16 carrier
assert "-> UInt16" in scalar_swift
assert "guard let mode = LeanDemoScalarMode(" in scalar_swift
assert "decode_optColor" in typed_scalar_lean
assert "0xffff" in typed_scalar_lean

# Option UInt64 must be rejected by scalar ABI.
bad_scalar = [
    {
        "module": "ParserProofs.Runtime.BadScalar",
        "signature": {
            "abi": "scalar",
            "function": "ParserProofs.Runtime.BadScalar.run",
            "input": {
                "name": "ParserProofs.Runtime.BadScalar.Input",
                "fields": [["x", {"kind": "option", "inner": "UInt64"}]],
            },
            "output": {
                "name": "ParserProofs.Runtime.BadScalar.Result",
                "fields": [["y", "UInt8"]],
            },
        },
    }
]
try:
    Generate.generate(bad_scalar, out)
    raise AssertionError("expected scalar ABI rejection for Option UInt64")
except ValueError:
    pass

print("PASS: Generate.py and Scalar.py enum/Option codegen tests")
PY

# Verify Describe.lean rejects unsupported inductives and accepts simple enums + Option.
cat > "$work_dir/describe_accept.lean" <<EOF
import Lean
$(awk '!/^import Lean$/' "$DESCRIBE_LEAN")

namespace DescribeTest

inductive Color where
  | red | green | blue

structure Input where
  color : Color
  optColor : Option Color
  optBool : Option Bool
  optU8 : Option UInt8
  optU64 : Option UInt64
  optNat : Option Nat

structure Result where
  color : Color
  optNat : Option Nat

end DescribeTest

open Lean Meta Elab Command in
#eval show MetaM Unit from do
  let json ← describeRecord \`\`DescribeTest.Input
  IO.println json.compress
EOF

describe_out="$(cd "$REPO_ROOT/Sources/LeanParser" && lean "$work_dir/describe_accept.lean")"
python3 -B - "$describe_out" <<'PY'
import json
import sys

schema = json.loads(sys.argv[1].strip())
fields = dict(schema["fields"])
assert fields["color"] == {"kind": "enum", "name": "DescribeTest.Color", "cases": ["red", "green", "blue"]}
assert fields["optColor"] == {"kind": "option", "inner": {"kind": "enum", "name": "DescribeTest.Color", "cases": ["red", "green", "blue"]}}
assert fields["optBool"] == {"kind": "option", "inner": "Bool"}
assert fields["optU8"] == {"kind": "option", "inner": "UInt8"}
assert fields["optU64"] == {"kind": "option", "inner": "UInt64"}
assert fields["optNat"] == {"kind": "option", "inner": "Nat"}
print("PASS: Describe.lean accepted enum and Option schema")
PY

check_reject() {
  local label="$1"
  local decls="$2"
  local file="$work_dir/reject_${label}.lean"
  cat > "$file" <<EOF
import Lean
$(awk '!/^import Lean$/' "$DESCRIBE_LEAN")

namespace DescribeReject
$decls
end DescribeReject

open Lean Meta Elab Command in
#eval show MetaM Unit from do
  let _ ← describeRecord \`\`DescribeReject.BadInput
EOF
  if (cd "$REPO_ROOT/Sources/LeanParser" && lean "$file" >/dev/null 2>&1); then
    echo "FAIL: Describe.lean should have rejected $label" >&2
    exit 1
  fi
}

check_reject "payload_inductive" '
inductive WithPayload where
  | a
  | b (x : Nat)
structure BadInput where
  x : WithPayload
'

check_reject "nested_option" '
structure BadInput where
  x : Option (Option Nat)
'

check_reject "option_bytearray" '
structure BadInput where
  x : Option ByteArray
'

check_reject "structure_field" '
structure Inner where
  a : UInt8
structure BadInput where
  x : Inner
'

echo "PASS: Describe.lean rejected unsupported inductive and Option shapes"
