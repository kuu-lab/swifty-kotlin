#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/test-lean-bindings-types.XXXXXX")"
trap 'rm -rf "$TMP_DIR"' EXIT

# 1. Python generator unit tests (FieldTypes, Generate, Scalar).
python3 -B - "$REPO_ROOT/Scripts/lean_bindings" "$TMP_DIR/py_out" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
import FieldTypes
import Generate
import Scalar

out = Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)

enum_a = {"kind": "enum", "name": "ParserProofs.Demo.Mode", "cases": ["in", "default", "class"]}
enum_b = {"kind": "enum", "name": "ParserProofs.TopEnum", "cases": ["alpha", "beta"]}
enum_256 = {"kind": "enum", "name": "ParserProofs.Wide.Byte256", "cases": [f"c{i}" for i in range(256)]}

assert FieldTypes.enum_raw_type(256) == "UInt8"
assert FieldTypes.option_enum_raw_type(255) == "UInt8"
assert FieldTypes.option_enum_raw_type(256) == "UInt16"
assert FieldTypes.enum_bit_width(1) == 1
assert FieldTypes.enum_bit_width(2) == 1
assert FieldTypes.enum_bit_width(3) == 2
assert FieldTypes.enum_bit_width(4) == 2
assert FieldTypes.enum_bit_width(5) == 3
assert FieldTypes.option_enum_bit_width(1) == 1
assert FieldTypes.option_enum_bit_width(3) == 2
assert FieldTypes.option_enum_bit_width(4) == 3

# Verify Swift enum rendering and escaping.
ops = [
    {
        "module": "ParserProofs.Runtime.Demo",
        "signature": {
            "abi": "scalar",
            "function": "ParserProofs.Runtime.Demo.run",
            "input": {"name": "ParserProofs.Runtime.Demo.In", "fields": [
                ["mode", enum_a],
                ["optWide", {"kind": "option", "inner": enum_256}],
            ]},
            "output": {"name": "ParserProofs.Runtime.Demo.Out", "fields": [
                ["top", enum_b],
                ["flag", "Bool"],
            ]},
        },
    }
]
Generate.generate(ops, out)
gen_swift = (out / "Generated.swift").read_text()
scalar_swift = (out / "Scalar.swift").read_text()
scalar_lean = (out / "TypedScalar.lean").read_text()

assert "enum LeanBindings {" in gen_swift
assert "case `in` = 0" in gen_swift
assert "case `default` = 1" in gen_swift
assert "case `class` = 2" in gen_swift
assert "let optWide: LeanBindings.Wide.Byte256?" in gen_swift
assert "UInt16($0.rawValue) + 1" in scalar_swift
assert "def decodeOptEnum_0 : UInt16 → Option (Option _root_.ParserProofs.Wide.Byte256)" in scalar_lean
assert "_root_.ParserProofs.Demo.Mode.«in»" in scalar_lean

# Mixed-width fields exercise the shared offsets in all three word layouts.
mixed_inputs = [["maybe", {"kind": "option", "inner": "UInt16"}], ["mode", enum_a], ["flag", "Bool"]]
mixed_outputs = [["maybe", {"kind": "option", "inner": "Bool"}], ["top", enum_b]]
for inputs, outputs, input_base, output_base in (
    (mixed_inputs, mixed_outputs, "1 + i * 4 + ", "i * 3 + "),
    ([["bytes", "ByteArray"]] + mixed_inputs, mixed_outputs, "2 + packedWords + ", ""),
    (mixed_inputs, mixed_outputs + [["words", "Array UInt64"]], "1 + ", ""),
):
    decoded, encoded = {}, {}
    body = "\n".join(Generate.lean_operation("Demo.run", inputs, outputs, 1, decoded, encoded))
    # Option consumes two words, not one; following enum and flag keep their slots.
    assert f"readWord ctx ({input_base}0).toUInt64" in body
    assert f"readWord ctx ({input_base}1).toUInt64" in body
    assert f"readWord ctx ({input_base}2).toUInt64" in body
    assert f"readWord ctx ({input_base}3).toUInt64" in body
    if output_base:
        assert f"writeWord ctx ({output_base}2).toUInt64 (encodeEnum_0 result.top)" in body
    else:
        assert "writeWord ctx (2 : UInt64) (encodeEnum_0 result.top)" in body
    assert decoded[enum_a["name"]][0] == "decodeEnum_0"
    assert encoded[enum_b["name"]][0] == "encodeEnum_0"
    if outputs[-1][1] == "Array UInt64":
        assert "writeWord ctx (3 + j).toUInt64" in body

# Bulk array output is scan-specific even for the same function name.
bulk_name = "ParserProofs.Runtime.DeflateHuffman.run"
bulk_scan = "\n".join(Generate.lean_scan_operation(
    bulk_name, [["words", "Array UInt64"]], [["cells", "Array UInt64"]], 1, {}, {}
))
bulk_fixed = "\n".join(Generate.lean_fixed_variable_operation(
    bulk_name, [["count", "UInt64"]], [["cells", "Array UInt64"]], 1, {}, {}
))
assert "writeWords ctx 0 result.cells" in bulk_scan
assert "writeWords ctx" not in bulk_fixed
assert "writeWord ctx (0 + j).toUInt64" in bulk_fixed
assert "return ((0 + outCount) : Nat).toUInt64" in bulk_scan and "return ((0 + outCount) : Nat).toUInt64" in bulk_fixed

# A scalar operation's Swift records do not need a word transport wrapper.
record_only = Generate.swift_operation("ScalarOnly", [["flag", "Bool"]], [["mode", enum_a]], None)
assert record_only == Generate.swift_records("ScalarOnly", [["flag", "Bool"]], [["mode", enum_a]])
assert not any("LeanWordRequest" in line or "LeanScanRequest" in line for line in record_only)
for operation, args in (
    (Generate.lean_scan_operation, [["bytes", "ByteArray"]]),
    (Generate.lean_fixed_variable_operation, [["count", "UInt64"]]),
):
    try:
        operation("Demo.bad", args, [["array", "Array UInt64"], ["tail", "UInt64"]], 1, {}, {})
    except ValueError as error:
        assert str(error) == "Array UInt64 output must be the only array output and come last in Demo.bad"
    else:
        raise AssertionError("accepted non-trailing array output")

# Reordering enum cases must change both word key and scalar symbol.
enum_a_reordered = {"kind": "enum", "name": "ParserProofs.Demo.Mode", "cases": ["default", "in", "class"]}
op1 = ops[0]["signature"]
op2 = json.loads(json.dumps(op1))
op2["input"]["fields"][0][1] = enum_a_reordered
h1 = hashlib.sha256(json.dumps(["scalar-v1", op1], sort_keys=True, separators=(",", ":")).encode()).hexdigest()
h2 = hashlib.sha256(json.dumps(["scalar-v1", op2], sort_keys=True, separators=(",", ":")).encode()).hexdigest()
assert h1 != h2, "reordering enum cases must change scalar symbol hash"

# Reject unsupported scalar ABI outputs: Option UInt64, Nat, >= 64 bits.
for bad_out in (
    [["x", {"kind": "option", "inner": "UInt64"}]],
    [["x", "Nat"]],
    [["a", "UInt32"], ["b", "UInt32"]],
    [["a", {"kind": "option", "inner": "UInt32"}], ["b", "UInt32"]],
):
    bad_op = [{
        "module": "ParserProofs.Runtime.Bad",
        "signature": {
            "abi": "scalar",
            "function": "ParserProofs.Runtime.Bad.run",
            "input": {"name": "In", "fields": [["x", "UInt8"]]},
            "output": {"name": "Out", "fields": bad_out},
        },
    }]
    try:
        Scalar.generate_scalars(bad_op, out)
    except ValueError:
        pass
    else:
        raise AssertionError(f"expected Scalar.generate_scalars to reject {bad_out}")

# Reject Swift enum path collision (ParserProofs.Foo.E vs Foo.E).
collision_ops = [
    {
        "module": "ParserProofs.Runtime.C1",
        "signature": {
            "abi": "word",
            "function": "ParserProofs.Runtime.C1.run",
            "input": {"name": "In1", "fields": [["a", {"kind": "enum", "name": "ParserProofs.Foo.E", "cases": ["x"]}]]},
            "output": {"name": "Out1", "fields": [["b", "Bool"]]},
        },
    },
    {
        "module": "ParserProofs.Runtime.C2",
        "signature": {
            "abi": "word",
            "function": "ParserProofs.Runtime.C2.run",
            "input": {"name": "In2", "fields": [["a", {"kind": "enum", "name": "Foo.E", "cases": ["x"]}]]},
            "output": {"name": "Out2", "fields": [["b", "Bool"]]},
        },
    },
]
try:
    FieldTypes.collect_enums(collision_ops)
except ValueError:
    pass
else:
    raise AssertionError("expected Swift enum path collision error")

# Large-message operations use the shared word-packing helper; ordinary
# ByteArray operations continue to use their existing generated encoder.
for feature, fixed in (("SourceLineStarts", []), ("CompactMetadataStrings", [["fieldCount", "UInt64"]]),
                       ("OrdinaryShortScan", [])):
    scan_op = {"module": "ParserProofs.Runtime." + feature,
               "signature": {"abi": "word", "function": "ParserProofs.Runtime." + feature + ".run",
                             "input": {"name": "Input", "fields": [["bytes", "ByteArray"]] + fixed},
                             "output": {"name": "Result", "fields": [["words", "Array UInt64"]]}}}
    Generate.generate([scan_op], out)
    rendered = (out / "Generated.swift").read_text()
    uses_helper = "Self.encodeByteInvocationWords" in rendered
    assert uses_helper == (feature != "OrdinaryShortScan")

pair = [["names", "ByteArray"], ["nodes", "Array UInt64"]]
pair_result = [["valid", "Bool"], ["byteCount", "UInt64"], ["packedBytes", "Array UInt64"]]
framed = "\n".join(Generate.lean_operation("Demo.pair", pair, pair_result, 1, {}, {}))
assert "if size.toNat < 2 + packedWords" in framed
assert "for j in [start:size.toNat]" in framed and "nodes := tail" in framed
sender = "\n".join(Generate.swift_operation("Pair", pair, pair_result, 1))
assert "encodeByteInvocationWords(self.names, fixedWordCount: self.nodes.count)" in sender
assert "words.append(contentsOf: self.nodes)" in sender
for malformed in [pair[::-1], pair + [["count", "UInt64"]], [pair[0], pair[0]]]:
    try:
        Generate.lean_operation("Demo.invalid", malformed, pair_result, 1, {}, {})
    except ValueError:
        pass
    else:
        raise AssertionError("unexpected multi-array frame")

# Nullary legacy table export must keep its two-argument C ABI even though
# the generated typed caller has a one-field request.
table_op = {
    "module": "ParserProofs.Runtime.DeflateRuntime",
    "signature": {
        "abi": "word",
        "function": "ParserProofs.Runtime.DeflateBackReferenceFFI.run",
        "input": {"name": "ParserProofs.Runtime.DeflateBackReferenceFFI.Input", "fields": [["distance", "Bool"]]},
        "output": {"name": "ParserProofs.Runtime.DeflateBackReferenceFFI.Result", "fields": [["words", "Array UInt64"]]},
    },
}
Generate.generate([table_op], out)
table_c = (out / "TypedDispatch.c").read_text()
assert table_c.count("uint64_t kswiftk_lean_parser_deflate_back_reference_tables(uint64_t *output, size_t capacity)") == 1
assert "kswiftk_lean_bridge_run_word_plan(NULL, 0, output, capacity," in table_c
assert "kswiftk_lean_deflate_back_reference_tables_compute);" in table_c
table_swift = (out / "Generated.swift").read_text()
assert "let distance: Bool" in table_swift and "let words: [UInt64]" in table_swift
bad_table = json.loads(json.dumps(table_op))
bad_table["signature"]["input"]["fields"][0][1] = "UInt8"
try:
    Generate.generate([bad_table], out)
except ValueError as error:
    assert "legacy nullary word-plan export shape changed" in str(error)
else:
    raise AssertionError("legacy nullary word-plan ABI shape silently changed")

# A native-word borrowed count array plus three scalar arguments remains a
# direct generated call on the Huffman decode hot path, with its old symbol.
decode_op = {
    "module": "ParserProofs.Runtime.DeflateRuntime",
    "signature": {
        "abi": "word",
        "function": "ParserProofs.Runtime.DeflateHuffmanDecodeFFI.run",
        "input": {"name": "ParserProofs.Runtime.DeflateHuffmanDecodeFFI.Input", "fields": [
            ["counts", "List Nat"], ["word", "UInt64"], ["available", "UInt8"], ["maxLength", "UInt8"],
        ]},
        "output": {"name": "ParserProofs.Runtime.DeflateHuffmanDecodeFFI.Result", "fields": [["encoded", "UInt64"]]},
    },
}
Generate.generate([decode_op], out)
decode_c = (out / "TypedDispatch.c").read_text()
assert decode_c.count("uint64_t kswiftk_lean_parser_deflate_huffman_decode(const intptr_t *counts, uint64_t word, uint8_t available, uint8_t maxLength)") == 1
assert "lean_usize_to_nat((size_t)counts[i])" in decode_c
assert "kswiftk_lean_deflate_huffman_decode_compute(values, word, available, maxLength)" in decode_c
decode_swift = (out / "Generated.swift").read_text()
assert "struct DeflateHuffmanDecodeFFIDirect: Sendable" in decode_swift
assert "guard counts.count > Int(maxLength) else { return nil }" in decode_swift
assert "@convention(c) (UnsafePointer<Int>, UInt64, UInt8, UInt8) -> UInt64" in decode_swift
for field, value in ((1, "UInt32"), (2, "UInt16"), (3, "UInt16")):
    wrong = json.loads(json.dumps(decode_op))
    wrong["signature"]["input"]["fields"][field][1] = value
    try:
        Generate.generate([wrong], out)
    except ValueError as error:
        assert "legacy native-int array/scalar export shape changed" in str(error)
    else:
        raise AssertionError("legacy native-int array/scalar ABI shape silently changed")

# Source line indexing uses both existing bulk transports without changing its
# word request frame, operation key, or Swift result layout.
line_starts_op = {
    "module": "ParserProofs.Runtime.FrontendLexerRuntime",
    "signature": {
        "abi": "word",
        "function": "ParserProofs.Runtime.SourceLineStarts.run",
        "input": {"name": "ParserProofs.Runtime.SourceLineStarts.Input", "fields": [["bytes", "ByteArray"]]},
        "output": {"name": "ParserProofs.Runtime.SourceLineStarts.Result", "fields": [["starts", "Array UInt64"]]},
    },
}
Generate.generate([line_starts_op], out)
sw = (out / "Generated.swift").read_text()
dispatch = (out / "TypedDispatch.c").read_text()
typed = "".join(p.read_text() for p in out.glob("TypedDispatch*.lean"))
assert "let byteArray := readBytes ctx 2 byteCount.toUInt64" in typed
assert "writeWords ctx 0 result.starts" in typed
assert "arr.push" not in typed and "result.starts.getD" not in typed
assert "let bytes: [UInt8]" in sw and "let starts: [UInt64]" in sw
assert "kswiftk_typed_op_" in dispatch

# Compact metadata string tables use both existing bulk transports. The
# fixed field count follows the packed byte array in the unchanged v1 frame.
metadata_strings_op = {
    "module": "ParserProofs.Runtime.CompactMetadataWireRuntime",
    "signature": {
        "abi": "word",
        "function": "ParserProofs.Runtime.CompactMetadataStrings.run",
        "input": {"name": "ParserProofs.Runtime.CompactMetadataStrings.ScanInput",
                  "fields": [["bytes", "ByteArray"], ["fieldCount", "UInt64"]]},
        "output": {"name": "ParserProofs.Runtime.CompactMetadataStrings.ScanResult",
                   "fields": [["words", "Array UInt64"]]},
    },
}
Generate.generate([metadata_strings_op], out)
typed = "".join(p.read_text() for p in out.glob("TypedDispatch*.lean"))
assert "let byteArray := readBytes ctx 2 byteCount.toUInt64" in typed
assert "fieldCount := (readWord ctx (2 + packedWords + 0).toUInt64)" in typed
assert "writeWords ctx 0 result.words" in typed
assert "arr.push" not in typed and "result.words.getD" not in typed

# JSON-RPC frame transport keeps its packed v1 layout and both fixed limits.
jsonrpc_op = {
    "module": "ParserProofs.Runtime.LSPDocumentAndCodeActionRuntime",
    "signature": {
        "abi": "word",
        "function": "ParserProofs.Runtime.JSONRPCFrame.run",
        "input": {"name": "ParserProofs.Runtime.JSONRPCFrame.Input",
                  "fields": [["bytes", "ByteArray"], ["maxBody", "UInt64"], ["maxHeader", "UInt64"]]},
        "output": {"name": "ParserProofs.Runtime.JSONRPCFrame.Result",
                   "fields": [["action", "UInt64"], ["first", "UInt64"], ["second", "UInt64"], ["third", "UInt64"]]},
    },
}
Generate.generate([jsonrpc_op], out)
typed = "".join(p.read_text() for p in out.glob("TypedDispatch*.lean"))
assert "let byteArray := readBytes ctx 2 byteCount.toUInt64" in typed
assert "opaque readBytes (ctx : USize) (index byteCount : UInt64) : ByteArray" in typed
assert "2 + packedWords + 2" in typed
assert "maxBody := (readWord ctx (2 + packedWords + 0).toUInt64)" in typed
assert "maxHeader := (readWord ctx (2 + packedWords + 1).toUInt64)" in typed
assert "arr.push" not in typed

# Borrowed-token scanners do not go through the word/scalar materializing transports.
window_op = {
    "module": "ParserProofs.Runtime.FrontendLexerRuntime",
    "signature": {
        "abi": "borrowedQueryScan", "function": "ParserProofs.Runtime.SourcePositionsFFI.computeWindow",
        "parameters": ["USize", "USize", "USize", "Int", "Int", "Bool"],
        "result": "ParserProofs.SourcePositions.Window",
        "callback": {"function": "ParserProofs.Runtime.SourcePositionsFFI.readLineStart",
                     "parameters": ["USize", "USize"], "result": "USize"},
    },
}
Generate.generate([window_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "input->starts[index]" in dispatch and "lean_int64_to_int(coordinate)" in dispatch
assert "lean_int64_to_int(character)" in dispatch and "lean_dec(window)" in dispatch
assert "malloc(" not in dispatch and "memcpy(" not in dispatch and "lean_alloc" not in dispatch
assert "struct SourceWindowQuery: Sendable" in swift and "UnsafeBufferPointer<Int>" in swift
assert "Array(" not in swift and "Range<Int>" in swift
callback = window_op["signature"]["callback"]
for key, value in (("result", "USize"), ("parameters", ["USize"] * 6),
                   ("callback", dict(callback, result="UInt64")),
                   ("callback", dict(callback, parameters=["USize"])),
                   ("callback", dict(callback, function="Other.readLineStart"))):
    bad = json.loads(json.dumps(window_op))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan source window" in str(error)
    else:
        raise AssertionError(f"accepted invalid line index query: {key}={value}")

fingerprint_op = {
    "module": "ParserProofs.Runtime.HashingRuntime",
    "signature": {
        "abi": "borrowedByteScan", "function": "ParserProofs.Runtime.FileFingerprintSHA256.digest",
        "parameters": ["USize", "USize"], "result": "ByteArray",
        "callbacks": [
            {"function": "ParserProofs.Runtime.FileFingerprintSHA256." + name,
             "parameters": ["USize", "USize"], "result": result}
            for name, result in (("readByte", "UInt8"), ("readWord", "UInt32"))
        ],
    },
}
Generate.generate([fingerprint_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_file_sha256_digest((size_t)&input, count)" in dispatch
assert "lean_sarray_size(digest) == 32" in dispatch and "lean_dec(digest)" in dispatch
assert "malloc(" not in dispatch and "lean_alloc_sarray" not in dispatch
assert dispatch.count("memcpy(") == 1 and "memcpy(output, lean_sarray_cptr(digest), 32)" in dispatch
assert "struct FileFingerprintDigest: Sendable" in swift and "UnsafeRawBufferPointer" in swift
callbacks = fingerprint_op["signature"]["callbacks"]
for key, value in (("function", "Unknown.digest"), ("result", "UInt64"),
                   ("parameters", ["USize"]), ("callbacks", callbacks[:1]),
                   ("callbacks", callbacks[::-1]), ("callbacks", callbacks + callbacks[:1]),
                   ("callbacks", [callbacks[0], dict(callbacks[1], result="UInt8")]),
                   ("callbacks", [dict(callbacks[0], parameters=["USize"]), callbacks[1]])):
    bad = json.loads(json.dumps(fingerprint_op))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedByteScan" in str(error)
    else:
        raise AssertionError(f"accepted invalid fingerprint signature: {key}={value}")

borrowed_ops = [{
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedTokenScan", "function": function,
                  "parameters": ["USize", "USize"], "result": "IO UInt64"},
} for function in Generate.BORROWED_TOKEN_SCAN_EXPORTS]
Generate.generate(borrowed_ops, out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
for name, entry, compute in Generate.BORROWED_TOKEN_SCAN_EXPORTS.values():
    assert f"uint64_t {entry}(void *state, read_token_fn read_token, size_t count)" in dispatch
    assert f"{compute}((size_t)&callbacks, count)" in dispatch
    assert f'struct {name}: Sendable' in swift and f'resolve("{entry}")' in swift
assert dispatch.count("kswiftk_lean_bridge_prepare_thread()") == 2
assert dispatch.count("kswiftk_lean_bridge_unpack_uint64(") == 2
assert dispatch.count("parser_callbacks callbacks = {.state = state, .read_token = read_token};") == 2
assert "malloc(" not in dispatch and "memcpy(" not in dispatch and "kswiftk_typed_op_" not in dispatch
assert "LeanScanRequest" not in swift and "Array<" not in swift
for key, value in (("parameters", ["UInt64", "USize"]), ("parameters", ["USize"]),
                   ("result", "UInt64"), ("result", "IO UInt32"),
                   ("function", "ParserProofs.Runtime.Unknown.scan")):
    bad = json.loads(json.dumps(borrowed_ops[0]))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedTokenScan signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid borrowed scanner shape: {key}={value}")

start_ops = [{
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedTokenScan", "function": function,
                  "parameters": ["USize", "USize", "USize"], "result": "IO UInt64"},
} for function in Generate.BORROWED_TOKEN_START_SCAN_EXPORTS]
Generate.generate(borrowed_ops + start_ops, out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert swift.count("struct BorrowedTokenStartScan: Sendable") == 1
assert swift.count("extension BorrowedTokenStartScan") == 5
for function, (factory, entry, compute, failure) in Generate.BORROWED_TOKEN_START_SCAN_EXPORTS.items():
    c, method = Generate.borrowed_token_scan(next(op["signature"] for op in start_ops if op["signature"]["function"] == function))
    body = "\n".join(c)
    assert f"uint64_t {entry}(void *state, read_token_fn read_token, size_t count, size_t start)" in body
    assert f"{compute}((size_t)&callbacks, count, start)" in body
    assert f"return {failure};" in body
    assert f"static func {factory}" in swift and f'symbol: "{entry}"' in swift
assert dispatch.count("kswiftk_lean_bridge_prepare_thread()") == 7
assert dispatch.count("kswiftk_lean_bridge_unpack_uint64(") == 7
assert dispatch.count("parser_callbacks callbacks = {.state = state, .read_token = read_token};") == 7
assert "malloc(" not in dispatch and "memcpy(" not in dispatch and "kswiftk_typed_op_" not in dispatch
for key, value in (("parameters", ["USize", "USize"]), ("parameters", ["USize", "USize", "UInt64"]),
                   ("parameters", ["USize"] * 4), ("result", "UInt64"),
                   ("function", "TypeArguments.FFI.unknownScan")):
    bad = json.loads(json.dumps(start_ops[0]))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedTokenScan signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid start scanner shape: {key}={value}")

extra_ops = [{
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedTokenScan", "function": function,
                  "parameters": ["USize", "USize"] + [kind for _, kind in extra], "result": result},
} for function, (_, _, _, extra, result, _) in Generate.BORROWED_TOKEN_EXTRA_SCAN_EXPORTS.items()]
Generate.generate(borrowed_ops + start_ops + extra_ops, out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
for op in extra_ops:
    function = op["signature"]["function"]
    name, entry, compute, extra, result, failure = Generate.BORROWED_TOKEN_EXTRA_SCAN_EXPORTS[function]
    c, handle = Generate.borrowed_token_scan(op["signature"])
    body = "\n".join(c)
    assert f"{compute}((size_t)&callbacks, count" + "".join(f", {field}" for field, _ in extra) in body
    assert f"return {failure};" in body and f"struct {name}: Sendable" in swift
    assert ("kswiftk_lean_bridge_unpack_uint64(" in body) == (result == "IO UInt64")
    assert f'resolve("{entry}")' in swift
    for key, value in (("parameters", ["USize", "USize"]), ("parameters", ["USize"] * 7),
                       ("result", "UInt64" if result == "IO UInt64" else "IO UInt64")):
        bad = json.loads(json.dumps(op))
        bad["signature"][key] = value
        try:
            Generate.generate([bad], out)
        except ValueError as error:
            assert "unsupported borrowedTokenScan signature" in str(error)
        else:
            raise AssertionError(f"accepted mismatched extra scanner shape: {key}={value}")
assert dispatch.count("kswiftk_lean_bridge_prepare_thread()") == 11
assert dispatch.count("kswiftk_lean_bridge_unpack_uint64(") == 10
assert dispatch.count("parser_callbacks callbacks = {.state = state, .read_token = read_token};") == 11
assert "malloc(" not in dispatch and "memcpy(" not in dispatch and "kswiftk_typed_op_" not in dispatch

# Borrowed Unicode scalar transport is neither owned ByteArray nor token ABI.
borrowed_scalar_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedScalarScan", "function": "ParserProofs.Runtime.TemplateIdentifierScan.run",
                  "parameters": ["USize", "USize", "UInt8"], "result": "USize"},
}
Generate.generate([borrowed_scalar_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "size_t kswiftk_lean_parser_template_identifier(const uint8_t *bytes, size_t count, uint8_t mode, kswiftk_classify_scalar_fn classify)" in dispatch
assert "if (count == 0) return 0;" in dispatch
assert "kswiftk_lean_template_identifier_run((size_t)&input, count, mode)" in dispatch
assert "input->classify(input->bytes + index, input->count - index)" in dispatch
assert "malloc(" not in dispatch and "memcpy(" not in dispatch and "lean_object" not in dispatch
assert "struct TemplateIdentifierBorrowedScalarScan: Sendable" in swift
assert 'resolve("kswiftk_lean_parser_template_identifier")' in swift
assert "LeanScanRequest" not in swift and "Array<" not in swift
for key, value in (("parameters", ["USize", "USize", "UInt64"]),
                   ("parameters", ["USize", "USize"]), ("result", "UInt64"),
                   ("result", "IO UInt64"), ("function", "ParserProofs.Runtime.Unknown.scan"),
                   ("input", {"fields": []})):
    bad = json.loads(json.dumps(borrowed_scalar_op))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedScalarScan signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid borrowed scalar shape: {key}={value}")

borrowed_event_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedScalarEventScan", "function": "ParserProofs.Runtime.StringBodyScanFFI.compute",
                  "parameters": ["USize", "USize"], "result": "IO Unit"},
}
Generate.generate([borrowed_scalar_op, borrowed_event_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint32_t kswiftk_borrowed_scalar_at") == 1
assert "int32_t kswiftk_lean_parser_string_body_scan(const uint8_t *bytes, size_t count, kswiftk_classify_scalar_fn classify, void *output, kswiftk_emit_scalar_event_fn emit)" in dispatch
assert "kswiftk_borrowed_scalar_at(&io->input, index)" in dispatch
assert "io->emit(io->output, kind, start, end)" in dispatch
assert dispatch.count("lean_dec_ref(result);") == 1
assert "malloc(" not in dispatch and "memcpy(" not in dispatch
assert "struct StringBodyBorrowedScalarEventScan: Sendable" in swift
assert 'resolve("kswiftk_lean_parser_string_body_scan")' in swift
assert "LeanScanRequest" not in swift and "Array<" not in swift
for key, value in (("parameters", ["USize", "UInt64"]),
                   ("parameters", ["USize", "USize", "UInt8"]),
                   ("result", "IO UInt64"), ("result", "Unit"),
                   ("function", "ParserProofs.Runtime.Unknown.scan"), ("output", {"fields": []})):
    bad = json.loads(json.dumps(borrowed_event_op))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedScalarEventScan signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid borrowed scalar event shape: {key}={value}")

delegation_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.SecondaryConstructorDelegation.scanFrom",
                  "parameters": ["USize"] * 3, "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.SecondaryConstructorDelegation.emitScan",
                               "parameters": ["USize"] * 4, "result": "IO Unit"}},
}
Generate.generate([delegation_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_parser_secondary_constructor_delegation_scan(void *state, read_token_fn read_token" in dispatch
assert "kswiftk_lean_secondary_constructor_delegation((size_t)&io, count, start)" in dispatch
assert "case found(Kind, keywordIndex: Int, arguments: Range<Int>?)" in swift
for keys in [("parameters",), ("callback", "parameters")]:
    bad = json.loads(json.dumps(delegation_op))
    target = bad["signature"]
    for key in keys:
        target = target[key]
    target[-1] = "UInt32"
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan" in str(error)
    else:
        raise AssertionError("accepted a narrowed delegation scan index")

def token_callback_fixture(spec, signature):
    from unittest.mock import patch
    with patch.dict(Generate.BORROWED_TOKEN_CALLBACKS, {signature["function"]: spec}):
        Generate.generate([{"module": "ParserProofs.Runtime.BorrowedTokenTests", "signature": signature}], out)
    return (out / "TypedDispatch.c").read_text(), (out / "Generated.swift").read_text()


callback_scan = Generate.TokenCallback(
    "FeedbackScan", "test_feedback", "test_scan", (("USize", "start"),),
    "ParserProofs.Runtime.BorrowedTokenTests.feedback", "test_feedback_callback",
    (("USize", "index"),), callback_result="IO UInt64",
)
callback_shape = {
    "abi": "borrowedQueryScan", "function": "ParserProofs.Runtime.BorrowedTokenTests.scan",
    "parameters": ["USize"] * 3, "result": "IO UInt64",
    "callback": {"function": callback_scan.callback, "parameters": ["USize"] * 2, "result": "IO UInt64"},
}
dispatch, swift = token_callback_fixture(callback_scan, callback_shape)
assert "uint64_t (*callback)(void *, size_t), size_t count, size_t start" in dispatch
assert "lean_box_uint64(callbacks->callback(callbacks->state, index))" in dispatch
assert "typealias Callback = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64" in swift
assert "entry(state, reader, callback, count, start)" in swift
assert "withUnsafeMutablePointer" not in swift[swift.index("struct FeedbackScan:"):].split("\n}", 1)[0]
event_scan = callback_scan._replace(fields=(("UInt8", "kind"),) + tuple(
    ("USize", f"index{i}") for i in range(5)
), callback_result="IO Unit")
event_shape = json.loads(json.dumps(callback_shape))
event_shape["callback"].update(parameters=["USize", "UInt8"] + ["USize"] * 5, result="IO Unit")
dispatch, swift = token_callback_fixture(event_scan, event_shape)
assert "void (*callback)(void *, uint8_t, size_t, size_t, size_t, size_t, size_t)" in dispatch
assert "typealias Callback = @convention(c) (UnsafeMutableRawPointer, UInt8, Int, Int, Int, Int, Int) -> Void" in swift
try:
    token_callback_fixture(event_scan._replace(decode=Generate.secondary_constructor_result), event_shape)
except ValueError as error:
    assert "expected a fixed index result" in str(error)
else:
    raise AssertionError("accepted a tagged event as an untagged span")

inline_op = {
    "module": "ParserProofs.Runtime.InlineLoweringRuntime",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute",
                  "parameters": ["USize", "UInt64", "UInt32", "UInt64"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.InlineUnboxedArgumentFFI.readCallee",
                       "parameters": ["USize", "UInt64"], "result": "UInt32"},
                      {"function": "ParserProofs.Runtime.InlineUnboxedArgumentFFI.readDefinitionWord",
                       "parameters": ["USize", "UInt64", "UInt32"], "result": "UInt64"},
                  ]},
}
Generate.generate([inline_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "const void *state, size_t arg0, uint32_t arg1, uint64_t (*query1)(const void *, size_t, uint32_t), const uint32_t *words, size_t arg2" in dispatch
assert "kswiftk_lean_inline_argument_read_definition(size_t context, uint64_t input0, uint32_t input1)" in dispatch
assert "struct InlineUnboxedArgumentScan: Sendable" in swift
assert "case copy(UInt32), call(UInt32)" in swift
assert "typealias Query1 = @convention(c) (UnsafeRawPointer, Int, UInt32) -> UInt64" in swift
assert "func call<Instruction>" in swift and "instructions.withUnsafeBufferPointer" in swift
for index, field, value in [(0, "result", "UInt64"), (0, "parameters", ["USize", "USize"]),
                            (1, "result", "UInt32"), (1, "parameters", ["USize", "UInt64"])]:
    bad = json.loads(json.dumps(inline_op))
    bad["signature"]["callbacks"][index][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedMultiQueryScan shape" in str(error)
    else:
        raise AssertionError(f"accepted invalid inline definition callback: {index} {field}={value}")


arrow_op = {
    "module": "ParserProofs.Runtime.LambdaRuntime",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom",
                  "parameters": ["USize", "USize"], "result": "UInt64",
                  "callbacks": [
                      {"function": "TypeArguments.FFI.readToken", "parameters": ["USize", "USize"], "result": "UInt32"},
                      {"function": "ParserProofs.Runtime.LambdaArrowSelectionFFI.prefixValid",
                       "parameters": ["USize", "USize"], "result": "UInt8"},
                  ]},
}
Generate.generate([arrow_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "void *state, read_token_fn read_token, kswiftk_prefix_valid_fn prefix_valid, size_t count" in dispatch
assert "return kswiftk_lean_lambda_arrow_selection((size_t)&callbacks, count);" in dispatch
assert "kswiftk_lean_read_token(" not in dispatch
assert "struct LambdaArrowScan: Sendable" in swift
assert "withoutActuallyEscaping(prefixValid)" in swift
for index, field, value in [(0, "result", "UInt8"), (0, "function", "TypeArguments.FFI.other"),
                            (1, "result", "IO UInt8"), (1, "parameters", ["USize", "UInt32"])]:
    bad = json.loads(json.dumps(arrow_op))
    bad["signature"]["callbacks"][index][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported lambda arrow callback signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid arrow callback: {index} {field}={value}")

gc_ns = "ParserProofs.Runtime.GCRootLivenessFFI."
gc_op = {
    "module": "ParserProofs.Runtime.CoroutineGCRuntime",
    "signature": {"abi": "borrowedMultiQueryScan", "function": gc_ns + "compute",
                  "parameters": ["USize", "USize"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": gc_ns + "input", "parameters": ["USize", "USize"], "result": "UInt64"},
                      {"function": gc_ns + "getWord", "parameters": ["USize", "Bool", "USize"], "result": "IO UInt64"},
                      {"function": gc_ns + "setWord", "parameters": ["USize", "Bool", "USize", "UInt64"], "result": "IO Unit"},
                  ]},
}
Generate.generate([gc_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_gc_root_liveness(const uint64_t *input, size_t count, uint64_t *output, size_t capacity)" in dispatch
assert "return kswiftk_lean_bridge_run_gc_root_liveness(input, count, output, capacity," in dispatch
assert "kswiftk_lean_gc_root_liveness_compute);" in dispatch
assert "struct GCRootLivenessScan: Sendable" in swift
assert "output.withUnsafeMutableBufferPointer" in swift
for index, key, value in [(None, "parameters", ["USize", "UInt64"]), (None, "result", "UInt64"),
                          (0, "result", "IO UInt64"), (1, "parameters", ["USize", "USize", "Bool"]),
                          (2, "result", "IO UInt64"), (2, "function", gc_ns + "getWord")]:
    bad = json.loads(json.dumps(gc_op))
    signature = bad["signature"]
    target = signature if index is None else signature["callbacks"][index]
    target[key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported GC root liveness buffer signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid liveness signature: {index} {key}={value}")

constructor_op = {
    "module": "ParserProofs.Runtime.TypeInferenceRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI.firstDiagnosticFrom",
                  "parameters": ["USize", "USize"], "result": "UInt64",
                  "callback": {"function": "ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI.read",
                               "parameters": ["USize", "USize", "UInt8"], "result": "UInt8"}},
}
Generate.generate([constructor_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_constructor_inference_first_diagnostic(size_t flag0, const void *state, uint8_t (*query)(const void *, size_t, uint8_t))" in dispatch
assert "return kswiftk_lean_constructor_inference_first_diagnostic((size_t)&callbacks, flag0);" in dispatch
assert "if (flag0 == 0) return 0;" in dispatch
assert "struct ConstructorInferenceScan: Sendable" in swift
assert "case evidence = 1" in swift
assert "Selection(encoded: result, count: count)" in swift
for field, value in [("result", "IO UInt8"), ("parameters", ["USize", "UInt8", "USize"]),
                     ("function", "ParserProofs.Runtime.ListViewCheckContinuation.readWord")]:
    bad = json.loads(json.dumps(constructor_op))
    bad["signature"]["callback"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan callback" in str(error)
    else:
        raise AssertionError(f"accepted invalid constructor inference callback: {field}={value}")

list_view_op = {
    "module": "ParserProofs.Runtime.ListViewCheckRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.ListViewCheckContinuation.compute",
                  "parameters": ["USize", "USize", "UInt32"], "result": "USize",
                  "callback": {"function": "ParserProofs.Runtime.ListViewCheckContinuation.readWord",
                               "parameters": ["USize", "USize", "UInt8"], "result": "UInt64"}},
}
Generate.generate([list_view_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "size_t kswiftk_lean_parser_list_view_check_continuation(const void *state, uint64_t (*query)(const void *, size_t, uint8_t)" in dispatch
assert "return kswiftk_lean_list_view_check_continuation_compute((size_t)&callbacks, flag0, flag1);" in dispatch
assert "return SIZE_MAX;" in dispatch
assert "struct ListViewCheckContinuationScan: Sendable" in swift
assert "entry(pointer, { state, index, tag in" in swift
assert "case copyDestination = 1" in swift
for field, value in [("result", "IO UInt64"), ("result", "USize"),
                     ("parameters", ["USize", "UInt8", "USize"]),
                     ("function", "ParserProofs.Runtime.NormalCompletionFFI.ask")]:
    bad = json.loads(json.dumps(list_view_op))
    bad["signature"]["callback"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan callback" in str(error)
    else:
        raise AssertionError(f"accepted invalid list view query {field}")

completion_op = {
    "module": "ParserProofs.Runtime.KIRCoreRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.NormalCompletionFFI.decideFFI",
                  "parameters": ["USize", "UInt8", "Bool", "USize"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.NormalCompletionFFI.ask",
                               "parameters": ["USize", "UInt8", "USize"], "result": "IO Bool"}},
}
Generate.generate([completion_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_parser_normal_completion(void *state, uint8_t (*query)(void *, uint8_t, size_t)" in dispatch
assert "lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, input0, input1)))" in dispatch
assert "kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_normal_completion_decide(" in dispatch
assert "struct NormalCompletionScan: Sendable" in swift
assert "case inlineBodyCompletes = 13" in swift
assert "func call(_ shape: Shape, inlined: Bool, count: Int, query: (Kind, Int) -> Bool) -> UInt64" in swift
for field, value in [("result", "Bool"), ("result", "IO UInt8"),
                     ("parameters", ["USize", "UInt8", "UInt64"]),
                     ("function", "ParserProofs.Runtime.CallableInvocationScopeFFI.query")]:
    bad = json.loads(json.dumps(completion_op))
    bad["signature"]["callback"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan callback" in str(error)
    else:
        raise AssertionError(f"accepted invalid completion query {field}")

scope_op = {
    "module": "ParserProofs.Runtime.CallableReferenceToRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.CallableInvocationScopeFFI.compute",
                  "parameters": ["USize", "UInt8"], "result": "UInt8",
                  "callback": {"function": "ParserProofs.Runtime.CallableInvocationScopeFFI.query",
                               "parameters": ["USize", "UInt8", "USize"], "result": "USize"}},
}
Generate.generate([scope_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_parser_callable_invocation_scope(uint8_t flag0, const void *state, size_t (*query)(const void *, uint8_t, size_t))" in dispatch
assert "return kswiftk_lean_callable_invocation_scope_compute((size_t)&callbacks, flag0);" in dispatch
assert "return callbacks->query(callbacks->state, input0, input1);" in dispatch
assert "struct CallableInvocationScopeScan: Sendable" in swift
assert "func call(isLocal: Bool, query: (Kind, Int) -> UInt) -> Int?" in swift
assert "@convention(c) (UInt8, UnsafeRawPointer, Query) -> UInt8" in swift
for field, value in [("result", "IO USize"), ("result", "UInt64"),
                     ("parameters", ["USize", "USize", "UInt8"]),
                     ("function", "ParserProofs.Runtime.WasmFunctionNameFFI.query")]:
    bad = json.loads(json.dumps(scope_op))
    bad["signature"]["callback"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan callback" in str(error)
    else:
        raise AssertionError(f"accepted invalid invocation scope query {field}")

receiver_op = {
    "module": "ParserProofs.Runtime.SemaReceiverExtensionRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.ImplicitPropertyReceiverFFI.selectReceiver",
                  "parameters": ["USize"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.ImplicitPropertyReceiverFFI.probe",
                               "parameters": ["USize", "UInt8"], "result": "IO Bool"}},
}
Generate.generate([receiver_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, input0)))" in dispatch
assert "kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_implicit_property_receiver_select(" in dispatch
assert "struct ImplicitPropertyReceiverScan: Sendable" in swift
assert "func call(_ probe: (Candidate) -> Bool) -> Bool?" in swift
for field, value in [("result", "IO UInt8"), ("parameters", ["USize", "UInt64"]),
                     ("function", "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier")]:
    bad = json.loads(json.dumps(receiver_op))
    bad["signature"]["callback"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan callback" in str(error)
    else:
        raise AssertionError(f"accepted invalid implicit receiver probe {field}")

wasm_name_op = {
    "module": "ParserProofs.Runtime.WasmLoweringRuntime",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.WasmFunctionNameFFI.compute",
                  "parameters": ["USize", "UInt64"], "result": "UInt64",
                  "callback": {"function": "ParserProofs.Runtime.WasmFunctionNameFFI.query",
                               "parameters": ["USize", "UInt8", "UInt64"], "result": "UInt64"}},
}
Generate.generate([wasm_name_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "KSWIFTK_LEAN_INTERNAL uint64_t kswiftk_lean_wasm_function_name_query(" in dispatch
assert "return kswiftk_lean_wasm_function_name_end((size_t)&callbacks, flag0);" in dispatch
assert "struct WasmFunctionNameScan: Sendable" in swift
assert "query: (Kind, UInt64) -> UInt64?" in swift
assert "ask.pointee(kind, offset) ?? .max" in swift
for key, value in [("parameters", ["USize", "USize"]), ("result", "IO UInt64"),
                   ("callback", dict(wasm_name_op["signature"]["callback"], result="IO UInt64"))]:
    bad = json.loads(json.dumps(wasm_name_op))
    bad["signature"][key] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan" in str(error)
    else:
        raise AssertionError(f"accepted invalid Wasm name query {key}")

borrowed_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier",
                  "parameters": ["USize"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier",
                               "parameters": ["USize", "UInt8"], "result": "IO UInt8"}},
}
Generate.generate([borrowed_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_nominal_invoke_select_tier(const void *state, uint8_t (*query)(const void *, uint8_t))" in dispatch
assert "lean_io_result_mk_ok(lean_box(callbacks->query(callbacks->state, input0)))" in dispatch
assert "kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_nominal_invoke_select_tier" in dispatch
assert "struct NominalInvokeBorrowedQueryScan: Sendable" in swift
for field, value in (("result", "UInt64"), ("parameters", ["USize", "USize"]),
                     ("callback", {"function": "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier",
                                   "parameters": ["USize", "UInt64"], "result": "IO UInt8"}),
                     ("callback", {"function": "ParserProofs.Runtime.Unrelated.read",
                                   "parameters": ["USize", "UInt8"], "result": "IO UInt8"})):
    bad = json.loads(json.dumps(borrowed_query_op))
    bad["signature"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan" in str(error)
    else:
        raise AssertionError("accepted invalid query schema")

abstract_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run",
                  "parameters": ["USize", "UInt8", "UInt8", "UInt8", "UInt8"], "result": "IO Unit",
                  "callback": {"function": "ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query",
                               "parameters": ["USize", "UInt8", "USize", "USize"], "result": "IO USize"}},
}
Generate.generate([borrowed_query_op, abstract_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_parser_inherit_abstract_actual_member_flags(void *state, size_t (*query)(void *, uint8_t, size_t, size_t)" in dispatch
assert "lean_io_result_mk_ok(lean_box_usize(callbacks->query(callbacks->state, input0, input1, input2)))" in dispatch
assert dispatch.count("lean_dec(result);") == 1
assert "struct AbstractActualMemberBorrowedQueryScan: Sendable" in swift
bad = json.loads(json.dumps(abstract_query_op))
bad["signature"]["callback"]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan callback" in str(error)
else:
    raise AssertionError("accepted wrongly boxed query result")

lateinit_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.LateinitIsInitializedFFI.compute",
                  "parameters": ["USize", "UInt8", "UInt64", "UInt64", "USize"], "result": "IO UInt8",
                  "callback": {"function": "ParserProofs.Runtime.LateinitIsInitializedFFI.readFact",
                               "parameters": ["USize", "UInt8", "UInt64"], "result": "IO UInt64"}},
}
Generate.generate([borrowed_query_op, abstract_query_op, lateinit_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_lateinit_is_initialized(const void *state, uint8_t flag0, uint64_t flag1, uint64_t flag2, size_t flag3, uint64_t (*query)(const void *, uint8_t, uint64_t))" in dispatch
assert "lean_io_result_mk_ok(lean_box_uint64(callbacks->query(callbacks->state, input0, input1)))" in dispatch
assert dispatch.count("lean_dec_ref(result);") == 1
assert "struct LateinitBorrowedQueryScan: Sendable" in swift
bad = json.loads(json.dumps(lateinit_query_op))
bad["signature"]["parameters"] = ["USize", "UInt8", "UInt64", "USize", "UInt64"]
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan signature" in str(error)
else:
    raise AssertionError("accepted reordered query inputs")

signature_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run",
                  "parameters": ["USize", "USize", "USize", "UInt8"], "result": "IO UInt8",
                  "callback": {"function": "ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query",
                               "parameters": ["USize", "UInt8", "USize"], "result": "IO UInt8"}},
}
Generate.generate([borrowed_query_op, abstract_query_op, lateinit_query_op, signature_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_parser_match_expect_actual_function_signature(void *state, uint8_t (*query)(void *, uint8_t, size_t), size_t flag0, size_t flag1, uint8_t flag2)" in dispatch
assert "uint8_t matched = lean_io_result_is_ok(result) ? lean_unbox(lean_io_result_get_value(result)) : UINT8_MAX;" in dispatch
assert "struct ExpectActualSignatureBorrowedQueryScan: Sendable" in swift
bad = json.loads(json.dumps(signature_query_op))
bad["signature"]["callback"]["parameters"] = ["USize", "UInt8", "UInt64"]
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan callback" in str(error)
else:
    raise AssertionError("accepted wrong width signature index")

context_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.JVMContextResolutionFFI.compute",
                  "parameters": ["USize", "UInt8", "USize", "USize"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.JVMContextResolutionFFI.probe",
                               "parameters": ["USize", "UInt8", "USize"], "result": "IO UInt8"}},
}
Generate.generate([context_query_op, signature_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_jvm_context_resolution(void *state, uint8_t (*query)(void *, uint8_t, size_t), uint8_t flag0, size_t flag1, size_t flag2)" in dispatch
assert "return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_jvm_context_resolution_compute" in dispatch
assert "struct JVMContextBorrowedQueryScan: Sendable" in swift
bad = json.loads(json.dumps(context_query_op))
bad["signature"]["result"] = "IO UInt8"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan signature" in str(error)
else:
    raise AssertionError("accepted narrowed JVM context result")

catch_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.CatchTypeResolutionFFI.compute",
                  "parameters": ["USize", "USize", "UInt8", "UInt8"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.CatchTypeResolutionFFI.query",
                               "parameters": ["USize", "UInt8", "USize"], "result": "IO UInt8"}},
}
Generate.generate([catch_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
assert "uint64_t kswiftk_lean_parser_catch_type_resolution(const void *state, uint8_t (*query)(const void *, uint8_t, size_t), size_t flag0, uint8_t flag1, uint8_t flag2)" in dispatch
assert "return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_catch_type_resolution_compute" in dispatch
bad = json.loads(json.dumps(catch_query_op))
bad["signature"]["callback"]["parameters"][-1] = "UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan callback" in str(error)
else:
    raise AssertionError("accepted a narrowed catch member index")

annotation_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.AnnotationSymbolResolutionFFI.resolveAt",
                  "parameters": ["USize", "USize", "USize", "USize", "Bool", "Bool"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.AnnotationSymbolResolutionFFI.query",
                               "parameters": ["USize", "UInt8", "USize", "USize"], "result": "IO UInt64"}},
}
Generate.generate([annotation_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
assert "uint64_t kswiftk_lean_parser_resolve_annotation_symbol(void *state, uint64_t (*query)(void *, uint8_t, size_t, size_t), size_t flag0, size_t flag1, size_t flag2, uint8_t flag3, uint8_t flag4)" in dispatch
bad = json.loads(json.dumps(annotation_query_op))
bad["signature"]["callback"]["result"] = "IO UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan callback" in str(error)
else:
    raise AssertionError("accepted a narrowed annotation symbol result")

indexed_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.IndexedOperatorExtensionFFI.compute",
                  "parameters": ["UInt8", "USize", "USize"], "result": "UInt8",
                  "callback": {"function": "ParserProofs.Runtime.IndexedOperatorExtensionFFI.query",
                               "parameters": ["USize", "USize"], "result": "UInt8"}},
}
Generate.generate([indexed_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_parser_indexed_operator_extension(uint8_t flag0, size_t flag1, const void *state, uint8_t (*query)(const void *, size_t))" in dispatch
assert "if (!query || !kswiftk_lean_bridge_prepare_thread()) return UINT8_MAX;" in dispatch
assert "return kswiftk_lean_indexed_operator_extension_compute(flag0, flag1, (size_t)&callbacks);" in dispatch
assert "lean_io_result" not in dispatch and "lean_dec" not in dispatch
assert "struct IndexedOperatorExtensionBorrowedQueryScan: Sendable" in swift
assert "typealias Query = @convention(c) (UnsafeRawPointer, Int) -> UInt8" in swift
assert "typealias Entry = @convention(c) (UInt8, Int, UnsafeRawPointer, Query) -> UInt8" in swift
assert "entry(flag0, flag1, state, query)" in swift
for callback, field, value in (
    (False, "parameters", ["USize", "UInt8", "USize"]),
    (False, "result", "IO UInt8"),
    (True, "parameters", ["USize", "UInt32"]),
    (True, "result", "UInt64"),
):
    bad = json.loads(json.dumps(indexed_query_op))
    signature = bad["signature"]
    (signature["callback"] if callback else signature)[field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan" in str(error)
    else:
        raise AssertionError("accepted wrong indexed operator extension ABI")

identity_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.MethodIdentity.compute",
                  "parameters": ["USize", "Bool", "UInt32", "UInt32"], "result": "Bool",
                  "callback": {"function": "ParserProofs.Runtime.MethodIdentity.readField",
                               "parameters": ["USize", "UInt8", "UInt32", "UInt32", "USize"], "result": "UInt64"}},
}
Generate.generate([identity_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_method_identity(void *state, uint64_t (*query)(void *, uint8_t, uint32_t, uint32_t, size_t), uint32_t flag1, uint32_t flag2, uint8_t flag0)" in dispatch
assert "return kswiftk_lean_method_identity_compute((size_t)&callbacks, flag0, flag1, flag2);" in dispatch
assert "lean_io_result" not in dispatch and "lean_dec" not in dispatch
assert "struct MethodIdentityBorrowedQueryScan: Sendable" in swift
for field,value in (("parameters",["USize","UInt32","UInt32","Bool"]), ("result","IO UInt8")):
    bad = json.loads(json.dumps(identity_query_op))
    bad["signature"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedQueryScan" in str(error)
    else:
        raise AssertionError("accepted wrong pure identity ABI")

classifier_query_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedQueryScan",
                  "function": "ParserProofs.Runtime.ClassifierLookupFFI.compute",
                  "parameters": ["USize"], "result": "IO UInt64",
                  "callback": {"function": "ParserProofs.Runtime.ClassifierLookupFFI.query",
                               "parameters": ["USize", "UInt8"], "result": "BaseIO UInt8"}},
}
Generate.generate([classifier_query_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_classifier_lookup_query(size_t context, uint8_t input0)" in dispatch
assert "return callbacks->query(callbacks->state, input0);" in dispatch
assert "return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_classifier_lookup_compute" in dispatch
assert "struct ClassifierLookupBorrowedQueryScan: Sendable" in swift
bad = json.loads(json.dumps(classifier_query_op))
bad["signature"]["callback"]["result"] = "IO UInt8"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedQueryScan callback" in str(error)
else:
    raise AssertionError("accepted boxed IO instead of unboxed BaseIO")

zip_event_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedByteEventScan",
                  "function": "ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory",
                  "parameters": ["USize", "UInt64", "UInt64", "UInt64"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.ZipDirectoryFFI.readByte",
                       "parameters": ["USize", "UInt64"], "result": "UInt8"},
                      {"function": "ParserProofs.Runtime.ZipDirectoryFFI.emitEntry",
                       "parameters": ["USize", "UInt64", "UInt64", "UInt64", "UInt64", "UInt16", "UInt32", "UInt32"],
                       "result": "IO Unit"},
                      {"function": "ParserProofs.Runtime.ZipDirectoryFFI.setErrorName",
                       "parameters": ["USize", "UInt64", "UInt64"], "result": "IO Unit"}]},
}
Generate.generate([zip_event_op, borrowed_event_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static inline uint8_t kswiftk_borrowed_byte_at") == 1
assert "return kswiftk_borrowed_byte_at(io->bytes, io->count, offset, NULL);" in dispatch
assert "return kswiftk_borrowed_byte_at(io->input.bytes, io->input.count, index, NULL);" in dispatch
assert "io->error_name[0] = start; io->error_name[1] = stop;" in dispatch
assert "struct ZipDirectoryBorrowedByteEventScan: Sendable" in swift
bad = json.loads(json.dumps(zip_event_op))
bad["signature"]["callbacks"][1]["parameters"][-1] = "UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedByteEventScan callbacks" in str(error)
else:
    raise AssertionError("accepted wrong ZIP entry width")

bit_reader_prefix = "ParserProofs.Runtime.DeflateBitReaderFFI."
bit_reader_op = {
    "module": bit_reader_prefix[:-1],
    "signature": {"abi": "borrowedQueryScan", "function": bit_reader_prefix + "scan",
                  "parameters": ["USize", "UInt32", "UInt8", "USize", "USize", "UInt64", "UInt8", "USize"],
                  "result": "BaseIO UInt64",
                  "callback": {"function": bit_reader_prefix + "finish",
                               "parameters": ["USize"] * 3 + ["UInt64"] * 2, "result": "BaseIO UInt64"}},
}
Generate.generate([bit_reader_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_parser_deflate_bit_reader(" in dispatch
assert "uint32_t window" in dispatch and "UINT64_MAX - 1" in dispatch
assert "kswiftk_lean_bridge_copy_bytes" not in dispatch
assert "struct DeflateBitReaderScan: Sendable" in swift and "let value: Int?" in swift
for callback, field, value in [(False, "parameters", ["USize"] * 8), (False, "result", "IO UInt64"),
                               (True, "parameters", ["UInt64"] * 5), (True, "result", "BaseIO UInt8")]:
    bad = json.loads(json.dumps(bit_reader_op))
    schema = bad["signature"]["callback"] if callback else bad["signature"]
    schema[field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported deflate bit reader signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid deflate bit reader: {field}={value}")

identifier_prefix = "ParserProofs.Runtime.DeclarationIdentifiersFFI."
identifier_op = {
    "module": "ParserProofs.Runtime.FrontendDeclarationsRuntime",
    "signature": {"abi": "borrowedByteEventScan", "function": identifier_prefix + "identifierSpans",
                  "parameters": ["USize"] * 2, "result": "BaseIO UInt8",
                  "callbacks": [
                      {"function": identifier_prefix + "byteAt", "parameters": ["USize"] * 2, "result": "UInt8"},
                      {"function": identifier_prefix + "emit", "parameters": ["USize"] * 3, "result": "BaseIO UInt8"},
                  ]},
}
Generate.generate([identifier_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_lean_parser_declaration_scan_identifiers(" in dispatch
assert "kswiftk_borrowed_byte_at(" in dispatch and "start > stop || stop > io->count" in dispatch
assert "kswiftk_lean_bridge_copy_bytes" not in dispatch
assert "struct DeclarationIdentifierByteScan: Sendable" in swift
assert "emit: (Range<Int>) -> Void" in swift
for index, field, value in [(0, "result", "UInt64"), (0, "parameters", ["USize", "UInt64"]),
                            (1, "result", "IO UInt8"), (1, "parameters", ["USize", "UInt64"])]:
    bad = json.loads(json.dumps(identifier_op))
    bad["signature"]["callbacks"][index][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported declaration identifier callback signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid identifier callback: {index} {field}={value}")

numeric_prefix = "ParserProofs.Runtime.NumericLiteralScanFFI."
numeric_op = {
    "module": "ParserProofs.Runtime.NumericLiteralScanFFI",
    "signature": {"abi": "borrowedByteEventScan", "function": numeric_prefix + "scan",
                  "parameters": ["USize"] * 4, "result": "BaseIO UInt64",
                  "callbacks": [
                      {"function": numeric_prefix + "byteAt", "parameters": ["USize", "USize"], "result": "UInt8"},
                      {"function": numeric_prefix + "emit", "parameters": ["USize", "UInt64"], "result": "BaseIO UInt8"},
                  ]},
}
Generate.generate([numeric_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("kswiftk_lean_numeric_literal_scan(") == 1
assert "kswiftk_lean_parser_numeric_literal_scan(" in dispatch
assert "scan->written >= scan->capacity" in dispatch
assert "kswiftk_borrowed_byte_at(" in dispatch
assert "struct NumericLiteralByteScan: Sendable" in swift and "count <= words.count" in swift
for index, field, value in [(0, "result", "UInt32"), (0, "parameters", ["USize", "UInt64"]),
                            (1, "result", "IO UInt8"), (1, "parameters", ["USize", "UInt32"])]:
    bad = json.loads(json.dumps(numeric_op))
    bad["signature"]["callbacks"][index][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported numeric literal callback signature" in str(error)
    else:
        raise AssertionError(f"accepted invalid numeric callback: {index} {field}={value}")

raw_prefix = "ParserProofs.Runtime.JVMRawMethodCodeFFI."
raw_callbacks = [
    {"function": raw_prefix + "readByte", "parameters": ["USize", "USize"], "result": "UInt8"},
    {"function": raw_prefix + "matchesName", "parameters": ["USize", "UInt16"], "result": "Bool"},
    {"function": raw_prefix + "writeWord", "parameters": ["USize", "USize", "USize"], "result": "IO Unit"},
    {"function": raw_prefix + "emitRow", "parameters": ["USize"] * 5, "result": "IO Unit"},
]
raw_byte_ops = [{"module": "ParserProofs.Runtime.BorrowedTokenTests",
                 "signature": {"abi": "borrowedByteEventScan", "function": raw_prefix + kind,
                               "parameters": ["USize"] * 3, "result": "IO UInt64", "callbacks": raw_callbacks}}
                for kind in ("methodScan", "codeScan")]
Generate.generate([zip_event_op, borrowed_event_op, *raw_byte_ops], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static inline uint8_t kswiftk_borrowed_byte_at") == 1
assert dispatch.count("static uint64_t kswiftk_run_raw_byte_scan(") == 1
assert dispatch.count("uint8_t kswiftk_lean_jvm_raw_read_byte(") == 1
assert dispatch.count("lean_object *kswiftk_lean_jvm_raw_emit_row(") == 1
assert "return kswiftk_borrowed_byte_at(scan->bytes, scan->limit, index, &scan->invalid);" in dispatch
assert "return scan.invalid ? UINT64_MAX : status;" in dispatch
assert dispatch.count("kswiftk_run_raw_byte_scan(kswiftk_lean_jvm_raw_") == 2
assert swift.count("struct JVMRawBorrowedByteEventScan: Sendable") == 1
bad_raw = json.loads(json.dumps(raw_byte_ops))
bad_raw[1]["signature"]["callbacks"].reverse()
for invalid in (raw_byte_ops[:1], bad_raw, [raw_byte_ops[0],raw_byte_ops[0]]):
    try:
        Generate.generate(invalid, out)
    except ValueError as error:
        assert "raw JVM byte-event" in str(error)
    else:
        raise AssertionError("accepted missing/duplicate/mismatched raw byte-event pair")

alias_prefix = "ParserProofs.Runtime.ActualTypeAlias."
alias_ops = [
    {"module": "ParserProofs.Runtime.BorrowedTokenTests",
     "signature": {"abi": "borrowedQueryScan", "function": alias_prefix + fn,
                   "parameters": params, "result": "IO UInt64",
                   "callback": {"function": alias_prefix + "readFact",
                                "parameters": ["USize", "UInt8", "UInt32"], "result": "IO UInt64"}}}
    for fn, params in (("target", ["USize", "UInt32", "UInt8"]),
                       ("member", ["USize", "UInt32", "UInt8", "UInt32", "UInt8"]))
]
Generate.generate(alias_ops, out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("lean_object *kswiftk_lean_actual_typealias_lookup(") == 1
assert dispatch.count("} kswiftk_ActualTypeAliasBorrowedQuery_context;") == 1
assert dispatch.count("kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_actual_typealias_") == 2
assert "struct ActualTypeAliasTargetBorrowedQueryScan: Sendable" in swift
assert "struct ActualTypeAliasMemberBorrowedQueryScan: Sendable" in swift
for invalid in (alias_ops[:1], [alias_ops[0],alias_ops[0]]):
    try:
        Generate.generate(invalid, out)
    except ValueError as error:
        assert "actual typealias borrowed query" in str(error)
    else:
        raise AssertionError("accepted incomplete shared lookup pair")

bounds_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.ConflictingClassUpperBounds.run",
                  "parameters": ["USize", "USize"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.ConflictingClassUpperBounds.boundKind",
                       "parameters": ["USize", "USize"], "result": "IO UInt8"},
                      {"function": "ParserProofs.Runtime.ConflictingClassUpperBounds.isSubtype",
                       "parameters": ["USize", "USize", "USize"], "result": "IO Bool"},
                      {"function": "ParserProofs.Runtime.ConflictingClassUpperBounds.emitConflict",
                       "parameters": ["USize", "USize", "USize"], "result": "IO Unit"}]},
}
Generate.generate([bounds_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_conflicting_class_upper_bounds_pair_v1(void *state, size_t arg0, uint8_t (*query0)(void *, size_t), uint8_t (*query1)(void *, size_t, size_t), size_t *out0, size_t *out1)" in dispatch
assert "*callbacks->out0 = value0;" in dispatch and "*callbacks->out1 = value1;" in dispatch
assert "if (!callbacks->out0 || !callbacks->out1) return lean_io_result_mk_error" in dispatch
assert "bool ok = lean_io_result_is_ok(result);" in dispatch and dispatch.count("lean_dec_ref(result);") == 1
assert "struct ConflictingClassUpperBoundsBorrowedMultiQueryScan: Sendable" in swift
assert "Query0, Query1, UnsafeMutablePointer<UInt>, UnsafeMutablePointer<UInt>) -> Int32" in swift
assert "Query2" not in swift
for index, field, value in (
    (0, "result", "IO UInt32"),
    (1, "result", "IO UInt8"),
    (2, "parameters", ["USize", "UInt32", "UInt32"]),
    (2, "result", "IO Bool"),
):
    bad = json.loads(json.dumps(bounds_op))
    bad["signature"]["callbacks"][index][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedMultiQueryScan shape" in str(error)
    else:
        raise AssertionError("accepted wrong conflicting class upper bounds ABI")

component_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute",
                  "parameters": ["USize", "USize"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback",
                       "parameters": ["USize"], "result": "IO USize"},
                      {"function": "ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord",
                       "parameters": ["USize", "USize"], "result": "IO UInt64"}]},
}
Generate.generate([component_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "lean_io_result_mk_ok(lean_box_usize(callbacks->query0(callbacks->state)))" in dispatch
assert "lean_io_result_mk_ok(lean_box_uint64(callbacks->query1(callbacks->state, input0)))" in dispatch
assert "uint64_t kswiftk_lean_parser_select_component_extension(void *state, size_t arg0, size_t (*query0)(void *), uint64_t (*query1)(void *, size_t))" in dispatch
assert "struct ComponentExtensionBorrowedMultiQueryScan: Sendable" in swift
bad = json.loads(json.dumps(component_op))
bad["signature"]["callbacks"].reverse()
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted reordered heterogeneous callbacks")

constructor_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.KlibExternalConstructorFFI.select",
                  "parameters": ["USize", "UInt64", "UInt64"], "result": "UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.KlibExternalConstructorFFI.readArity",
                       "parameters": ["USize", "UInt64"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility",
                       "parameters": ["USize", "UInt64", "UInt64"], "result": "UInt8"}]},
}
Generate.generate([constructor_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_klib_external_constructor_select(uint64_t arg0, uint64_t arg1, void *state, uint64_t (*query0)(void *, uint64_t), uint8_t (*query1)(void *, uint64_t, uint64_t))" in dispatch
assert "return kswiftk_lean_klib_external_constructor_select((size_t)&callbacks, arg0, arg1);" in dispatch
assert "lean_io_result" not in dispatch and "lean_dec" not in dispatch
assert "struct KlibConstructorBorrowedMultiQueryScan: Sendable" in swift
bad = json.loads(json.dumps(constructor_op))
bad["signature"]["callbacks"][0]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted boxed constructor callback")

shape_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift",
                  "parameters": ["USize", "UInt8"] + ["Bool"] * 5 + ["UInt64"] * 3,
                  "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches",
                       "parameters": ["USize"], "result": "IO Bool"},
                      {"function": "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument",
                       "parameters": ["USize", "UInt64", "Bool"], "result": "IO Bool"}],
                  "transform": {"function": "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument",
                                "parameters": ["UInt8", "UInt64", "UInt64"], "result": "Bool"}},
}
Generate.generate([shape_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t first = 0;" in dispatch and "uint64_t second = 0;" in dispatch
assert "callbacks->query1(callbacks->state, input0, input1, &first, &second)" in dispatch
assert "lean_io_result_mk_ok(lean_box(kswiftk_lean_function_callable_shape_argument_accepts(tag, first, second)))" in dispatch
assert "uint8_t (*query1)(const void *, uint64_t, uint8_t, uint64_t *, uint64_t *)" in dispatch
assert "UnsafeRawPointer, UInt64, UInt8, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>" in swift
for field, value in [("result", "IO Bool"), ("parameters", ["UInt8", "UInt32", "UInt64"]),
                     ("function", "OtherModule.transform")]:
    bad = json.loads(json.dumps(shape_op))
    bad["signature"]["transform"][field] = value
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedMultiQueryScan transform" in str(error)
    else:
        raise AssertionError("accepted incompatible transformed callback")
bad = json.loads(json.dumps(shape_op))
del bad["signature"]["transform"]
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan signature" in str(error)
else:
    raise AssertionError("accepted omitted transform")

annotation_scope_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.compute",
                  "parameters": ["USize", "UInt32"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.query",
                       "parameters": ["USize", "UInt8", "UInt64"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.emit",
                       "parameters": ["USize", "UInt32", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([annotation_scope_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
assert ("uint64_t kswiftk_lean_parser_type_annotation_parameter_scope(void *state, "
        "uint64_t (*query0)(void *, uint8_t, uint64_t), void (*query1)(void *, uint32_t, uint32_t), "
        "uint32_t arg0)") in dispatch
assert "struct TypeAnnotationScopeBorrowedMultiQueryScan: Sendable" in (out / "Generated.swift").read_text()
bad = json.loads(json.dumps(annotation_scope_op))
bad["signature"]["callbacks"][0]["parameters"][-1] = "UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan" in str(error)
else:
    raise AssertionError("accepted narrowed type annotation parameter indexes")

array_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.RuntimeArrayComponentFFI.compute",
                  "parameters": ["USize", "UInt32", "UInt32", "Bool"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.RuntimeArrayComponentFFI.query",
                       "parameters": ["USize", "UInt8", "UInt32"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.RuntimeArrayComponentFFI.emit",
                       "parameters": ["USize", "Bool", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([array_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_array_component_plan(void *state, uint32_t arg0, uint32_t arg1, uint8_t arg2, uint64_t (*query0)(void *, uint8_t, uint32_t), void (*query1)(void *, uint8_t, uint32_t))" in dispatch
assert "callbacks->query1(callbacks->state, input0, input1);" in dispatch
assert "return lean_io_result_mk_ok(lean_box(0));" in dispatch
assert "bool ok = lean_io_result_is_ok(result);" in dispatch and "lean_dec_ref(result);" in dispatch
assert "-> Int32" in swift and "-> Void" in swift
bad = json.loads(json.dumps(array_op))
bad["signature"]["callbacks"][1]["result"] = "IO UInt8"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted non-Unit emit callback")

outer_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.compute",
                  "parameters": ["USize", "UInt64", "UInt64"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.read",
                       "parameters": ["USize", "UInt8", "UInt32"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.emit",
                       "parameters": ["USize", "UInt8", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([outer_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_object_literal_outer_receivers(uint64_t arg0, uint64_t arg1, void *state, uint64_t (*query0)(void *, uint8_t, uint32_t), void (*query1)(void *, uint8_t, uint32_t))" in dispatch
assert "callbacks->query1(callbacks->state, input0, input1);" in dispatch
assert "bool ok = lean_io_result_is_ok(result);" in dispatch and "lean_dec_ref(result);" in dispatch
assert "-> Int32" in swift and "-> Void" in swift
bad = json.loads(json.dumps(outer_op))
bad["signature"]["callbacks"][1]["parameters"][1] = "Bool"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted Bool instead of capture kind")

contain_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute",
                  "parameters": ["USize", "UInt32", "UInt8", "UInt64"], "result": "UInt8",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord",
                       "parameters": ["USize", "UInt32"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord",
                       "parameters": ["USize", "UInt32", "USize"], "result": "UInt64"}]},
}
Generate.generate([contain_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint8_t kswiftk_lean_parser_nested_call_type_contains(const void *state, uint32_t arg0, uint8_t arg1, uint64_t arg2, uint64_t (*query0)(const void *, uint32_t), uint64_t (*query1)(const void *, uint32_t, size_t))" in dispatch
assert "return kswiftk_lean_nested_call_type_contains_compute((size_t)&callbacks, arg0, arg1, arg2);" in dispatch
assert "return UINT8_MAX;" in dispatch
assert "lean_io_result" not in dispatch and "lean_dec" not in dispatch
assert "UnsafeRawPointer, UInt32, Int" in swift and "-> UInt8" in swift
bad = json.loads(json.dumps(contain_op))
bad["signature"]["callbacks"][1]["parameters"][2] = "UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted narrowed child-index width")

search_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.TypeVariableSearchFFI.search",
                  "parameters": ["USize", "UInt32"], "result": "IO Bool",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.TypeVariableSearchFFI.loadNode",
                       "parameters": ["USize", "UInt32"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.TypeVariableSearchFFI.readChild",
                       "parameters": ["USize", "USize"], "result": "IO UInt32"}]},
}
Generate.generate([search_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_contains_type_variable(uint32_t arg0, void *state, uint64_t (*query0)(void *, uint32_t), uint32_t (*query1)(void *, size_t))" in dispatch
assert "lean_io_result_mk_ok(lean_box_uint32(callbacks->query1(callbacks->state, input0)))" in dispatch
assert "int32_t matches = lean_io_result_is_ok(result) ? (int32_t)lean_unbox(lean_io_result_get_value(result)) : -1;" in dispatch
assert "lean_dec_ref(result);" in dispatch and "return -1;" in dispatch
assert "UnsafeMutableRawPointer, Int) -> UInt32" in swift and "-> Int32" in swift
bad = json.loads(json.dumps(search_op))
bad["signature"]["callbacks"][1]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted widened child result")

expected_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute",
                  "parameters": ["USize", "UInt8", "UInt32", "UInt32"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape",
                       "parameters": ["USize", "UInt32"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument",
                       "parameters": ["USize", "UInt32", "USize"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap",
                       "parameters": ["USize"], "result": "IO Bool"},
                      {"function": "ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument",
                       "parameters": ["USize", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([expected_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_nested_call_expected_type(uint8_t arg0, uint32_t arg1, uint32_t arg2, void *state, uint64_t (*query0)(void *, uint32_t), uint64_t (*query1)(void *, uint32_t, size_t), uint8_t (*query2)(void *), void (*query3)(void *, uint32_t))" in dispatch
assert "return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_nested_call_expected_compute((size_t)&callbacks, arg0, arg1, arg2));" in dispatch
assert "typealias Query0 = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64" in swift
assert "typealias Query1 = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt64" in swift
assert "typealias Query2 = @convention(c) (UnsafeRawPointer) -> UInt8" in swift
assert "typealias Query3 = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void" in swift
for mutation in ("remove", "reorder"):
    bad = json.loads(json.dumps(expected_op))
    if mutation == "remove":
        bad["signature"]["callbacks"].pop()
    else:
        bad["signature"]["callbacks"].reverse()
    try:
        Generate.generate([bad], out)
    except ValueError as error:
        assert "unsupported borrowedMultiQueryScan shape" in str(error)
    else:
        raise AssertionError("accepted malformed four-query ABI")

annotation_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.AnnotationConstantFFI.compute",
                  "parameters": ["USize", "UInt32"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.AnnotationConstantFFI.readNode",
                       "parameters": ["USize", "UInt32"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.AnnotationConstantFFI.readArgument",
                       "parameters": ["USize", "UInt32", "USize"], "result": "IO UInt32"}]},
}
Generate.generate([annotation_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_annotation_constant(uint32_t arg0, const void *state, uint64_t (*query0)(const void *, uint32_t), uint32_t (*query1)(const void *, uint32_t, size_t))" in dispatch
assert "lean_io_result_mk_ok(lean_box_uint32(callbacks->query1(callbacks->state, input0, input1)))" in dispatch
assert "return kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_annotation_constant_compute((size_t)&callbacks, arg0));" in dispatch
assert "UnsafeRawPointer, UInt32, Int) -> UInt32" in swift
bad = json.loads(json.dumps(annotation_op))
bad["signature"]["callbacks"][1]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted widened annotation argument ID")

metadata_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift",
                  "parameters": ["USize", "UInt64", "USize", "USize"], "result": "IO Bool",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode",
                       "parameters": ["USize", "UInt64"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild",
                       "parameters": ["USize", "USize"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode",
                       "parameters": ["USize", "UInt64", "Bool"], "result": "IO Bool"}]},
}
Generate.generate([metadata_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "int32_t kswiftk_lean_parser_expand_jvm_metadata_type(uint64_t arg0, size_t arg1, size_t arg2, void *state, uint64_t (*query0)(void *, uint64_t), uint64_t (*query1)(void *, size_t), uint8_t (*query2)(void *, uint64_t, uint8_t))" in dispatch
assert "int32_t matches = lean_io_result_is_ok(result) && lean_unbox(lean_io_result_get_value(result));" in dispatch
assert "lean_dec_ref(result);" in dispatch and "return 0;" in dispatch
assert "UnsafeMutableRawPointer, UInt64, UInt8) -> UInt8" in swift
bad = json.loads(json.dumps(metadata_op))
bad["signature"]["callbacks"][2]["result"] = "Bool"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted pure instead of IO finish callback")

checked_list_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.JavaCheckedListFFI.compute",
                  "parameters": ["USize", "UInt64"], "result": "UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.JavaCheckedListFFI.readWord",
                       "parameters": ["USize", "UInt64"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.JavaCheckedListFFI.liftedArity",
                       "parameters": ["USize", "USize"], "result": "UInt64"}]},
}
Generate.generate([checked_list_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "uint64_t kswiftk_lean_parser_java_checked_list(const uint64_t *words, size_t arg0, void *state, uint64_t (*query1)(void *, size_t))" in dispatch
assert "if (index >= words->count) { words->valid = false; return 0; }" in dispatch
assert "return callbacks.words.valid ? result : UINT64_MAX;" in dispatch
assert "lean_io_result" not in dispatch and "lean_dec" not in dispatch
assert "struct JavaCheckedListBorrowedMultiQueryScan: Sendable" in swift
assert "UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, Query1" in swift
assert "typealias Query0" not in swift
bad = json.loads(json.dumps(checked_list_op))
bad["signature"]["callbacks"][0]["parameters"][1] = "USize"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted changed borrowed word index type")

sam_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.EffectiveSAMFFI.compute",
                  "parameters": ["USize", "USize", "USize"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey",
                       "parameters": ["USize", "USize"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.EffectiveSAMFFI.query",
                       "parameters": ["USize", "UInt8", "UInt64", "UInt64"], "result": "IO UInt64"}]},
}
Generate.generate([checked_list_op, sam_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert "uint64_t kswiftk_lean_parser_effective_sam(const uint64_t *words, size_t arg0, size_t arg1, void *state, uint64_t (*query1)(void *, uint8_t, uint64_t, uint64_t))" in dispatch
assert "kswiftk_lean_bridge_unpack_uint64(kswiftk_lean_sam_compute" in dispatch
assert "UnsafePointer<UInt64>?, Int, Int, UnsafeMutableRawPointer, Query1" in swift
bad = json.loads(json.dumps(sam_op))
bad["signature"]["callbacks"][1]["result"] = "UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted pure instead of IO SAM callback")

imported_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve",
                  "parameters": ["USize", "UInt64", "USize", "USize"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.readWord",
                       "parameters": ["USize", "USize"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.query",
                       "parameters": ["USize", "UInt8", "UInt64", "UInt64"], "result": "IO UInt64"}]},
}
Generate.generate([checked_list_op, sam_op, imported_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert "if (arg1 > (SIZE_MAX - arg2) / 3) return UINT64_MAX;" in dispatch
assert "size_t word_count = 3 * arg1 + arg2;" in dispatch
assert "(word_count != 0 && !words)" in dispatch
assert "UnsafePointer<UInt64>?, UInt64, Int, Int, UnsafeMutableRawPointer, Query1" in swift

inline_metadata_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute",
                  "parameters": ["USize", "USize"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.InlineMetadataDependenciesFFI.readRoot",
                       "parameters": ["USize", "USize"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.InlineMetadataDependenciesFFI.loadRow",
                       "parameters": ["USize", "UInt64"], "result": "IO USize"},
                      {"function": "ParserProofs.Runtime.InlineMetadataDependenciesFFI.readEdge",
                       "parameters": ["USize", "USize"], "result": "IO UInt64"},
                      {"function": "ParserProofs.Runtime.InlineMetadataDependenciesFFI.emitSymbol",
                       "parameters": ["USize", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([checked_list_op, sam_op, imported_op, inline_metadata_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert "return callbacks.words.valid && ok;" in dispatch
assert "uint64_t *words, size_t arg0, void *state, size_t (*query1)(void *, uint64_t), uint64_t (*query2)(void *, size_t), void (*query3)(void *, uint32_t)" in dispatch
assert "UnsafePointer<UInt64>, Int, UnsafeMutableRawPointer, Query1, Query2, Query3" in swift
bad = json.loads(json.dumps(inline_metadata_op))
bad["signature"]["callbacks"][1]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong row-length representation")

layout_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.NominalLayoutOrderFFI.compute",
                  "parameters": ["USize", "USize", "UInt64", "UInt64"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.NominalLayoutOrderFFI.readRoot",
                       "parameters": ["USize", "USize"], "result": "UInt32"},
                      {"function": "ParserProofs.Runtime.NominalLayoutOrderFFI.loadParents",
                       "parameters": ["USize", "UInt32"], "result": "IO USize"},
                      {"function": "ParserProofs.Runtime.NominalLayoutOrderFFI.readParent",
                       "parameters": ["USize", "USize"], "result": "IO UInt32"},
                      {"function": "ParserProofs.Runtime.NominalLayoutOrderFFI.emit",
                       "parameters": ["USize", "UInt8", "UInt32"], "result": "IO Unit"}]},
}
Generate.generate([checked_list_op, sam_op, imported_op, inline_metadata_op, layout_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert dispatch.count("static uint32_t kswiftk_borrowed_query_read_word_u32(") == 1
assert "const uint32_t *words; size_t count; bool valid;" in dispatch
assert "const uint32_t *words, size_t arg0, uint64_t arg1, uint64_t arg2, void *state, size_t (*query1)(void *, uint32_t), uint32_t (*query2)(void *, size_t), void (*query3)(void *, uint8_t, uint32_t)" in dispatch
assert "UnsafePointer<UInt32>, Int, UInt64, UInt64, UnsafeMutableRawPointer, Query1, Query2, Query3" in swift
bad = json.loads(json.dumps(layout_op))
bad["signature"]["callbacks"][0]["result"] = "UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong borrowed root width")

callable_reference_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.CallableReferenceTargetFFI.compute",
                  "parameters": ["USize", "USize"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.CallableReferenceTargetFFI.readCandidate",
                       "parameters": ["USize", "USize"], "result": "UInt32"},
                      {"function": "ParserProofs.Runtime.CallableReferenceTargetFFI.expectedContextCode",
                       "parameters": ["USize"], "result": "IO UInt8"},
                      {"function": "ParserProofs.Runtime.CallableReferenceTargetFFI.bindingCode",
                       "parameters": ["USize", "UInt8", "UInt32"], "result": "IO UInt8"},
                      {"function": "ParserProofs.Runtime.CallableReferenceTargetFFI.allowsUnmatched",
                       "parameters": ["USize", "UInt32"], "result": "IO Bool"}]},
}
Generate.generate([checked_list_op, sam_op, imported_op, inline_metadata_op, layout_op, callable_reference_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert dispatch.count("static uint32_t kswiftk_borrowed_query_read_word_u32(") == 1
assert "const uint32_t *words, size_t arg0, const void *state, uint8_t (*query1)(const void *), uint8_t (*query2)(const void *, uint8_t, uint32_t), uint8_t (*query3)(const void *, uint32_t)" in dispatch
assert "UnsafePointer<UInt32>?, Int, UnsafeRawPointer, Query1, Query2, Query3" in swift
bad = json.loads(json.dumps(callable_reference_op))
bad["signature"]["callbacks"][3]["result"] = "IO UInt8"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong boolean return representation")

local_operator_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.LocalOperatorExtensionFFI.compute",
                  "parameters": ["USize", "USize", "UInt8", "UInt8"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.LocalOperatorExtensionFFI.query",
                       "parameters": ["USize", "USize", "USize"], "result": "UInt8"},
                      {"function": "ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord",
                       "parameters": ["USize", "UInt64"], "result": "IO Unit"}]},
}
Generate.generate([local_operator_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static void kswiftk_borrowed_query_write_word(") == 1
assert "return callbacks.output.valid && callbacks.output.written == result ? result : UINT64_MAX;" in dispatch
assert "uint8_t arg1, uint8_t arg2, size_t arg0, const void *state, uint8_t (*query0)(const void *, size_t, size_t), uint64_t *output, size_t capacity" in dispatch
assert "UInt8, UInt8, Int, UnsafeRawPointer, Query0, UnsafeMutablePointer<UInt64>?, Int" in swift
assert "typealias Query1" not in swift
bad = json.loads(json.dumps(local_operator_op))
bad["signature"]["callbacks"][1]["parameters"][1] = "UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong output word width")

suite_hooks_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.TestSuiteHooksFFI.compute",
                  "parameters": ["USize", "USize", "Bool"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.TestSuiteHooksFFI.readFlags",
                       "parameters": ["USize", "USize"], "result": "UInt8"},
                      {"function": "ParserProofs.Runtime.TestSuiteHooksFFI.nameLT",
                       "parameters": ["USize", "USize", "USize"], "result": "Bool"},
                      {"function": "ParserProofs.Runtime.TestSuiteHooksFFI.write",
                       "parameters": ["USize", "UInt64"], "result": "IO Unit"}]},
}
Generate.generate([checked_list_op, layout_op, local_operator_op, suite_hooks_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static uint8_t kswiftk_borrowed_query_read_word_u8(") == 1
assert dispatch.count("static uint32_t kswiftk_borrowed_query_read_word_u32(") == 1
assert dispatch.count("static uint64_t kswiftk_borrowed_query_read_word(") == 1
assert dispatch.count("static void kswiftk_borrowed_query_write_word(") == 1
assert "callbacks.words.valid && callbacks.output.valid && callbacks.output.written == result" in dispatch
assert "const uint8_t *words, size_t arg0, uint8_t arg1, const void *state, uint8_t (*query1)(const void *, size_t, size_t), uint64_t *output, size_t capacity" in dispatch
assert "UnsafePointer<UInt8>, Int, UInt8, UnsafeRawPointer, Query1, UnsafeMutablePointer<UInt64>, Int" in swift
bad = json.loads(json.dumps(suite_hooks_op))
bad["signature"]["callbacks"][1]["result"] = "UInt8"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted non-Bool name comparator")

klib_public_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.KlibPublicSignatureFFI.run",
                  "parameters": ["USize", "UInt64"], "result": "IO UInt64",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.KlibPublicSignatureFFI.readNode",
                       "parameters": ["USize", "UInt64", "UInt64"], "result": "IO (UInt8 × UInt64 × UInt64)"},
                      {"function": "ParserProofs.Runtime.KlibPublicSignatureFFI.assembleNode",
                       "parameters": ["USize", "UInt64"], "result": "IO Bool"}]},
}
Generate.generate([klib_public_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static lean_object *kswiftk_borrowed_query_pair(") == 1
assert "uint64_t leaf1 = 0;" in dispatch and "uint64_t leaf2 = 0;" in dispatch
assert "kswiftk_borrowed_query_pair(lean_box(leaf0), kswiftk_borrowed_query_pair(lean_box_uint64(leaf1), lean_box_uint64(leaf2)))" in dispatch
assert "void *state, uint8_t (*query0)(void *, uint64_t, uint64_t, uint64_t *, uint64_t *), uint8_t (*query1)(void *, uint64_t), uint64_t arg0" in dispatch
assert "UnsafeMutableRawPointer, Query0, Query1, UInt64" in swift
bad = json.loads(json.dumps(klib_public_op))
bad["signature"]["callbacks"][0]["result"] = "IO (UInt64 × UInt64 × Bool)"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted incompatible product layout")

klib_callable_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedMultiQueryScan',
               'callbacks': [{'function': 'ParserProofs.Runtime.KlibCallableSignatureFFI.readInput',
                              'parameters': ['USize', 'USize'],
                              'result': 'UInt64'},
                             {'function': 'ParserProofs.Runtime.KlibCallableSignatureFFI.resolveType',
                              'parameters': ['USize', 'UInt64'],
                              'result': 'IO (Option String)'}],
               'function': 'ParserProofs.Runtime.KlibCallableSignatureFFI.compute',
               'parameters': ['USize', 'UInt8', 'USize', 'USize'],
               'result': 'IO (Option String)'}}
Generate.generate([klib_callable_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "count < 2 || arg1 > count - 2 || (count - 2 - arg1) % 2 != 0 || arg0 > 7" in dispatch
assert "size_t arg2 = (count - 2 - arg1) / 2" in dispatch
assert "if (slot->text) lean_dec(slot->text);" in dispatch
assert "lean_string_size(text) - 1" in dispatch
assert "UnsafePointer<UInt64>?, Int, UInt8, Int, UnsafeMutableRawPointer?, Query1, WriteText" in swift
bad = json.loads(json.dumps(klib_callable_op))
bad["signature"]["callbacks"][1]["result"] = "IO ByteArray"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong owned text representation")

imported_method_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedMultiQueryScan',
               'callbacks': [{'function': 'ParserProofs.Runtime.ImportedMethodResolutionFFI.readWord',
                              'parameters': ['USize', 'USize'],
                              'result': 'UInt64'},
                             {'function': 'ParserProofs.Runtime.ImportedMethodResolutionFFI.readSignature',
                              'parameters': ['USize', 'UInt8', 'USize'],
                              'result': 'IO ByteArray'},
                             {'function': 'ParserProofs.Runtime.ImportedMethodResolutionFFI.loadShape',
                              'parameters': ['USize', 'USize'],
                              'result': 'IO UInt64'}],
               'function': 'ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve',
               'parameters': ['USize', 'USize', 'UInt64', 'UInt8'],
               'result': 'IO UInt64'}}
Generate.generate([imported_method_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "arg0 > SIZE_MAX / 5" in dispatch
assert "size_t word_count = 5 * arg0;" in dispatch
assert "kswiftk_lean_bridge_copy_bytes(bytes, count)" in dispatch
assert "UnsafeMutableRawPointer, UInt8, Int, UnsafeMutablePointer<Int>) -> UnsafeRawPointer?" in swift
bad = json.loads(json.dumps(imported_method_op))
bad["signature"]["callbacks"][1]["result"] = "IO UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted incompatible signature callback result")

annotation_value_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedQueryScan',
               'callback': {'function': 'ParserProofs.Runtime.JVMAnnotationValue.byteAt',
                            'parameters': ['USize', 'USize'],
                            'result': 'UInt8'},
               'function': 'ParserProofs.Runtime.JVMAnnotationValue.compute',
               'parameters': ['USize', 'USize', 'Bool'],
               'result': 'Option (Nat × Array UInt64)'}}
annotation_constant_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedQueryScan',
               'callback': {'function': 'ParserProofs.Runtime.JVMAnnotationValue.byteAt',
                            'parameters': ['USize', 'USize'],
                            'result': 'UInt8'},
               'function': 'ParserProofs.Runtime.JVMAnnotationValue.constantBits',
               'parameters': ['USize', 'USize', 'Bool'],
               'result': 'UInt64'}}
Generate.generate([annotation_value_op, annotation_constant_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("uint8_t kswiftk_lean_jvm_annotation_byte_at(") == 1
assert dispatch.count("static inline uint8_t kswiftk_borrowed_byte_at(") == 1
assert "count != (flag ? 8 : 4)" in dispatch
assert "lean_unbox_uint64(lean_array_get_core(array, i))" in dispatch
assert "UnsafePointer<UInt8>?, Int, UInt8, UnsafeMutablePointer<UInt64>" in swift
try:
    Generate.generate([annotation_value_op], out)
except ValueError as error:
    assert "requires both shared reader entries" in str(error)
else:
    raise AssertionError("accepted missing shared annotation entry")
bad = json.loads(json.dumps(annotation_value_op))
bad["signature"]["result"] = "Option (Nat × Array UInt32)"
try:
    Generate.generate([bad, annotation_constant_op], out)
except ValueError as error:
    assert "unsupported borrowed byte query shape" in str(error)
else:
    raise AssertionError("accepted incompatible annotation event width")

override_array_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedQueryScan',
               'callback': {'function': 'ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers',
                            'parameters': ['USize', 'UInt32', 'Bool'],
                            'result': 'IO (Array UInt32)'},
               'function': 'ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute',
               'parameters': ['USize', 'UInt32'],
               'result': 'IO (Array UInt32)'}}
Generate.generate([override_array_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "kswiftk_borrowed_emit_u32_array" in dispatch
assert "lean_array_push(array, lean_box_uint32(callbacks->read" in dispatch
assert "UInt32, UnsafeMutableRawPointer, Load, Read, Emit" in swift
bad = json.loads(json.dumps(override_array_op))
bad["signature"]["callback"]["result"] = "IO (Array UInt64)"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowed array query shape" in str(error)
else:
    raise AssertionError("accepted wrong array element width")

snapshot_array_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedQueryScan',
               'callback': {'function': 'ParserProofs.Runtime.InlineSnapshotSchedulingFFI.readDependencies',
                            'parameters': ['USize', 'UInt32'],
                            'result': 'IO (Array (UInt32 × Bool))'},
               'function': 'ParserProofs.Runtime.InlineSnapshotSchedulingFFI.scheduleSnapshots',
               'parameters': ['USize', 'Array UInt32'],
               'result': 'IO (Array UInt32)'}}
Generate.generate([override_array_op, snapshot_array_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static bool kswiftk_borrowed_emit_u32_array(") == 1
assert dispatch.count("static lean_object *kswiftk_borrowed_query_pair(") == 1
assert "kswiftk_borrowed_query_pair(lean_box_uint32(symbol), lean_box(flag != 0))" in dispatch
assert "UnsafePointer<UInt32>?, Int, UnsafeMutableRawPointer, Scan, Emit" in swift
bad = json.loads(json.dumps(snapshot_array_op))
bad["signature"]["callback"]["result"] = "IO (Array (UInt64 × Bool))"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowed array query shape" in str(error)
else:
    raise AssertionError("accepted wrong dependency pair layout")

sam_output_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedMultiQueryScan',
               'callbacks': [{'function': 'ParserProofs.Runtime.FunctionValueSAMFFI.query',
                              'parameters': ['USize', 'UInt8', 'UInt64', 'UInt64'],
                              'result': 'IO UInt64'},
                             {'function': 'ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding',
                              'parameters': ['USize', 'UInt64', 'UInt64'],
                              'result': 'IO Unit'}],
               'function': 'ParserProofs.Runtime.FunctionValueSAMFFI.plan',
               'parameters': ['USize', 'UInt8', 'UInt64'],
               'result': 'IO UInt64'}}
Generate.generate([sam_output_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "if (!callbacks->out0 || !callbacks->out1)" in dispatch
assert dispatch.index("*callbacks->out0 = value0;") < dispatch.index("*callbacks->out1 = value1;")
assert "if (!callbacks->query0)" in dispatch
assert "UInt8, UInt64, UnsafeRawPointer, Query0, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>" in swift
bad = json.loads(json.dumps(sam_output_op))
bad["signature"]["callbacks"][1]["parameters"][-1] = "UInt32"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted incompatible output width")

constraint_op = {'module': 'ParserProofs.Runtime.BorrowedTokenTests',
 'signature': {'abi': 'borrowedMultiQueryScan',
               'callbacks': [{'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.readInput',
                              'parameters': ['USize', 'USize'],
                              'result': 'UInt64'},
                             {'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.lowerCandidate',
                              'parameters': ['USize', 'USize'],
                              'result': 'UInt32'},
                             {'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.upperCandidate',
                              'parameters': ['USize', 'USize'],
                              'result': 'UInt32'},
                             {'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.isSubtype',
                              'parameters': ['USize', 'UInt32', 'UInt32'],
                              'result': 'Bool'},
                             {'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.emitDecision',
                              'parameters': ['USize', 'UInt8', 'USize', 'UInt32', 'UInt32'],
                              'result': 'IO Unit'}],
               'function': 'ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute',
               'parameters': ['USize', 'USize', 'UInt32'],
               'result': 'IO Bool'}}
Generate.generate([constraint_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert "arg0 > SIZE_MAX / 4 || count != arg0 * 4" in dispatch
assert "input0 > 2 || input1 >= callbacks->arg0" in dispatch
assert "callbacks.words.valid ? matches : 0" in dispatch
assert "UnsafePointer<UInt64>?, Int, Int, UInt32, UnsafeMutableRawPointer, Query1, Query2, Query3, Query4" in swift
bad = json.loads(json.dumps(constraint_op))
bad["signature"]["callbacks"][1]["result"] = "UInt64"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted wrong constraint callback width")

maven_traversal_op = {
    "module": "ParserProofs.Runtime.BorrowedTokenTests",
    "signature": {"abi": "borrowedMultiQueryScan",
                  "function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.compute",
                  "parameters": ["USize", "USize", "USize"], "result": "IO Unit",
                  "callbacks": [
                      {"function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded",
                       "parameters": ["USize", "USize"], "result": "UInt64"},
                      {"function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge",
                       "parameters": ["USize", "USize"], "result": "IO (UInt64 × UInt64 × Bool)"},
                      {"function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor",
                       "parameters": ["USize", "UInt64"], "result": "IO (USize × USize)"},
                      {"function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest",
                       "parameters": ["USize", "UInt64", "Bool"], "result": "IO Unit"},
                      {"function": "ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule",
                       "parameters": ["USize", "UInt64"], "result": "IO Unit"}]},
}
Generate.generate([klib_public_op, maven_traversal_op], out)
dispatch = (out / "TypedDispatch.c").read_text()
swift = (out / "Generated.swift").read_text()
assert dispatch.count("static lean_object *kswiftk_borrowed_query_pair(") == 1
assert "kswiftk_borrowed_query_pair(lean_box_uint64(leaf0), kswiftk_borrowed_query_pair(lean_box_uint64(leaf1), lean_box(leaf2)))" in dispatch
assert "kswiftk_borrowed_query_pair(lean_box_usize(leaf0), lean_box_usize(leaf1))" in dispatch
assert "size_t leaf1 = 0;" in dispatch
assert "UnsafeMutableRawPointer, Int, UnsafePointer<UInt64>?, Int, Query1, Query2, Query3, Query4" in swift
assert "UnsafeMutablePointer<UInt>) -> UInt" in swift
bad = json.loads(json.dumps(maven_traversal_op))
bad["signature"]["callbacks"][2]["result"] = "IO (UInt64 × UInt64 × Bool)"
try:
    Generate.generate([bad], out)
except ValueError as error:
    assert "unsupported borrowedMultiQueryScan shape" in str(error)
else:
    raise AssertionError("accepted incompatible descriptor product")

print("PASS: Python binding generator unit tests")
PY

# 2. Lean Describe.lean + end-to-end Lean -> C -> Swift execution tests.
if ! command -v lean >/dev/null 2>&1 || ! command -v lake >/dev/null 2>&1; then
  echo "SKIP: lean/lake not installed; skipped Describe.lean and end-to-end execution tests"
  exit 0
fi

lean_proj="$TMP_DIR/lean_proj"
mkdir -p "$lean_proj/ParserProofs/Runtime" "$lean_proj/gen"
cp "$REPO_ROOT/Sources/LeanParser/lean-toolchain" "$lean_proj/lean-toolchain"
cp "$REPO_ROOT/Sources/LeanParser/ParserProofs/Runtime/WordPlan.lean" "$lean_proj/ParserProofs/Runtime/"
cat > "$lean_proj/lakefile.toml" <<'EOF'
name = "bindingTypeTest"
defaultTargets = ["ParserProofs"]
[leanOptions]
warningAsError = true

[[lean_lib]]
name = "ParserProofs"
globs = ["ParserProofs.+"]
EOF

cat > "$lean_proj/ParserProofs/Types.lean" <<'EOF'
namespace ParserProofs.Types

inductive KeywordMode where
  | «in»
  | «default»
  | «class»
  deriving DecidableEq

inductive Color where
  | red
  | green
  | blue
  deriving DecidableEq

abbrev ColorAlias := Color
abbrev OptNatAlias := Option Nat

inductive WithPayload where
  | tag (value : Nat)

inductive RecEnum where
  | leaf
  | node (next : RecEnum)

inductive ParamEnum (α : Type) where
  | none

inductive EmptyEnum where

structure NestedStruct where
  x : UInt8

structure EmptyStruct where

private inductive HiddenEnum where
  | secret

structure PrivateInput where
  h : HiddenEnum

def usePrivate (input : PrivateInput) : PrivateInput := input

end ParserProofs.Types
EOF

cat > "$lean_proj/ParserProofs/Runtime/WordFixed.lean" <<'EOF'
import ParserProofs.Types

namespace ParserProofs.Runtime.WordFixed

open ParserProofs.Types

structure Input where
  mode : KeywordMode
  optBool : Option Bool
  optU8 : Option UInt8
  optU32 : Option UInt32
  optU64 : Option UInt64
  optNat : OptNatAlias
  optColor : Option ColorAlias

structure Result where
  mode : KeywordMode
  optBool : Option Bool
  optU8 : Option UInt8
  optU32 : Option UInt32
  optU64 : Option UInt64
  optNat : Option Nat
  optColor : Option Color

def run (input : Input) : Result :=
  { mode := match input.mode with
      | .«in» => .«default»
      | .«default» => .«class»
      | .«class» => .«in»
    optBool := input.optBool.map (!·)
    optU8 := input.optU8.map (· + 1)
    optU32 := input.optU32.map (· + 2)
    optU64 := input.optU64
    optNat := input.optNat.map (· + 10)
    optColor := input.optColor.map fun
      | .red => .green
      | .green => .blue
      | .blue => .red }

end ParserProofs.Runtime.WordFixed
EOF

cat > "$lean_proj/ParserProofs/Runtime/WordScan.lean" <<'EOF'
import ParserProofs.Types

namespace ParserProofs.Runtime.WordScan

open ParserProofs.Types

structure Input where
  bytes : ByteArray
  mode : KeywordMode
  limit : Option UInt32

structure Result where
  firstMatch : Option Nat
  mode : KeywordMode
  echo : Array UInt64

def run (input : Input) : Result :=
  let first := input.bytes.data.findIdx? (· == 42)
  let trimmed := match input.limit with
    | some n => input.bytes.data.extract 0 n.toNat
    | none => input.bytes.data
  { firstMatch := first
    mode := input.mode
    echo := trimmed.map (·.toUInt64) }

end ParserProofs.Runtime.WordScan
EOF

cat > "$lean_proj/ParserProofs/Runtime/WordFixedVar.lean" <<'EOF'
import ParserProofs.Types

namespace ParserProofs.Runtime.WordFixedVar

open ParserProofs.Types

structure Input where
  color : Color
  includeExtra : Option Bool

structure Result where
  selected : Option Color
  values : Array UInt64

def run (input : Input) : Result :=
  match input.includeExtra with
  | none => { selected := none, values := #[] }
  | some false => { selected := some input.color, values := #[10] }
  | some true => { selected := some input.color, values := #[10, 20] }

end ParserProofs.Runtime.WordFixedVar
EOF

cat > "$lean_proj/ParserProofs/Runtime/ScalarFull.lean" <<'EOF'
import ParserProofs.Types

namespace ParserProofs.Runtime.ScalarFull

open ParserProofs.Types

structure Input where
  flag : Bool
  mode : KeywordMode
  optBool : Option Bool
  optU8 : Option UInt8
  optU16 : Option UInt16
  optU32 : Option UInt32
  optU64 : Option UInt64
  optColor : Option Color

structure Result where
  flag : Bool
  mode : KeywordMode
  optBool : Option Bool
  optU8 : Option UInt8
  optColor : Option Color
  hasU64 : Bool

def run (input : Input) : Result :=
  { flag := !input.flag
    mode := input.mode
    optBool := input.optBool.map (!·)
    optU8 := match input.optU8, input.optU16, input.optU32 with
      | some a, some b, some c => some (a + b.toUInt8 + c.toUInt8)
      | some a, _, _ => some a
      | none, _, _ => none
    optColor := input.optColor
    hasU64 := input.optU64 == some 0xffffffffffffffff }

end ParserProofs.Runtime.ScalarFull
EOF

cat > "$lean_proj/ParserProofs/Runtime/ScalarOptU32.lean" <<'EOF'
namespace ParserProofs.Runtime.ScalarOptU32

structure Input where
  present : Bool
  value : UInt32

structure Result where
  out : Option UInt32

def run (input : Input) : Result :=
  { out := if input.present then some input.value else none }

end ParserProofs.Runtime.ScalarOptU32
EOF

cat > "$lean_proj/ParserProofs/BadCases.lean" <<'EOF'
import ParserProofs.Types

namespace ParserProofs.BadCases

open ParserProofs.Types

structure PayloadIn where x : WithPayload
def fPayload (i : PayloadIn) : PayloadIn := i

structure RecIn where x : RecEnum
def fRec (i : RecIn) : RecIn := i

structure ParamIn where x : ParamEnum Nat
def fParam (i : ParamIn) : ParamIn := i

structure EmptyIn where x : EmptyEnum
def fEmpty (i : EmptyIn) : EmptyIn := i

structure StructIn where x : NestedStruct
def fStruct (i : StructIn) : StructIn := i

structure EmptyStructIn where x : EmptyStruct
def fEmptyStruct (i : EmptyStructIn) : EmptyStructIn := i

structure NestedOptIn where x : Option (Option Bool)
def fNestedOpt (i : NestedOptIn) : NestedOptIn := i

structure OptBytesIn where x : Option ByteArray
def fOptBytes (i : OptBytesIn) : OptBytesIn := i

structure OptArrIn where x : Option (Array UInt64)
def fOptArr (i : OptArrIn) : OptArrIn := i

-- The projection is CallbackIn → (UInt64 → UInt32), not CallbackIn → UInt32.
structure CallbackIn where reader : UInt64 → UInt32
def fCallback (i : CallbackIn) : CallbackIn := i

structure CallbackInputControl where value : UInt64

structure CallbackOut where writer : UInt64 → Bool
def fCallbackOut (_ : CallbackInputControl) : CallbackOut := ⟨fun _ => true⟩

def badBorrowedArg (_ : UInt64) (_ : USize) : IO UInt64 := pure 0
def badBorrowedResult (_ : USize) (_ : USize) : IO UInt32 := pure 0
def badBorrowedPure (_ : USize) (_ : USize) : UInt64 := 0
def badBorrowedArity (_ : USize) : IO UInt64 := pure 0
def badBorrowedImplicit {_ctx : USize} (_ : USize) : IO UInt64 := pure 0
def badBorrowedStartType (_ _ : USize) (_ : UInt64) : IO UInt64 := pure 0
def badBorrowedStartImplicit (_ _ : USize) {_start : USize} : IO UInt64 := pure 0
def badBorrowedStartArity (_ _ _ _ _ : USize) : IO UInt64 := pure 0
def badBorrowedFlagOrder (_ _ : USize) (_ : UInt8) (_ : USize) (_ : UInt8) : IO UInt64 := pure 0
def badBorrowedPureFlags (_ _ _ : USize) (_ _ : UInt8) : UInt64 := 0
def badBorrowedTooMany (_ _ _ _ _ _ _ : USize) : IO UInt64 := pure 0
def badBorrowedScalarMode (_ _ _ : USize) : USize := 0
def badBorrowedScalarResult (_ _ : USize) (_ : UInt8) : UInt64 := 0
def badBorrowedScalarImplicit (_ _ : USize) {_mode : UInt8} : USize := 0
def badBorrowedEventArg (_ : UInt64) (_ : USize) : IO Unit := pure ()
def badBorrowedEventResult (_ _ : USize) : IO UInt64 := pure 0
def badBorrowedEventImplicit (_ : USize) {_count : USize} : IO Unit := pure ()



end ParserProofs.BadCases
EOF

cat > "$lean_proj/ParserProofs/Runtime/BorrowedTokenTests.lean" <<'EOF'
namespace ParserProofs.Runtime.BorrowedTokenTests
@[extern "kswiftk_test_read_borrowed_token"]
opaque read (context index : USize) : UInt32
end ParserProofs.Runtime.BorrowedTokenTests

namespace ParserProofs.Runtime.AnonymousFunctionStartFFI
@[export kswiftk_lean_context_parameter_function_offset]
def contextParameterFunctionOffsetFrom (ctx count : USize) : IO UInt64 :=
  if count == 0 then pure 0
  else pure (ParserProofs.Runtime.BorrowedTokenTests.read ctx 0).toUInt64
end ParserProofs.Runtime.AnonymousFunctionStartFFI

namespace ParserProofs.Runtime.CompoundAssignmentFFI
@[export kswiftk_lean_compound_assignment_scan]
def scanFFI (ctx count : USize) : IO UInt64 :=
  if count == 0 then throw (IO.userError "test borrowed token scan failure")
  else pure ((ParserProofs.Runtime.BorrowedTokenTests.read ctx 0).toUInt64 * 8 + 1)
end ParserProofs.Runtime.CompoundAssignmentFFI

namespace ParserProofs.Runtime.PrimaryConstructorHeaderFFI
@[extern "kswiftk_lean_emit_primary_constructor_header_item"]
opaque emitItem (context : USize) (isAnnotation : UInt8)
    (start nameStart nameEnd argumentsStart endIndex : USize) : IO Unit
@[export kswiftk_lean_primary_constructor_header]
def scanFrom (ctx count start : USize) : IO UInt64 := do
  if start > count then throw (IO.userError "test header IO failure")
  if start == count then return count.toUInt64
  let token := ParserProofs.Runtime.BorrowedTokenTests.read ctx start
  if token != 1539 then return 0
  emitItem ctx 0 start 0 0 0 0
  emitItem ctx 1 (start + 1) (start + 2) (start + 3) (start + 4) count
  return count.toUInt64
end ParserProofs.Runtime.PrimaryConstructorHeaderFFI

namespace ParserProofs.Runtime.AnnotationHead
@[extern "kswiftk_lean_emit_annotation_head"]
opaque emitHead (context nameStart nameEnd target invalidTarget : USize) : IO Unit
@[export kswiftk_lean_annotation_head]
def scanFrom (ctx count start : USize) (allow : UInt8) : IO UInt64 := do
  if start > count then throw (IO.userError "test annotation head failure")
  if start == count then return 0
  if ParserProofs.Runtime.BorrowedTokenTests.read ctx start != 1555 then return 0
  if allow != 0 then emitHead ctx (start + 2) count start 0
  else emitHead ctx (start + 2) count 0 start
  return 0
end ParserProofs.Runtime.AnnotationHead

namespace TypeArguments.FFI
@[extern "kswiftk_lean_parse_bracket_element"]
opaque parseBracketElement (context index : USize) : IO UInt64
@[export kswiftk_lean_scan_bracket_literal]
def scanBracketLiteralFrom (ctx count start : USize) : IO UInt64 := do
  if start > count then throw (IO.userError "test bracket IO failure")
  if start == count then return 0
  if ParserProofs.Runtime.BorrowedTokenTests.read ctx start == 9 then return 3
  parseBracketElement ctx start
end TypeArguments.FFI

namespace TypeArguments.FFI
@[extern "kswiftk_lean_write_local_function_return_type_end"]
opaque writeLocalFunctionReturnTypeEnd (context endIndex : USize) : IO Unit
@[export kswiftk_lean_local_function_header_tail]
def localFunctionHeaderTailFrom (ctx count start : USize) (allow : UInt8) : IO UInt64 := do
  if count == 0 then throw (IO.userError "test local header failure")
  if count == 1 then return 0
  if count == 2 then
    writeLocalFunctionReturnTypeEnd ctx 2
    return 1
  if count == 3 then
    writeLocalFunctionReturnTypeEnd ctx start
    return 4
  let endIndex := start + (ParserProofs.Runtime.BorrowedTokenTests.read ctx start).toUSize
  writeLocalFunctionReturnTypeEnd ctx endIndex
  return if allow != 0 then count.toUInt64 else endIndex.toUInt64
end TypeArguments.FFI

namespace TypeArguments.FFI
@[extern "kswiftk_lean_write_local_declaration_tail"]
opaque writeLocalDeclarationTail (ctx first last diagnostic marker : USize) : IO Unit
@[export kswiftk_lean_local_declaration_tail]
def scanLocalDeclarationTailFrom (ctx count : USize) : IO UInt64 := do
  if count == 0 then
    writeLocalDeclarationTail ctx 0 0 0 0
    return 0
  if count == 1 then throw (IO.userError "test declaration IO failure")
  if count == 2 then return 0
  if count == 3 then
    writeLocalDeclarationTail ctx 1 3 0 3
    return 1
  if count == 4 then
    writeLocalDeclarationTail ctx 1 5 0 4
    return 0
  if count == 5 then
    writeLocalDeclarationTail ctx 1 2 5 3
    return 0
  if count == 6 then
    writeLocalDeclarationTail ctx 6 6 6 1
    return 2
  let last := count - 1
  let kind := ParserProofs.Runtime.BorrowedTokenTests.read ctx last
  writeLocalDeclarationTail ctx 1 last last last
  return kind.toUInt64
end TypeArguments.FFI

namespace ParserProofs.Runtime.SecondaryConstructorDelegation
@[extern "kswiftk_lean_emit_secondary_constructor_delegation"]
opaque emitScan (context keywordIndex argumentsStart argumentsEnd : USize) : IO Unit
@[export kswiftk_lean_secondary_constructor_delegation]
def scanFrom (ctx count start : USize) : IO UInt64 := do
  if count == 0 then return 0
  if count == 1 then throw (IO.userError "test delegation IO failure")
  if count == 2 then return 1
  let keyword := start + 1
  if count == 3 then emitScan ctx keyword 0 0
  else if count == 4 then emitScan ctx keyword (start + 3) (start + 3)
  else if count == 5 then emitScan ctx keyword (start + 2) count
  else if count == 6 then emitScan ctx keyword 0 count
  else emitScan ctx keyword (start + 3) count
  return (ParserProofs.Runtime.BorrowedTokenTests.read ctx start).toUInt64
end ParserProofs.Runtime.SecondaryConstructorDelegation

namespace TypeArguments.FFI
private def testStart (ctx count start : USize) (bias : UInt64) : IO UInt64 :=
  if start > count then pure 0
  else if start == count then throw (IO.userError "test borrowed start failure")
  else pure ((ParserProofs.Runtime.BorrowedTokenTests.read ctx start).toUInt64 + bias)

@[export kswiftk_lean_annotation_type_argument_end]
def annotationTypeArgumentEndFrom (ctx count start : USize) : IO UInt64 :=
  testStart ctx count start 1
@[export kswiftk_lean_delegate_semicolon_span]
def delegateSemicolonSpanFFI (ctx count start : USize) : IO UInt64 :=
  testStart ctx count start 2
@[export kswiftk_lean_supertype_constructor_argument_end]
def constructorArgumentEndFFI (ctx count start : USize) : IO UInt64 :=
  testStart ctx count start 3
@[export kswiftk_lean_supertype_constructor_tail]
def scanSupertypeConstructorTailFFI (ctx count start : USize) : IO UInt64 :=
  testStart ctx count start 4
@[export kswiftk_lean_top_level_semicolon_span]
def topLevelSemicolonSpanFFI (ctx count start : USize) : IO UInt64 :=
  testStart ctx count start 5
@[export kswiftk_lean_balanced_delimiter]
def scanBalancedDelimiterFrom (ctx count start : USize) (opening closing : UInt8) : IO UInt64 :=
  testStart ctx count start (opening.toUInt64 * 256 + closing.toUInt64)
@[export kswiftk_lean_brace_body]
def braceBodyFFI (ctx count start rewind : USize) : IO UInt64 :=
  testStart ctx count start rewind.toUInt64
@[export kswiftk_lean_supertype_header]
def supertypeHeaderScanFFI (ctx count start limit : USize) (mode operation : UInt8) : IO UInt64 :=
  testStart ctx count start (limit.toUInt64 * 65536 + mode.toUInt64 * 256 + operation.toUInt64)
end TypeArguments.FFI

namespace ParserProofs.Runtime.LocalNominalHeaderFFI
@[export kswiftk_lean_local_nominal_header]
def scan (ctx count start : USize) : UInt64 :=
  if start >= count then 0
  else (ParserProofs.Runtime.BorrowedTokenTests.read ctx start).toUInt64
end ParserProofs.Runtime.LocalNominalHeaderFFI

namespace ParserProofs.Runtime.TemplateIdentifierScan
@[extern "kswiftk_lean_template_scalar_at"]
opaque scalarAt (ctx index : USize) : UInt32
@[export kswiftk_lean_template_identifier_run]
def run (ctx count : USize) (mode : UInt8) : USize :=
  if count == 0 then 0
  else if mode == 0 then
    (scalarAt ctx 0).toUSize + (scalarAt ctx 1).toUSize * 256
  else (scalarAt ctx count).toUSize + (scalarAt ctx 1).toUSize
end ParserProofs.Runtime.TemplateIdentifierScan

namespace ParserProofs.Runtime.StringBodyScanFFI
@[extern "kswiftk_lean_string_body_scan_byte_at"]
opaque byteAt (ctx index : USize) : UInt8
@[extern "kswiftk_lean_string_body_scan_scalar_at"]
opaque scalarAt (ctx index : USize) : UInt32
@[extern "kswiftk_lean_string_body_scan_write"]
opaque emit (ctx kind start stop : USize) : IO Unit
@[export kswiftk_lean_string_body_scan_compute]
def compute (ctx count : USize) : IO Unit := do
  if count == 0 then emit ctx 7 0 0
  else if byteAt ctx 0 == 255 then throw (IO.userError "fixture error")
  else
    emit ctx (byteAt ctx 0).toUSize 0 1
    emit ctx (scalarAt ctx 1).toUSize 1 count
    emit ctx (byteAt ctx count).toUSize count count
end ParserProofs.Runtime.StringBodyScanFFI

namespace ParserProofs.Runtime.NominalInvokeApplicabilityFFI
@[extern "kswiftk_lean_nominal_invoke_read_tier"]
opaque readTier (context : USize) (tier : UInt8) : IO UInt8
@[export kswiftk_lean_nominal_invoke_select_tier]
def selectTier (context : USize) : IO UInt64 := do
  for tier in [0, 1, 2] do
    match ← readTier context tier with
    | 2 => return tier.toUInt64
    | 0 | 1 => pure ()
    | _ => throw (IO.userError "invalid tier")
  return 3
end ParserProofs.Runtime.NominalInvokeApplicabilityFFI

namespace ParserProofs.Runtime.AbstractActualMemberFlagsFFI
@[extern "kswiftk_lean_query_abstract_actual_member_flags"]
opaque query (context : USize) (stage : UInt8) (expected actual : USize) : IO USize
@[export kswiftk_lean_inherit_abstract_actual_member_flags]
def run (context : USize) (a b c d : UInt8) : IO Unit := do
  if a == 0 || b == 0 || c == 0 || d == 0 then return
  let result ← query context 1 0 0
  if result == 0 then throw (IO.userError "fixture failure")
  let _ ← query context 8 result (result + 1)
end ParserProofs.Runtime.AbstractActualMemberFlagsFFI

namespace ParserProofs.Runtime.LateinitIsInitializedFFI
@[extern "kswiftk_lean_lateinit_is_initialized_query"]
opaque readFact (context : USize) (kind : UInt8) (id : UInt64) : IO UInt64
@[export kswiftk_lean_lateinit_is_initialized_compute]
def compute (context : USize) (literal : UInt8) (file scope : UInt64) (count : USize) : IO UInt8 := do
  if literal == 0 then return 0
  let answer ← readFact context 0 file
  if answer == 0 then throw (IO.userError "fixture failure")
  let other ← readFact context 5 scope
  return (answer + other + count.toUInt64).toUInt8
end ParserProofs.Runtime.LateinitIsInitializedFFI

namespace ParserProofs.Runtime.ExpectActualFunctionSignatureFFI
@[extern "kswiftk_lean_query_expect_actual_function_signature"]
opaque query (context : USize) (stage : UInt8) (index : USize) : IO UInt8
@[export kswiftk_lean_match_expect_actual_function_signature]
def run (context expect actual : USize) (deferReturn : UInt8) : IO UInt8 := do
  let first ← query context 0 expect
  if first == 0 then throw (IO.userError "fixture failure")
  if expect != actual then return 0
  if deferReturn != 0 then return 1
  return if (← query context 11 actual) != 0 then 1 else 0
end ParserProofs.Runtime.ExpectActualFunctionSignatureFFI

namespace ParserProofs.Runtime.JVMContextResolutionFFI
@[extern "kswiftk_lean_jvm_context_probe"]
opaque probe (context : USize) (kind : UInt8) (index : USize) : IO UInt8
@[export kswiftk_lean_jvm_context_resolution_compute]
def compute (context : USize) (bound : UInt8) (scopes implicits : USize) : IO UInt64 := do
  if bound != 0 then
    let result ← probe context 0 0
    if result != 0 then return 1
  let localResult ← probe context 1 scopes
  if localResult == 255 then throw (IO.userError "fixture failure")
  if localResult != 0 then return 1
  return if (← probe context 2 implicits) != 0 then 1 else 0
end ParserProofs.Runtime.JVMContextResolutionFFI

namespace ParserProofs.Runtime.CatchTypeResolutionFFI
@[extern "kswiftk_lean_catch_type_lookup"]
opaque query (context : USize) (operation : UInt8) (index : USize) : IO UInt8
@[export kswiftk_lean_catch_type_resolution_compute]
def compute (context length : USize) (present resolved : UInt8) : IO UInt64 := do
  if present == 0 then return 0
  if resolved == 0 then return 1
  let value ← query context 2 length
  if value == 255 then throw (IO.userError "fixture failure")
  return value.toUInt64
end ParserProofs.Runtime.CatchTypeResolutionFFI

namespace ParserProofs.Runtime.AnnotationSymbolResolutionFFI
@[extern "kswiftk_lean_annotation_symbol_query"]
opaque query (context : USize) (operation : UInt8) (index depth : USize) : IO UInt64
@[export kswiftk_lean_annotation_symbol_resolve]
def resolveAt (context depth owners imports : USize) (qualified allowGlobal : Bool) : IO UInt64 := do
  if qualified then return ← query context 3 owners depth
  if allowGlobal then return ← query context 9 imports 0
  throw (IO.userError "fixture failure")
end ParserProofs.Runtime.AnnotationSymbolResolutionFFI

namespace ParserProofs.Runtime.MethodIdentity
@[extern "kswiftk_lean_method_identity_read"]
opaque readField (context : USize) (field : UInt8) (id peer : UInt32) (index : USize) : UInt64
@[export kswiftk_lean_method_identity_compute]
def compute (context : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  if lhs == rhs then true
  else if wildcards then readField context 6 rhs lhs 17 == 0xffffffffffffffff
  else readField context 1 lhs rhs 0 == 1
end ParserProofs.Runtime.MethodIdentity

namespace ParserProofs.Runtime.ClassifierLookupFFI
@[extern "kswiftk_lean_classifier_lookup_query"]
opaque query (context : USize) (operation : UInt8) : BaseIO UInt8
@[export kswiftk_lean_classifier_lookup_compute]
def compute (context : USize) : IO UInt64 := do
  let first ← query context 0
  if first == 255 then throw (IO.userError "fixture failure")
  if first != 0 then return first.toUInt64
  return (← query context 3).toUInt64
end ParserProofs.Runtime.ClassifierLookupFFI

namespace ParserProofs.Runtime.ZipDirectoryFFI
@[extern "kswiftk_lean_zip_read_byte"]
opaque readByte (context : USize) (offset : UInt64) : UInt8
@[extern "kswiftk_lean_zip_emit_entry"]
opaque emitEntry (context : USize) (a b c d : UInt64) (method : UInt16) (crc size : UInt32) : IO Unit
@[extern "kswiftk_lean_zip_set_error_name"]
opaque setErrorName (context : USize) (a b : UInt64) : IO Unit
@[export kswiftk_lean_zip_decode]
def decodeDirectory (context : USize) (count entryLimit totalLimit : UInt64) : IO UInt64 := do
  if count == 0 then return 1
  let value := readByte context 0
  if value == 255 then throw (IO.userError "fixture failure")
  if value == 254 then
    setErrorName context entryLimit totalLimit
    return 6
  emitEntry context 0 count entryLimit totalLimit value.toUInt16 0xffffffff 0xfffffffe
  return (readByte context count).toUInt64
end ParserProofs.Runtime.ZipDirectoryFFI

namespace ParserProofs.Runtime.JVMRawMethodCodeFFI
@[extern "kswiftk_lean_jvm_raw_read_byte"]
opaque readByte (context index : USize) : UInt8
@[extern "kswiftk_lean_jvm_raw_matches_name"]
opaque matchesName (context : USize) (name : UInt16) : Bool
@[extern "kswiftk_lean_jvm_raw_write_word"]
opaque writeWord (context index value : USize) : IO Unit
@[extern "kswiftk_lean_jvm_raw_emit_row"]
opaque emitRow (context a b c d : USize) : IO Unit
@[export kswiftk_lean_jvm_raw_method_scan]
def methodScan (context start limit : USize) : IO UInt64 := do
  if start >= limit then return 0
  if !matchesName context 65535 then return 0
  writeWord context 0 (readByte context start).toUSize
  emitRow context start limit 17 19
  return 1
@[export kswiftk_lean_jvm_raw_code_scan]
def codeScan (context start limit : USize) : IO UInt64 := do
  if start >= limit then return 0
  if readByte context start == 255 then
    let value := readByte context limit
    writeWord context 0 value.toUSize
  else if readByte context start == 254 then
    writeWord context 6 99
  else
    writeWord context 5 limit
    emitRow context 1 2 3 4
  return 1
end ParserProofs.Runtime.JVMRawMethodCodeFFI

namespace ParserProofs.Runtime.ActualTypeAlias
@[extern "kswiftk_lean_actual_typealias_lookup"]
opaque readFact (context : USize) (field : UInt8) (id : UInt32) : IO UInt64
@[export kswiftk_lean_actual_typealias_target]
def target (context : USize) (start : UInt32) (resolveMemberOwner : UInt8) : IO UInt64 := do
  let fact ← readFact context resolveMemberOwner start
  if fact == 0 then throw (IO.userError "fixture failure")
  return fact
@[export kswiftk_lean_actual_typealias_member]
def member (context : USize) (owner : UInt32) (expectedKind : UInt8) (candidate : UInt32) (kind : UInt8) : IO UInt64 := do
  let first ← readFact context expectedKind owner
  let second ← readFact context kind candidate
  return if first == second then 1 else 0
end ParserProofs.Runtime.ActualTypeAlias

namespace ParserProofs.Runtime.ComponentOperatorExtensionFFI
@[extern "kswiftk_lean_component_extension_load_fallback"]
opaque loadFallback (context : USize) : IO USize
@[extern "kswiftk_lean_component_extension_read"]
opaque readWord (context index : USize) : IO UInt64
@[export kswiftk_lean_component_extension_compute]
def compute (context scopedCount : USize) : IO UInt64 := do
  if scopedCount != 0 then
    let value ← readWord context scopedCount
    if value == 255 then throw (IO.userError "fixture failure")
    if value != 0 then return value
  let count ← loadFallback context
  if count == 0 then return 0
  readWord context count
end ParserProofs.Runtime.ComponentOperatorExtensionFFI

namespace ParserProofs.Runtime.KlibExternalConstructorFFI
@[extern "kswiftk_lean_klib_external_constructor_read_arity"]
opaque readArity (context : USize) (candidate : UInt64) : UInt64
@[extern "kswiftk_lean_klib_external_constructor_read_compatibility"]
opaque readCompatibility (context : USize) (candidate argument : UInt64) : UInt8
@[export kswiftk_lean_klib_external_constructor_select]
def select (context : USize) (argumentCount candidateCount : UInt64) : UInt64 :=
  if candidateCount == 0 then 0
  else if readArity context candidateCount == argumentCount then
    (readCompatibility context candidateCount argumentCount).toUInt64
  else 0
end ParserProofs.Runtime.KlibExternalConstructorFFI

namespace ParserProofs.Runtime.FunctionCallableArgumentShapeFFI
@[extern "kswiftk_lean_function_callable_shape_dispatch_matches"]
opaque dispatchMatches (context : USize) : IO Bool
@[extern "kswiftk_lean_function_callable_shape_probe_argument"]
opaque probeArgument (context : USize) (index : UInt64) (receiverIsExplicit : Bool) : IO Bool
@[export kswiftk_lean_function_callable_shape_argument_accepts]
def acceptsProbedArgument (tag : UInt8) (first second : UInt64) : Bool :=
  (tag == 7 && first == 0xFFFFFFFFFFFFFFFF && second == 41) ||
  (tag == 1 && first == 0 && second == 0)
@[export kswiftk_lean_function_callable_shape_accepts]
def acceptsFromSwift (context : USize) (site : UInt8)
    (hasReceiver nonNull hasTypeArguments hasLabels hasSpread : Bool)
    (parameterCount inferredCount argumentCount : UInt64) : IO UInt64 := do
  if site == 255 then throw (IO.userError "fixture failure")
  if !nonNull || hasTypeArguments || hasLabels || hasSpread || parameterCount != inferredCount then return 0
  if !(← dispatchMatches context) then return 0
  if argumentCount == 0 then return 1
  return if ← probeArgument context argumentCount hasReceiver then 1 else 0
end ParserProofs.Runtime.FunctionCallableArgumentShapeFFI

namespace ParserProofs.Runtime.TypeAnnotationParameterScopeFFI
@[extern "kswiftk_lean_type_annotation_scope_query"]
opaque query (context : USize) (operation : UInt8) (index : UInt64) : IO UInt64
@[extern "kswiftk_lean_type_annotation_scope_emit"]
opaque emit (context : USize) (name symbol : UInt32) : IO Unit
@[export kswiftk_lean_type_annotation_scope_compute]
def compute (context : USize) (first : UInt32) : IO UInt64 := do
  if first == 0 then throw (IO.userError "test scope transport failure")
  let owner ← query context 0 first.toUInt64
  if owner == 0xffffffffffffffff then return owner
  let entry ← query context 5 owner
  emit context (entry >>> 32).toUInt32 entry.toUInt32
  return 0
end ParserProofs.Runtime.TypeAnnotationParameterScopeFFI

namespace ParserProofs.Runtime.RuntimeArrayComponentFFI
@[extern "kswiftk_lean_array_component_query"]
opaque query (context : USize) (operation : UInt8) (id : UInt32) : IO UInt64
@[extern "kswiftk_lean_array_component_emit"]
opaque emit (context : USize) (reified : Bool) (id : UInt32) : IO Unit
@[export kswiftk_lean_array_component_plan]
def compute (context : USize) (input anyType : UInt32) (useReified : Bool) : IO Unit := do
  if input == 0 then return
  let value ← query context 255 input
  if value == 0xFFFFFFFFFFFFFFFF then throw (IO.userError "fixture failure")
  emit context useReified value.toUInt32
  emit context false anyType
end ParserProofs.Runtime.RuntimeArrayComponentFFI

namespace ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI
@[extern "kswiftk_lean_object_outer_read"]
opaque read (context : USize) (operation : UInt8) (id : UInt32) : IO UInt64
@[extern "kswiftk_lean_object_outer_emit"]
opaque emit (context : USize) (kind : UInt8) (id : UInt32) : IO Unit
@[export kswiftk_lean_object_outer_compute]
def compute (context : USize) (enclosing implicit : UInt64) : IO Unit := do
  if enclosing == 0xFFFFFFFFFFFFFFFF then return
  let value ← read context 255 enclosing.toUInt32
  if value == 0xFFFFFFFFFFFFFFFF then throw (IO.userError "fixture failure")
  emit context 2 value.toUInt32
  emit context 1 implicit.toUInt32
end ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI

namespace ParserProofs.Runtime.NestedCallTypeContainmentFFI
@[extern "kswiftk_lean_nested_call_type_read_node"]
opaque readNodeWord (context : USize) (type : UInt32) : UInt64
@[extern "kswiftk_lean_nested_call_type_read_child"]
opaque readChildWord (context : USize) (type : UInt32) (index : USize) : UInt64
@[export kswiftk_lean_nested_call_type_contains_compute]
def compute (context : USize) (root : UInt32) (target : UInt8) (depth : UInt64) : UInt8 :=
  if depth == 0 then 0
  else if readNodeWord context root == target.toUInt64 then 1
  else if readChildWord context root depth.toUSize == 0xFFFFFFFFFFFFFFFF then 0
  else target
end ParserProofs.Runtime.NestedCallTypeContainmentFFI

namespace ParserProofs.Runtime.TypeVariableSearchFFI
@[extern "kswiftk_lean_type_variable_load_node"]
opaque loadNode (context : USize) (node : UInt32) : IO UInt64
@[extern "kswiftk_lean_type_variable_read_child"]
opaque readChild (context : USize) (index : USize) : IO UInt32
@[export kswiftk_lean_type_variable_search]
def search (context : USize) (root : UInt32) : IO Bool := do
  if root == 0 then return false
  let node ← loadNode context root
  if node == 0xFFFFFFFFFFFFFFFF then throw (IO.userError "fixture failure")
  if node == 1 then return true
  let child ← readChild context node.toUSize
  return child == 0xFFFFFFFF
end ParserProofs.Runtime.TypeVariableSearchFFI

namespace ParserProofs.Runtime.NestedCallExpectedTypeFFI
@[extern "kswiftk_lean_nested_call_expected_shape"]
opaque readShape (context : USize) (type : UInt32) : IO UInt64
@[extern "kswiftk_lean_nested_call_expected_argument"]
opaque readArgument (context : USize) (type : UInt32) (index : USize) : IO UInt64
@[extern "kswiftk_lean_nested_call_expected_is_linked_hash_map"]
opaque isLinkedHashMap (context : USize) : IO Bool
@[extern "kswiftk_lean_nested_call_expected_emit_invariant_argument"]
opaque emitInvariantArgument (context : USize) (type : UInt32) : IO Unit
@[export kswiftk_lean_nested_call_expected_compute]
def compute (context : USize) (mode : UInt8) (original expected : UInt32) : IO UInt64 := do
  if mode == 255 then throw (IO.userError "fixture failure")
  if mode == 0 then return ← readShape context original
  if !(← isLinkedHashMap context) then return 0
  let arg ← readArgument context expected (← readShape context original).toUSize
  emitInvariantArgument context arg.toUInt32
  return arg
end ParserProofs.Runtime.NestedCallExpectedTypeFFI

namespace ParserProofs.Runtime.AnnotationConstantFFI
@[extern "kswiftk_lean_annotation_constant_read_node"]
opaque readNode (context : USize) (id : UInt32) : IO UInt64
@[extern "kswiftk_lean_annotation_constant_read_argument"]
opaque readArgument (context : USize) (id : UInt32) (index : USize) : IO UInt32
@[export kswiftk_lean_annotation_constant_compute]
def compute (context : USize) (root : UInt32) : IO UInt64 := do
  if root == 0 then return 0
  let node ← readNode context root
  if node == 1 then return 1
  if node == 0xFFFFFFFFFFFFFFFF then throw (IO.userError "fixture failure")
  return (← readArgument context root node.toUSize).toUInt64
end ParserProofs.Runtime.AnnotationConstantFFI

namespace ParserProofs.Runtime.JVMMetadataIndexedTypesFFI
@[extern "kswiftk_lean_jvm_metadata_type_load"]
opaque loadNode (context : USize) (reference : UInt64) : IO UInt64
@[extern "kswiftk_lean_jvm_metadata_type_child"]
opaque readChild (context index : USize) : IO UInt64
@[extern "kswiftk_lean_jvm_metadata_type_finish"]
opaque finishNode (context : USize) (reference : UInt64) (nullable : Bool) : IO Bool
@[export kswiftk_lean_jvm_metadata_type_expand]
def expandFromSwift (context : USize) (root : UInt64) (tableSize firstNullable : USize) : IO Bool := do
  if tableSize == 0 then return false
  let header ← loadNode context root
  if header == 0xFFFFFFFFFFFFFFFF then throw (IO.userError "fixture failure")
  let child ← readChild context firstNullable
  finishNode context child (header == 1)
end ParserProofs.Runtime.JVMMetadataIndexedTypesFFI

namespace ParserProofs.Runtime.JavaCheckedListFFI
@[extern "kswiftk_lean_java_checked_list_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64
@[extern "kswiftk_lean_java_checked_list_arity"]
opaque liftedArity (context index : USize) : UInt64
@[export kswiftk_lean_java_checked_list_compute]
def compute (context : USize) (count : UInt64) : UInt64 :=
  if count == 0 then 0
  else let index := readWord context 0
       if index == 0xFFFFFFFFFFFFFFFF then
         -- Deliberately malformed read; generated transport must reject.
         readWord context count
       else liftedArity context index.toUSize
end ParserProofs.Runtime.JavaCheckedListFFI

namespace ParserProofs.Runtime.EffectiveSAMFFI
@[extern "kswiftk_lean_sam_read_concrete_key"]
opaque readConcreteKey (context index : USize) : UInt64
@[extern "kswiftk_lean_sam_query"]
opaque query (context : USize) (kind : UInt8) (first second : UInt64) : IO UInt64
@[export kswiftk_lean_sam_compute]
def compute (context count candidates : USize) : IO UInt64 := do
  if count == 0 then return 0
  let first := readConcreteKey context 0
  if first == 0xFFFFFFFFFFFFFFFF then return readConcreteKey context count
  if candidates == 0 then throw (IO.userError "fixture failure")
  query context 255 first candidates.toUInt64
end ParserProofs.Runtime.EffectiveSAMFFI

namespace ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI
@[extern "kswiftk_lean_imported_object_dispatch_read_word"]
opaque readWord (context index : USize) : UInt64
@[extern "kswiftk_lean_imported_object_dispatch_query"]
opaque query (context : USize) (kind : UInt8) (first second : UInt64) : IO UInt64
@[export kswiftk_lean_imported_object_dispatch_resolve]
def resolve (context : USize) (name : UInt64) (imports candidates : USize) : IO UInt64 := do
  let count := 3 * imports + candidates
  if count == 0 then return 1
  let last := readWord context (count - 1)
  if last == 0xFFFFFFFFFFFFFFFF then return readWord context count
  if name == 0 then throw (IO.userError "fixture failure")
  query context 11 name last
end ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI

namespace ParserProofs.Runtime.InlineMetadataDependenciesFFI
@[extern "kswiftk_lean_inline_metadata_root"]
opaque readRoot (context index : USize) : UInt64
@[extern "kswiftk_lean_inline_metadata_load_row"]
opaque loadRow (context : USize) (node : UInt64) : IO USize
@[extern "kswiftk_lean_inline_metadata_read_edge"]
opaque readEdge (context index : USize) : IO UInt64
@[extern "kswiftk_lean_inline_metadata_emit_symbol"]
opaque emitSymbol (context : USize) (symbol : UInt32) : IO Unit
@[export kswiftk_lean_inline_metadata_dependencies_compute]
def compute (context count : USize) : IO Unit := do
  if count == 0 then return
  let root := readRoot context 0
  if root == 0xFFFFFFFFFFFFFFFF then
    let invalid := readRoot context count
    if invalid != 0 then emitSymbol context invalid.toUInt32
    return
  let size ← loadRow context root
  if size == 0 then throw (IO.userError "fixture failure")
  let edge ← readEdge context (size - 1)
  emitSymbol context edge.toUInt32
end ParserProofs.Runtime.InlineMetadataDependenciesFFI

namespace ParserProofs.Runtime.NominalLayoutOrderFFI
@[extern "kswiftk_lean_nominal_layout_read_root"]
opaque readRoot (context index : USize) : UInt32
@[extern "kswiftk_lean_nominal_layout_load_parents"]
opaque loadParents (context : USize) (node : UInt32) : IO USize
@[extern "kswiftk_lean_nominal_layout_read_parent"]
opaque readParent (context index : USize) : IO UInt32
@[extern "kswiftk_lean_nominal_layout_emit"]
opaque emit (context : USize) (kind : UInt8) (node : UInt32) : IO Unit
@[export kswiftk_lean_nominal_layout_compute]
def compute (context count : USize) (maxDepth maxTypes : UInt64) : IO Unit := do
  if count == 0 then return
  let root := readRoot context 0
  if root == 0xFFFFFFFF then
    let invalid := readRoot context count
    if invalid != 0 then emit context 0 invalid
    return
  let size ← loadParents context root
  if size == 0 then throw (IO.userError "fixture failure")
  let parent ← readParent context (size - 1)
  emit context (maxDepth.toUInt8) (parent + maxTypes.toUInt32)
end ParserProofs.Runtime.NominalLayoutOrderFFI

namespace ParserProofs.Runtime.CallableReferenceTargetFFI
@[extern "kswiftk_lean_callable_reference_read_candidate"]
opaque readCandidate (context index : USize) : UInt32
@[extern "kswiftk_lean_callable_reference_expected_context"]
opaque expectedContextCode (context : USize) : IO UInt8
@[extern "kswiftk_lean_callable_reference_probe_binding"]
opaque bindingCode (context : USize) (probe : UInt8) (candidate : UInt32) : IO UInt8
@[extern "kswiftk_lean_callable_reference_allows_unmatched"]
opaque allowsUnmatched (context : USize) (candidate : UInt32) : IO Bool
@[export kswiftk_lean_callable_reference_target_compute]
def compute (context count : USize) : IO UInt64 := do
  if count == 0 then return 0
  let candidate := readCandidate context 0
  if candidate == 0xFFFFFFFF then return (readCandidate context count).toUInt64
  let kind ← expectedContextCode context
  if kind == 0 then throw (IO.userError "fixture failure")
  let code ← bindingCode context kind candidate
  if ← allowsUnmatched context candidate then return code.toUInt64 + candidate.toUInt64
  return 0
end ParserProofs.Runtime.CallableReferenceTargetFFI

namespace ParserProofs.Runtime.LocalOperatorExtensionFFI
@[extern "kswiftk_lean_local_operator_extension_query"]
opaque query (context candidate fact : USize) : UInt8
@[extern "kswiftk_lean_local_operator_extension_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit
@[export kswiftk_lean_local_operator_extension_compute]
def compute (context count : USize) (mode extra : UInt8) : IO UInt64 := do
  if mode == 0 then return 0
  if mode == 3 then throw (IO.userError "fixture failure")
  let fact := query context count extra.toUSize
  writeWord context count.toUInt64
  writeWord context fact.toUInt64
  return if mode == 2 then 1 else 2
end ParserProofs.Runtime.LocalOperatorExtensionFFI

namespace ParserProofs.Runtime.TestSuiteHooksFFI
@[extern "kswiftk_lean_test_suite_hook_flags"]
opaque readFlags (context index : USize) : UInt8
@[extern "kswiftk_lean_test_suite_hook_name_lt"]
opaque nameLT (context lhs rhs : USize) : Bool
@[extern "kswiftk_lean_test_suite_hook_write"]
opaque write (context : USize) (value : UInt64) : IO Unit
@[export kswiftk_lean_test_suite_hooks_compute]
def compute (context count : USize) (hasSuite : Bool) : IO UInt64 := do
  if count == 0 then
    write context 0
    return 1
  let first := readFlags context 0
  if first == 255 then
    let bad := readFlags context count
    if bad != 0 then write context bad.toUInt64
    return 0
  if first == 254 then throw (IO.userError "fixture failure")
  let last := readFlags context (count - 1)
  let before := if nameLT context count (count - 1) then first else last
  write context before.toUInt64
  write context last.toUInt64
  return if hasSuite then 2 else 1
end ParserProofs.Runtime.TestSuiteHooksFFI

namespace ParserProofs.Runtime.KlibPublicSignatureFFI
@[extern "kswiftk_lean_klib_public_signature_read"]
opaque readNode (context : USize) (frame index : UInt64) : IO (UInt8 × UInt64 × UInt64)
@[extern "kswiftk_lean_klib_public_signature_assemble"]
opaque assembleNode (context : USize) (frame : UInt64) : IO Bool
@[export kswiftk_lean_klib_public_signature_resolve]
def run (context : USize) (index : UInt64) : IO UInt64 := do
  let (tag, first, second) ← readNode context 0xFFFFFFFFFFFFFFFF index
  if tag == 255 then throw (IO.userError "fixture failure")
  if ← assembleNode context first then return second
  return 0
end ParserProofs.Runtime.KlibPublicSignatureFFI

namespace ParserProofs.Runtime.KlibCallableSignatureFFI
@[extern "kswiftk_lean_klib_callable_input"]
opaque readInput (context index : USize) : UInt64
@[extern "kswiftk_lean_klib_callable_resolve"]
opaque resolveType (context : USize) (index : UInt64) : IO (Option String)
@[export kswiftk_lean_klib_callable_compute]
def compute (context : USize) (flags : UInt8) (contextCount valueCount : USize) : IO (Option String) := do
  if flags == 6 then throw (IO.userError "fixture failure")
  let first := readInput context 0
  let some text ← resolveType context first | return none
  if flags == 7 then
    let invalid := readInput context (2 + contextCount + valueCount * 2)
    if invalid != 0 then return none
  return some (text ++ ":" ++ toString contextCount.toNat ++ ":" ++ toString valueCount.toNat)
end ParserProofs.Runtime.KlibCallableSignatureFFI

namespace ParserProofs.Runtime.ImportedMethodResolutionFFI
@[extern "kswiftk_lean_imported_method_read_word"]
opaque readWord (context index : USize) : UInt64
@[extern "kswiftk_lean_imported_method_read_signature"]
opaque readSignature (context : USize) (source : UInt8) (index : USize) : IO ByteArray
@[extern "kswiftk_lean_imported_method_load_shape"]
opaque loadShape (context : USize) (index : USize) : IO UInt64
@[export kswiftk_lean_imported_method_resolve]
def resolve (context count : USize) (arity : UInt64) (isSuspend : UInt8) : IO UInt64 := do
  if count == 0 then return 0
  let word := readWord context 0
  if word == 0 then return 0
  let signature ← readSignature context 0 0
  let shape ← loadShape context count
  let next ← readSignature context 1 (USize.ofNat arity.toNat)
  if isSuspend != 0 then
    let invalid := readWord context (count * 5)
    if invalid != 0 then return 0
  if signature.data == #[255,0] && next.data == #[1,0] && shape == 0xffffffffffffffff then return word
  return 0
end ParserProofs.Runtime.ImportedMethodResolutionFFI

namespace ParserProofs.Runtime.JVMAnnotationValue
@[extern "kswiftk_lean_jvm_annotation_byte_at"]
opaque byteAt (context index : USize) : UInt8
@[export kswiftk_lean_jvm_annotation_value_compute]
def compute (context count : USize) (skip : Bool) : Option (Nat × Array UInt64) := do
  if count == 0 then return ← none
  let first := byteAt context 0
  if first == 0 then return ← none
  if first == 1 then
    let bad := byteAt context count
    return (count.toNat, #[bad.toUInt64])
  return (count.toNat, if skip then #[] else #[UInt64.ofNat first.toNat, 0xFFFFFFFFFFFFFFFF])
@[export kswiftk_lean_jvm_annotation_constant_compute]
def constantBits (context count : USize) (wide : Bool) : UInt64 :=
  let first := byteAt context 0
  if first == 1 then (byteAt context count).toUInt64
  else UInt64.ofNat first.toNat + (if wide then 0xFFFFFFFFFFFFFF00 else 0xFFFFFF00)
end ParserProofs.Runtime.JVMAnnotationValue

namespace ParserProofs.Runtime.InlineSnapshotSchedulingFFI
@[extern "kswiftk_lean_inline_snapshot_read_dependencies"]
opaque readDependencies (context : USize) (symbol : UInt32) : IO (Array (UInt32 × Bool))
@[export kswiftk_lean_inline_snapshot_schedule]
def scheduleSnapshots (context : USize) (roots : Array UInt32) : IO (Array UInt32) := do
  let mut result : Array UInt32 := #[]
  for root in roots do
    if root == 0 then throw (IO.userError "fixture error")
    let dependencies ← readDependencies context root
    for (symbol, flag) in dependencies do
      if flag then result := result.push symbol
    result := result.push root
  return result
end ParserProofs.Runtime.InlineSnapshotSchedulingFFI

namespace ParserProofs.Runtime.NearestOverrideCandidatesFFI
@[extern "kswiftk_lean_nearest_override_read_members"]
opaque readMembers (context : USize) (owner : UInt32) (wantMatches : Bool) : IO (Array UInt32)
@[export kswiftk_lean_nearest_override_compute]
def compute (context : USize) (owner : UInt32) : IO (Array UInt32) := do
  if owner == 0 then return #[]
  if owner == 1 then throw (IO.userError "fixture failure")
  let first ← readMembers context owner false
  let second ← readMembers context owner true
  return first ++ second
end ParserProofs.Runtime.NearestOverrideCandidatesFFI

namespace ParserProofs.Runtime.FunctionValueSAMFFI
@[extern "kswiftk_lean_function_value_sam_query"]
opaque query (context : USize) (operation : UInt8) (first second : UInt64) : IO UInt64
@[extern "kswiftk_lean_function_value_sam_write_binding"]
opaque writeBinding (context : USize) (function interface : UInt64) : IO Unit
@[export kswiftk_lean_function_value_sam_plan]
def plan (context : USize) (operation : UInt8) (input : UInt64) : IO UInt64 := do
  if operation == 0 then return ← query context operation input 0
  if operation == 1 then
    if input != 0 then return 0
    let value ← query context operation input 0
    if value == 0 then return 0
    writeBinding context value (value - 1)
    return 2
  throw (IO.userError "fixture operation")
end ParserProofs.Runtime.FunctionValueSAMFFI

namespace ParserProofs.Runtime.ConstraintSolutionSelectionFFI
@[extern "kswiftk_lean_constraint_solution_read"]
opaque readInput (context index : USize) : UInt64
@[extern "kswiftk_lean_constraint_solution_lower"]
opaque lowerCandidate (context row : USize) : UInt32
@[extern "kswiftk_lean_constraint_solution_upper"]
opaque upperCandidate (context row : USize) : UInt32
@[extern "kswiftk_lean_constraint_solution_is_subtype"]
opaque isSubtype (context : USize) (lower upper : UInt32) : Bool
@[extern "kswiftk_lean_constraint_solution_emit"]
opaque emitDecision (context : USize) (kind : UInt8) (row : USize) (candidate other : UInt32) : IO Unit
@[export kswiftk_lean_constraint_solution_compute]
def compute (context count : USize) (errorType : UInt32) : IO Bool := do
  if count == 0 then return true
  let mode := readInput context 0
  let row := if mode == 1 then count else 0
  let lower := lowerCandidate context row
  let upper := upperCandidate context row
  emitDecision context (if mode == 2 then 3 else 0) row lower upper
  if mode == 3 then
    let invalid := readInput context (count * 4)
    if invalid != 0 then return false
  return isSubtype context lower upper && errorType == 0xFFFFFFFF
end ParserProofs.Runtime.ConstraintSolutionSelectionFFI

namespace ParserProofs.Runtime.MavenDependencyTraversalFFI
@[extern "kswiftk_lean_maven_traversal_read_excluded"]
opaque readExcluded (context index : USize) : UInt64
@[extern "kswiftk_lean_maven_traversal_read_edge"]
opaque readEdge (context index : USize) : IO (UInt64 × UInt64 × Bool)
@[extern "kswiftk_lean_maven_traversal_load_descriptor"]
opaque loadDescriptor (context : USize) (moduleID : UInt64) : IO (USize × USize)
@[extern "kswiftk_lean_maven_traversal_emit_request"]
opaque emitRequest (context : USize) (version : UInt64) (strict : Bool) : IO Unit
@[extern "kswiftk_lean_maven_traversal_finish_module"]
opaque finishModule (context : USize) (moduleID : UInt64) : IO Unit
@[export kswiftk_lean_maven_traversal_compute]
def compute (context rootCount excludedCount : USize) : IO Unit := do
  if excludedCount == 0 then return
  let excluded := readExcluded context 0
  if excluded == 0xFFFFFFFFFFFFFFFF then
    let invalid := readExcluded context excludedCount
    if invalid != 0 then finishModule context invalid
    return
  let (moduleID, version, strict) ← readEdge context rootCount
  let (count, constraints) ← loadDescriptor context moduleID
  if count == 0 then throw (IO.userError "fixture failure")
  emitRequest context version strict
  finishModule context constraints.toUInt64
end ParserProofs.Runtime.MavenDependencyTraversalFFI


















EOF

(cd "$lean_proj" && lake build ParserProofs.Types ParserProofs.BadCases \
  ParserProofs.Runtime.WordFixed \
  ParserProofs.Runtime.WordScan \
  ParserProofs.Runtime.WordFixedVar \
  ParserProofs.Runtime.ScalarFull \
  ParserProofs.Runtime.ScalarOptU32 ParserProofs.Runtime.BorrowedTokenTests >/dev/null)

# Verify Describe.lean rejects unsupported inductive / Option / callback forms.
for bad_fn in \
  ParserProofs.BadCases.fPayload \
  ParserProofs.BadCases.fRec \
  ParserProofs.BadCases.fParam \
  ParserProofs.BadCases.fEmpty \
  ParserProofs.BadCases.fStruct \
  ParserProofs.BadCases.fEmptyStruct \
  ParserProofs.BadCases.fNestedOpt \
  ParserProofs.BadCases.fOptBytes \
  ParserProofs.BadCases.fOptArr \
  ParserProofs.BadCases.fCallback \
  ParserProofs.BadCases.fCallbackOut \
  ParserProofs.Types.usePrivate; do
  {
    printf 'import Lean\nimport ParserProofs.BadCases\nimport ParserProofs.Types\n'
    awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
    printf '\n#describe word %s\n' "$bad_fn"
  } > "$TMP_DIR/BadDescribe.lean"
  if (cd "$lean_proj" && lake env lean "$TMP_DIR/BadDescribe.lean" >/dev/null 2>&1); then
    echo "FAIL: Describe.lean unexpectedly accepted $bad_fn" >&2
    exit 1
  fi
done
for bad_fn in badBorrowedArg badBorrowedResult badBorrowedPure badBorrowedArity badBorrowedImplicit \
  badBorrowedStartType badBorrowedStartImplicit badBorrowedStartArity \
  badBorrowedFlagOrder badBorrowedPureFlags badBorrowedTooMany; do
  {
    printf 'import Lean\nimport ParserProofs.BadCases\n'
    awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
    printf '\n#describe borrowedTokenScan ParserProofs.BadCases.%s\n' "$bad_fn"
  } > "$TMP_DIR/BadDescribe.lean"
  if (cd "$lean_proj" && lake env lean "$TMP_DIR/BadDescribe.lean") > "$TMP_DIR/bad-borrowed.log" 2>&1; then
    echo "FAIL: Describe accepted invalid borrowed token scan $bad_fn" >&2
    exit 1
  fi
  grep -Fq "borrowedTokenScan requires (USize, USize) -> IO UInt64" "$TMP_DIR/bad-borrowed.log"
done
for bad_fn in badBorrowedScalarMode badBorrowedScalarResult badBorrowedScalarImplicit; do
  {
    printf 'import Lean\nimport ParserProofs.BadCases\n'
    awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
    printf '\n#describe borrowedScalarScan ParserProofs.BadCases.%s\n' "$bad_fn"
  } > "$TMP_DIR/BadDescribe.lean"
  if (cd "$lean_proj" && lake env lean "$TMP_DIR/BadDescribe.lean") > "$TMP_DIR/bad-scalar.log" 2>&1; then
    echo "FAIL: Describe accepted invalid borrowed scalar scan $bad_fn" >&2
    exit 1
  fi
  grep -Fq "borrowedScalarScan requires (USize, USize, UInt8) -> USize" "$TMP_DIR/bad-scalar.log"
done
for bad_fn in badBorrowedEventArg badBorrowedEventResult badBorrowedEventImplicit; do
  {
    printf 'import Lean\nimport ParserProofs.BadCases\n'
    awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
    printf '\n#describe borrowedScalarEventScan ParserProofs.BadCases.%s\n' "$bad_fn"
  } > "$TMP_DIR/BadDescribe.lean"
  if (cd "$lean_proj" && lake env lean "$TMP_DIR/BadDescribe.lean") > "$TMP_DIR/bad-event.log" 2>&1; then
    echo "FAIL: Describe accepted invalid borrowed scalar event scan $bad_fn" >&2
    exit 1
  fi
  grep -Fq "borrowedScalarEventScan requires (USize, USize) -> IO Unit" "$TMP_DIR/bad-event.log"
done
for transform in ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.BadCases.fEmpty; do
  {
    printf 'import Lean\nimport ParserProofs.Runtime.BorrowedTokenTests\nimport ParserProofs.BadCases\n'
    awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
    printf '\n#describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument %s\n' "$transform"
  } > "$TMP_DIR/BadDescribe.lean"
  if (cd "$lean_proj" && lake env lean "$TMP_DIR/BadDescribe.lean") > "$TMP_DIR/bad-transform.log" 2>&1; then
    echo "FAIL: Describe accepted invalid callback transform $transform" >&2
    exit 1
  fi
  grep -Eq "borrowedMultiQueryScan (requires an audited transformed callback shape|transform( or callback)? must belong to the operation's imported module)" "$TMP_DIR/bad-transform.log"
done
echo "PASS: Describe.lean rejected all unsupported inductive/Option/callback forms"

# Run Describe.lean and Generate.py on all test modules.
{
  printf 'import Lean\n'
  printf 'import ParserProofs.Runtime.WordFixed\n'
  printf 'import ParserProofs.Runtime.WordScan\n'
  printf 'import ParserProofs.Runtime.WordFixedVar\n'
  printf 'import ParserProofs.Runtime.ScalarFull\n'
  printf 'import ParserProofs.Runtime.ScalarOptU32\n'
  printf 'import ParserProofs.Runtime.BorrowedTokenTests\n'
  awk '!/^import Lean$/' "$REPO_ROOT/Scripts/lean_bindings/Describe.lean"
  cat <<'EOF'

#describe word ParserProofs.Runtime.WordFixed.run
#describe word ParserProofs.Runtime.WordScan.run
#describe word ParserProofs.Runtime.WordFixedVar.run
#describe scalar ParserProofs.Runtime.ScalarFull.run
#describe scalar ParserProofs.Runtime.ScalarOptU32.run
#describe borrowedTokenScan ParserProofs.Runtime.AnonymousFunctionStartFFI.contextParameterFunctionOffsetFrom
#describe borrowedTokenScan ParserProofs.Runtime.CompoundAssignmentFFI.scanFFI
#describe borrowedQueryScan ParserProofs.Runtime.PrimaryConstructorHeaderFFI.scanFrom ParserProofs.Runtime.PrimaryConstructorHeaderFFI.emitItem
#describe borrowedQueryScan ParserProofs.Runtime.AnnotationHead.scanFrom ParserProofs.Runtime.AnnotationHead.emitHead
#describe borrowedQueryScan TypeArguments.FFI.scanBracketLiteralFrom TypeArguments.FFI.parseBracketElement
#describe borrowedQueryScan TypeArguments.FFI.localFunctionHeaderTailFrom TypeArguments.FFI.writeLocalFunctionReturnTypeEnd
#describe borrowedQueryScan TypeArguments.FFI.scanLocalDeclarationTailFrom TypeArguments.FFI.writeLocalDeclarationTail
#describe borrowedQueryScan ParserProofs.Runtime.SecondaryConstructorDelegation.scanFrom ParserProofs.Runtime.SecondaryConstructorDelegation.emitScan
#describe borrowedTokenScan TypeArguments.FFI.annotationTypeArgumentEndFrom
#describe borrowedTokenScan TypeArguments.FFI.delegateSemicolonSpanFFI
#describe borrowedTokenScan TypeArguments.FFI.constructorArgumentEndFFI
#describe borrowedTokenScan TypeArguments.FFI.scanSupertypeConstructorTailFFI
#describe borrowedTokenScan TypeArguments.FFI.topLevelSemicolonSpanFFI
#describe borrowedTokenScan TypeArguments.FFI.scanBalancedDelimiterFrom
#describe borrowedTokenScan TypeArguments.FFI.braceBodyFFI
#describe borrowedTokenScan TypeArguments.FFI.supertypeHeaderScanFFI
#describe borrowedTokenScan ParserProofs.Runtime.LocalNominalHeaderFFI.scan
#describe borrowedScalarScan ParserProofs.Runtime.TemplateIdentifierScan.run
#describe borrowedScalarEventScan ParserProofs.Runtime.StringBodyScanFFI.compute
#describe borrowedQueryScan ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier
#describe borrowedQueryScan ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query
#describe borrowedQueryScan ParserProofs.Runtime.LateinitIsInitializedFFI.compute ParserProofs.Runtime.LateinitIsInitializedFFI.readFact
#describe borrowedQueryScan ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query
#describe borrowedQueryScan ParserProofs.Runtime.JVMContextResolutionFFI.compute ParserProofs.Runtime.JVMContextResolutionFFI.probe
#describe borrowedQueryScan ParserProofs.Runtime.CatchTypeResolutionFFI.compute ParserProofs.Runtime.CatchTypeResolutionFFI.query
#describe borrowedQueryScan ParserProofs.Runtime.AnnotationSymbolResolutionFFI.resolveAt ParserProofs.Runtime.AnnotationSymbolResolutionFFI.query
#describe borrowedQueryScan ParserProofs.Runtime.MethodIdentity.compute ParserProofs.Runtime.MethodIdentity.readField
#describe borrowedQueryScan ParserProofs.Runtime.ClassifierLookupFFI.compute ParserProofs.Runtime.ClassifierLookupFFI.query
#describe borrowedByteEventScan ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory ParserProofs.Runtime.ZipDirectoryFFI.readByte ParserProofs.Runtime.ZipDirectoryFFI.emitEntry ParserProofs.Runtime.ZipDirectoryFFI.setErrorName
#describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
#describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.codeScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
#describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.target ParserProofs.Runtime.ActualTypeAlias.readFact
#describe borrowedQueryScan ParserProofs.Runtime.ActualTypeAlias.member ParserProofs.Runtime.ActualTypeAlias.readFact
#describe borrowedMultiQueryScan ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord
#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibExternalConstructorFFI.select ParserProofs.Runtime.KlibExternalConstructorFFI.readArity ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility
#describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument
#describe borrowedMultiQueryScan ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.compute ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.query ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.emit
#describe borrowedMultiQueryScan ParserProofs.Runtime.RuntimeArrayComponentFFI.compute ParserProofs.Runtime.RuntimeArrayComponentFFI.query ParserProofs.Runtime.RuntimeArrayComponentFFI.emit
#describe borrowedMultiQueryScan ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.compute ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.read ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.emit
#describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord
#describe borrowedMultiQueryScan ParserProofs.Runtime.TypeVariableSearchFFI.search ParserProofs.Runtime.TypeVariableSearchFFI.loadNode ParserProofs.Runtime.TypeVariableSearchFFI.readChild
#describe borrowedMultiQueryScan ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument
#describe borrowedMultiQueryScan ParserProofs.Runtime.AnnotationConstantFFI.compute ParserProofs.Runtime.AnnotationConstantFFI.readNode ParserProofs.Runtime.AnnotationConstantFFI.readArgument
#describe borrowedMultiQueryScan ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode
#describe borrowedMultiQueryScan ParserProofs.Runtime.JavaCheckedListFFI.compute ParserProofs.Runtime.JavaCheckedListFFI.readWord ParserProofs.Runtime.JavaCheckedListFFI.liftedArity
#describe borrowedMultiQueryScan ParserProofs.Runtime.EffectiveSAMFFI.compute ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey ParserProofs.Runtime.EffectiveSAMFFI.query
#describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.readWord ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.query
#describe borrowedMultiQueryScan ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute ParserProofs.Runtime.InlineMetadataDependenciesFFI.readRoot ParserProofs.Runtime.InlineMetadataDependenciesFFI.loadRow ParserProofs.Runtime.InlineMetadataDependenciesFFI.readEdge ParserProofs.Runtime.InlineMetadataDependenciesFFI.emitSymbol
#describe borrowedMultiQueryScan ParserProofs.Runtime.NominalLayoutOrderFFI.compute ParserProofs.Runtime.NominalLayoutOrderFFI.readRoot ParserProofs.Runtime.NominalLayoutOrderFFI.loadParents ParserProofs.Runtime.NominalLayoutOrderFFI.readParent ParserProofs.Runtime.NominalLayoutOrderFFI.emit
#describe borrowedMultiQueryScan ParserProofs.Runtime.CallableReferenceTargetFFI.compute ParserProofs.Runtime.CallableReferenceTargetFFI.readCandidate ParserProofs.Runtime.CallableReferenceTargetFFI.expectedContextCode ParserProofs.Runtime.CallableReferenceTargetFFI.bindingCode ParserProofs.Runtime.CallableReferenceTargetFFI.allowsUnmatched
#describe borrowedMultiQueryScan ParserProofs.Runtime.LocalOperatorExtensionFFI.compute ParserProofs.Runtime.LocalOperatorExtensionFFI.query ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord
#describe borrowedMultiQueryScan ParserProofs.Runtime.TestSuiteHooksFFI.compute ParserProofs.Runtime.TestSuiteHooksFFI.readFlags ParserProofs.Runtime.TestSuiteHooksFFI.nameLT ParserProofs.Runtime.TestSuiteHooksFFI.write
#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibPublicSignatureFFI.run ParserProofs.Runtime.KlibPublicSignatureFFI.readNode ParserProofs.Runtime.KlibPublicSignatureFFI.assembleNode
#describe borrowedMultiQueryScan ParserProofs.Runtime.KlibCallableSignatureFFI.compute ParserProofs.Runtime.KlibCallableSignatureFFI.readInput ParserProofs.Runtime.KlibCallableSignatureFFI.resolveType
#describe borrowedMultiQueryScan ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve ParserProofs.Runtime.ImportedMethodResolutionFFI.readWord ParserProofs.Runtime.ImportedMethodResolutionFFI.readSignature ParserProofs.Runtime.ImportedMethodResolutionFFI.loadShape
#describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.compute ParserProofs.Runtime.JVMAnnotationValue.byteAt
#describe borrowedQueryScan ParserProofs.Runtime.JVMAnnotationValue.constantBits ParserProofs.Runtime.JVMAnnotationValue.byteAt
#describe borrowedQueryScan ParserProofs.Runtime.InlineSnapshotSchedulingFFI.scheduleSnapshots ParserProofs.Runtime.InlineSnapshotSchedulingFFI.readDependencies
#describe borrowedQueryScan ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers
#describe borrowedMultiQueryScan ParserProofs.Runtime.FunctionValueSAMFFI.plan ParserProofs.Runtime.FunctionValueSAMFFI.query ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding
#describe borrowedMultiQueryScan ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute ParserProofs.Runtime.ConstraintSolutionSelectionFFI.readInput ParserProofs.Runtime.ConstraintSolutionSelectionFFI.lowerCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.upperCandidate ParserProofs.Runtime.ConstraintSolutionSelectionFFI.isSubtype ParserProofs.Runtime.ConstraintSolutionSelectionFFI.emitDecision
#describe borrowedMultiQueryScan ParserProofs.Runtime.MavenDependencyTraversalFFI.compute ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule
EOF
} > "$TMP_DIR/GoodDescribe.lean"

(cd "$lean_proj" && lake env lean "$TMP_DIR/GoodDescribe.lean") > "$TMP_DIR/schema.jsonl"
python3 -B "$REPO_ROOT/Scripts/lean_bindings/Generate.py" "$lean_proj/gen" < "$TMP_DIR/schema.jsonl"
if grep -q 'Self.encodeByteInvocationWords' "$lean_proj/gen/Generated.swift"; then
  echo "FAIL: ordinary WordScan must retain its short request encoder" >&2
  exit 1
fi

cp "$lean_proj/gen"/TypedDispatch*.lean "$lean_proj/ParserProofs/Runtime/"
cp "$lean_proj/gen/TypedScalar.lean" "$lean_proj/ParserProofs/Runtime/"

(cd "$lean_proj" && lake build \
  ParserProofs.Runtime.TypedScalar \
  ParserProofs.Runtime.TypedDispatch0 \
  ParserProofs.Runtime.TypedDispatch1 \
  ParserProofs.Runtime.TypedDispatch2 \
  ParserProofs.Runtime.TypedDispatch3 \
  ParserProofs.Runtime.TypedDispatch4 \
  ParserProofs.Runtime.TypedDispatch5 \
  ParserProofs.Runtime.TypedDispatch6 \
  ParserProofs.Runtime.TypedDispatch7)
echo "PASS: Generated TypedScalar.lean and TypedDispatch*.lean built with warningAsError=true"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "SKIP: swiftc not installed; skipped Swift execution test"
  exit 0
fi

# Compile and link a self-contained shared library with minimal C word-plan bridge, then run Swift 6 tests.
lean_prefix=$(cd "$lean_proj" && lean --print-prefix)
lean_lib="$lean_prefix/lib/lean"
c_compiler=${CC:-}
case "$(uname -s)" in
  Darwin)
    sdk_root=${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}
    [[ -n "$c_compiler" ]] || c_compiler=$(xcrun --sdk macosx --find clang)
    lib_ext=dylib
    c_flags=(-fPIC -O2 -isysroot "$sdk_root" -mmacosx-version-min=26.0 -I "$lean_prefix/include" -I "$lean_proj")
    link_flags=(-dynamiclib -isysroot "$sdk_root" -mmacosx-version-min=26.0 -Wl,-w -lc++ \
      "$lean_lib/libStd.a" "$lean_lib/libInit.a" "$lean_lib/libleanrt.a" \
      "$lean_lib/libcadical.a" "$lean_prefix/lib/libgmp.a" "$lean_prefix/lib/libuv.a")
    ;;
  Linux)
    c_compiler=${c_compiler:-cc}
    lib_ext=so
    c_flags=(-fPIC -O2 -I "$lean_prefix/include" -I "$lean_proj")
    link_flags=(-shared -lstdc++ -L "$lean_lib" -lleanshared "-Wl,-rpath,$lean_lib" -lm -ldl -pthread)
    ;;
  *)
    echo "SKIP: unsupported OS for live execution test"
    exit 0
    ;;
esac

cat > "$lean_proj/BridgeSupport.h" <<'EOF'
#ifndef TEST_BRIDGE_SUPPORT_H
#define TEST_BRIDGE_SUPPORT_H
#include <lean/lean.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
typedef lean_object *(*kswiftk_lean_word_plan_compute)(size_t, uint64_t);
typedef uint32_t (*read_token_fn)(void *, size_t);
typedef struct { void *state; read_token_fn read_token; } parser_callbacks;
extern lean_object *kswiftk_lean_context_parameter_function_offset(size_t, size_t);
extern lean_object *kswiftk_lean_compound_assignment_scan(size_t, size_t);
extern lean_object *kswiftk_lean_primary_constructor_header(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_annotation_head(size_t, size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_scan_bracket_literal(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_local_function_header_tail(size_t, size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_local_declaration_tail(size_t, size_t);
extern lean_object *kswiftk_lean_secondary_constructor_delegation(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_annotation_type_argument_end(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_delegate_semicolon_span(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_supertype_constructor_argument_end(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_supertype_constructor_tail(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_top_level_semicolon_span(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_balanced_delimiter(size_t, size_t, size_t, uint8_t, uint8_t);
extern lean_object *kswiftk_lean_brace_body(size_t, size_t, size_t, size_t);
extern lean_object *kswiftk_lean_supertype_header(size_t, size_t, size_t, size_t, uint8_t, uint8_t);
extern uint64_t kswiftk_lean_local_nominal_header(size_t, size_t, size_t);
extern size_t kswiftk_lean_template_identifier_run(size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_string_body_scan_compute(size_t, size_t);
extern lean_object *kswiftk_lean_nominal_invoke_select_tier(size_t);
extern lean_object *kswiftk_lean_inherit_abstract_actual_member_flags(size_t, uint8_t, uint8_t, uint8_t, uint8_t);
extern lean_object *kswiftk_lean_lateinit_is_initialized_compute(size_t, uint8_t, uint64_t, uint64_t, size_t);
extern lean_object *kswiftk_lean_match_expect_actual_function_signature(size_t, size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_jvm_context_resolution_compute(size_t, uint8_t, size_t, size_t);
extern lean_object *kswiftk_lean_catch_type_resolution_compute(size_t, size_t, uint8_t, uint8_t);
extern lean_object *kswiftk_lean_annotation_symbol_resolve(size_t, size_t, size_t, size_t, uint8_t, uint8_t);
extern uint8_t kswiftk_lean_method_identity_compute(size_t, uint8_t, uint32_t, uint32_t);
extern lean_object *kswiftk_lean_classifier_lookup_compute(size_t);
extern lean_object *kswiftk_lean_zip_decode(size_t, uint64_t, uint64_t, uint64_t);
extern lean_object *kswiftk_lean_jvm_raw_method_scan(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_jvm_raw_code_scan(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_actual_typealias_target(size_t, uint32_t, uint8_t);
extern lean_object *kswiftk_lean_actual_typealias_member(size_t, uint32_t, uint8_t, uint32_t, uint8_t);
extern lean_object *kswiftk_lean_component_extension_compute(size_t, size_t);
extern uint64_t kswiftk_lean_klib_external_constructor_select(size_t, uint64_t, uint64_t);
extern uint8_t kswiftk_lean_function_callable_shape_argument_accepts(uint8_t, uint64_t, uint64_t);
extern lean_object *kswiftk_lean_function_callable_shape_accepts(size_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint8_t, uint64_t, uint64_t, uint64_t);
extern lean_object *kswiftk_lean_type_annotation_scope_compute(size_t, uint32_t);
extern lean_object *kswiftk_lean_array_component_plan(size_t, uint32_t, uint32_t, uint8_t);
extern lean_object *kswiftk_lean_object_outer_compute(size_t, uint64_t, uint64_t);
extern uint8_t kswiftk_lean_nested_call_type_contains_compute(size_t, uint32_t, uint8_t, uint64_t);
extern lean_object *kswiftk_lean_type_variable_search(size_t, uint32_t);
extern lean_object *kswiftk_lean_nested_call_expected_compute(size_t, uint8_t, uint32_t, uint32_t);
extern lean_object *kswiftk_lean_annotation_constant_compute(size_t, uint32_t);
extern lean_object *kswiftk_lean_jvm_metadata_type_expand(size_t, uint64_t, size_t, size_t);
extern uint64_t kswiftk_lean_java_checked_list_compute(size_t, uint64_t);
extern lean_object *kswiftk_lean_sam_compute(size_t, size_t, size_t);
extern lean_object *kswiftk_lean_imported_object_dispatch_resolve(size_t, uint64_t, size_t, size_t);
extern lean_object *kswiftk_lean_inline_metadata_dependencies_compute(size_t, size_t);
extern lean_object *kswiftk_lean_nominal_layout_compute(size_t, size_t, uint64_t, uint64_t);
extern lean_object *kswiftk_lean_callable_reference_target_compute(size_t, size_t);
extern lean_object *kswiftk_lean_local_operator_extension_compute(size_t, size_t, uint8_t, uint8_t);
extern lean_object *kswiftk_lean_test_suite_hooks_compute(size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_klib_public_signature_resolve(size_t, uint64_t);
extern lean_object *kswiftk_lean_klib_callable_compute(size_t, uint8_t, size_t, size_t);
extern lean_object *kswiftk_lean_imported_method_resolve(size_t, size_t, uint64_t, uint8_t);
extern lean_object *kswiftk_lean_jvm_annotation_value_compute(size_t, size_t, uint8_t);
extern uint64_t kswiftk_lean_jvm_annotation_constant_compute(size_t, size_t, uint8_t);
extern lean_object *kswiftk_lean_inline_snapshot_schedule(size_t, lean_object *);
extern lean_object *kswiftk_lean_nearest_override_compute(size_t, uint32_t);
extern lean_object *kswiftk_lean_function_value_sam_plan(size_t, uint8_t, uint64_t);
extern lean_object *kswiftk_lean_constraint_solution_compute(size_t, size_t, uint32_t);

extern lean_object *kswiftk_lean_maven_traversal_compute(size_t, size_t, size_t);
uint64_t kswiftk_lean_bridge_unpack_uint64(lean_object *);
bool kswiftk_lean_bridge_prepare_thread(void);
uint64_t kswiftk_lean_bridge_run_word_plan(
    const uint64_t *input, size_t input_count, uint64_t *output, size_t capacity,
    kswiftk_lean_word_plan_compute compute);
EOF
printf '#include <string.h>\n' >> "$lean_proj/BridgeSupport.h"
sed -n '/^static inline lean_object \*kswiftk_lean_bridge_copy_bytes(/,/^}/p' "$REPO_ROOT/Sources/LeanParser/BridgeSupport.h" >> "$lean_proj/BridgeSupport.h"
printf '#endif\n' >> "$lean_proj/BridgeSupport.h"

cat > "$lean_proj/TestBridge.c" <<'EOF'
#include "BridgeSupport.h"

extern void lean_initialize_runtime_module(void);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_BorrowedTokenTests(uint8_t builtin);
uint32_t kswiftk_test_read_borrowed_token(size_t raw_ctx, size_t index) {
    parser_callbacks *ctx = (parser_callbacks *)raw_ctx;
    return ctx->read_token(ctx->state, index);
}
uint64_t kswiftk_lean_bridge_unpack_uint64(lean_object *result) {
    uint64_t value = lean_io_result_is_ok(result)
        ? lean_unbox_uint64(lean_io_result_get_value(result)) : UINT64_MAX;
    lean_dec_ref(result);
    return value;
}
extern void lean_init_task_manager(void);
extern void lean_io_mark_end_initialization(void);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedScalar(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch0(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch1(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch2(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch3(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch4(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch5(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch6(uint8_t builtin);
extern lean_object *initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch7(uint8_t builtin);
extern kswiftk_lean_word_plan_compute kswiftk_typed_lookup(uint64_t key);

static bool g_initialized = false;
static bool g_fail_preparation = false;
void kswiftk_test_fail_preparation(uint8_t fail) {
    g_fail_preparation = fail != 0;
}

typedef struct {
    const uint64_t *input;
    size_t input_count;
    uint64_t *output;
    size_t capacity;
    bool overflow;
} word_plan_ctx;

uint64_t kswiftk_lean_word_plan_read_input(size_t raw_ctx, uint64_t index) {
    const word_plan_ctx *ctx = (const word_plan_ctx *)(uintptr_t)raw_ctx;
    if (index >= ctx->input_count) return 0;
    return ctx->input[index];
}

lean_object *kswiftk_lean_word_plan_write_output(size_t raw_ctx, uint64_t index, uint64_t value, lean_object *w) {
    word_plan_ctx *ctx = (word_plan_ctx *)(uintptr_t)raw_ctx;
    if (index < ctx->capacity) {
        ctx->output[index] = value;
    } else {
        ctx->overflow = true;
    }
    return lean_io_result_mk_ok(lean_box(0));
}

static bool init_one(lean_object *res) {
    bool ok = lean_io_result_is_ok(res);
    lean_dec_ref(res);
    return ok;
}

bool kswiftk_lean_bridge_prepare_thread(void) {
    if (g_fail_preparation) return false;
    if (!g_initialized) {
        lean_initialize_runtime_module();
        lean_init_task_manager();
        if (!init_one(initialize_bindingTypeTest_ParserProofs_Runtime_BorrowedTokenTests(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedScalar(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch0(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch1(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch2(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch3(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch4(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch5(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch6(1)) ||
            !init_one(initialize_bindingTypeTest_ParserProofs_Runtime_TypedDispatch7(1))) {
            return false;
        }
        lean_io_mark_end_initialization();
        g_initialized = true;
    }
    return true;
}

uint64_t kswiftk_lean_bridge_run_word_plan(
    const uint64_t *input, size_t input_count, uint64_t *output, size_t capacity,
    kswiftk_lean_word_plan_compute compute
) {
    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    word_plan_ctx ctx = { input, input_count, output, capacity, false };
    lean_object *res = compute((size_t)(uintptr_t)&ctx, (uint64_t)input_count);
    if (!lean_io_result_is_ok(res)) {
        lean_dec_ref(res);
        return UINT64_MAX;
    }
    uint64_t written = lean_unbox_uint64(lean_io_result_get_value(res));
    lean_dec_ref(res);
    if (ctx.overflow) return UINT64_MAX;
    return written;
}

uint64_t kswiftk_typed_invoke(const uint64_t *input, size_t count, uint64_t *output, size_t capacity) {
    if (!input || count == 0 || (capacity && !output)) return UINT64_MAX;
    kswiftk_lean_word_plan_compute compute = kswiftk_typed_lookup(input[0]);
    if (!compute) return UINT64_MAX;
    return kswiftk_lean_bridge_run_word_plan(input, count, output, capacity, compute);
}
EOF

# Note TypedDispatch.c includes "../BridgeSupport.h", so place it under bridge/.
mkdir -p "$lean_proj/bridge"
cp "$lean_proj/gen/TypedDispatch.c" "$lean_proj/bridge/TypedDispatch.c"
cp "$lean_proj/gen/TypedScalar.c" "$lean_proj/TypedScalar.c"

objs=()
idx=0
while IFS= read -r c_src; do
  obj="$TMP_DIR/obj_${idx}.o"
  "$c_compiler" "${c_flags[@]}" -c "$c_src" -o "$obj"
  objs+=("$obj")
  idx=$((idx + 1))
done < <(find "$lean_proj/.lake/build/ir" -name '*.c' | LC_ALL=C sort)

for c_src in "$lean_proj/TestBridge.c" "$lean_proj/bridge/TypedDispatch.c" "$lean_proj/TypedScalar.c"; do
  obj="$TMP_DIR/obj_${idx}.o"
  "$c_compiler" "${c_flags[@]}" -c "$c_src" -o "$obj"
  objs+=("$obj")
  idx=$((idx + 1))
done

test_lib="$TMP_DIR/libtest_bindings.$lib_ext"
"$c_compiler" "${objs[@]}" "${link_flags[@]}" -o "$test_lib"

cat > "$TMP_DIR/main.swift" <<'EOF'
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

package enum EmitMode {
    case native
    var isJVM: Bool { false }
}

func requireLeanResult<T>(_ value: T?) -> T {
    guard let value else { fatalError("unexpected nil") }
    return value
}

enum LeanParser {
    struct Handle: @unchecked Sendable { let ptr: UnsafeMutableRawPointer }
    static let lib = Handle(ptr: dlopen(CommandLine.arguments[1], RTLD_NOW | RTLD_LOCAL)!)
    static func featureSymbol<T>(_ name: String, as type: T.Type) -> T? {
        dlsym(lib.ptr, name).map { unsafeBitCast($0, to: type) }
    }
    static func resolve(_ name: String) -> UnsafeMutableRawPointer? {
        dlsym(lib.ptr, name)
    }
}

struct WatchIncrementalInput: LeanScanRequest {
    let bytes: [UInt8]
    let isJVM: Bool
    struct WordResult { let valid: Bool; let shouldAppend: Bool }
    static let key: UInt64 = 0
    static let outputWidth = 2
    func encodeInvocationWords() -> [UInt64] { [] }
    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> WordResult? { nil }
}

// 1. Word fixed batch: enums (with keywords) + all Option types including UInt64.max.
let rows = [
    WordFixedInput(
        mode: .in, optBool: nil, optU8: nil, optU32: nil,
        optU64: nil, optNat: nil, optColor: nil
    ),
    WordFixedInput(
        mode: .default, optBool: false, optU8: 41, optU32: 1000,
        optU64: UInt64.max, optNat: 5, optColor: .red
    ),
    WordFixedInput(
        mode: .class, optBool: true, optU8: 0, optU32: 0,
        optU64: 0, optNat: 0, optColor: .blue
    ),
]
guard let fixedResults = LeanParser.runWordBatch(rows) else { fatalError("WordFixed failed") }
precondition(fixedResults == [
    WordFixedResult(mode: .default, optBool: nil, optU8: nil, optU32: nil, optU64: nil, optNat: nil, optColor: nil),
    WordFixedResult(mode: .class, optBool: true, optU8: 42, optU32: 1002, optU64: UInt64.max, optNat: 15, optColor: .green),
    WordFixedResult(mode: .in, optBool: false, optU8: 1, optU32: 2, optU64: 0, optNat: 10, optColor: .red),
])

// Verify Lean rejects out-of-range enum / Option tags in word ABI.
let invoke = LeanParser.featureSymbol("kswiftk_typed_invoke", as: LeanWordTransport.Entry.self)!
var badWordInput = [WordFixedInput.key] + [UInt64](repeating: 0, count: WordFixedInput.inputWidth)
badWordInput[1] = 99 // invalid KeywordMode
var scratch = [UInt64](repeating: 0, count: WordFixedInput.outputWidth)
let badEnumStatus = badWordInput.withUnsafeBufferPointer { inp in
    scratch.withUnsafeMutableBufferPointer { out in
        invoke(inp.baseAddress, inp.count, out.baseAddress, out.count)
    }
}
precondition(badEnumStatus == UInt64.max, "Lean must reject invalid enum tag in word ABI")

var badOptInput = [WordFixedInput.key] + [UInt64](repeating: 0, count: WordFixedInput.inputWidth)
badOptInput[2] = 2 // invalid Option tag for optBool
let badOptStatus = badOptInput.withUnsafeBufferPointer { inp in
    scratch.withUnsafeMutableBufferPointer { out in
        invoke(inp.baseAddress, inp.count, out.baseAddress, out.count)
    }
}
precondition(badOptStatus == UInt64.max, "Lean must reject invalid Option tag in word ABI")

// Verify Swift decode rejects invalid enum tags and invalid Option payloads.
let badSwiftWords: [UInt64] = [99, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
precondition(badSwiftWords.withUnsafeBufferPointer { WordFixedInput.decode($0, at: 0) } == nil)
let badSwiftOptWords: [UInt64] = [0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] // none with non-zero payload
precondition(badSwiftOptWords.withUnsafeBufferPointer { WordFixedInput.decode($0, at: 0) } == nil)

// 2. Word scan: ByteArray + Enum + Option UInt32 -> Option Nat + Enum + Array UInt64.
// Preserve the exact v1 framing and little-endian zero-padded partial words,
// including empty input and every byte-count remainder.
for count in 0...65 {
    let bytes = (0..<count).map { UInt8(truncatingIfNeeded: $0 * 73 + 255) }
    let row = WordScanInput(bytes: bytes, mode: .class, limit: 2)
    var expected: [UInt64] = [WordScanInput.key, UInt64(count)]
    for start in stride(from: 0, to: bytes.count, by: 8) {
        var word: UInt64 = 0
        for (index, byte) in bytes[start..<min(start+8, bytes.count)].enumerated() {
            word |= UInt64(byte) << (index * 8)
        }
        expected.append(word)
    }
    // The fixed enum and optional field remain exactly after the byte payload.
    let packed = WordScanInput.encodeByteInvocationWords(bytes, fixedWordCount: 3)
    expected += [2, 1, 2]
    precondition(packed + [2, 1, 2] == expected)
    precondition(row.encodeInvocationWords() == expected)
}

guard let scan1 = LeanParser.runScan(WordScanInput(bytes: [1, 42, 3, 4], mode: .class, limit: 2)) else {
    fatalError("WordScan 1 failed")
}
precondition(scan1 == WordScanResult(firstMatch: 1, mode: .class, echo: [1, 42]))

guard let scan2 = LeanParser.runScan(WordScanInput(bytes: [7, 8], mode: .in, limit: nil)) else {
    fatalError("WordScan 2 failed")
}
precondition(scan2 == WordScanResult(firstMatch: nil, mode: .in, echo: [7, 8]))

// 3. Word fixed-variable: Enum + Option Bool -> Option Enum + Array UInt64.
guard let fv1 = LeanParser.runScan(WordFixedVarInput(color: .green, includeExtra: nil)) else {
    fatalError("WordFixedVar 1 failed")
}
precondition(fv1 == WordFixedVarResult(selected: nil, values: []))
guard let fv2 = LeanParser.runScan(WordFixedVarInput(color: .blue, includeExtra: true)) else {
    fatalError("WordFixedVar 2 failed")
}
precondition(fv2 == WordFixedVarResult(selected: .blue, values: [10, 20]))

// 4. Scalar ABI: Bool, Enum, Option Bool, Option UInt8/16/32/64, Option Enum.
guard let scalars = LeanScalarBindings(resolve: LeanParser.resolve) else {
    fatalError("LeanScalarBindings resolution failed")
}
let s1 = scalars.scalarFull.call(ScalarFullInput(
    flag: false, mode: .in, optBool: nil, optU8: nil, optU16: nil, optU32: nil, optU64: nil, optColor: nil
))
precondition(s1 == ScalarFullResult(flag: true, mode: .in, optBool: nil, optU8: nil, optColor: nil, hasU64: false))

let s2 = scalars.scalarFull.call(ScalarFullInput(
    flag: true, mode: .default, optBool: false, optU8: 10, optU16: 20, optU32: 30, optU64: UInt64.max, optColor: .green
))
precondition(s2 == ScalarFullResult(flag: false, mode: .default, optBool: true, optU8: 60, optColor: .green, hasU64: true))

let s3 = scalars.scalarFull.call(ScalarFullInput(
    flag: false, mode: .class, optBool: true, optU8: 255, optU16: nil, optU32: nil, optU64: 0, optColor: .blue
))
precondition(s3 == ScalarFullResult(flag: true, mode: .class, optBool: false, optU8: 255, optColor: .blue, hasU64: false))

// 5. Scalar Option UInt32 (33-bit output -> UInt64 carrier).
precondition(scalars.scalarOptU32.call(ScalarOptU32Input(present: false, value: 123)) == ScalarOptU32Result(out: nil))
precondition(scalars.scalarOptU32.call(ScalarOptU32Input(present: true, value: 0)) == ScalarOptU32Result(out: 0))
precondition(scalars.scalarOptU32.call(ScalarOptU32Input(present: true, value: UInt32.max)) == ScalarOptU32Result(out: UInt32.max))

// 6. Verify Lean rejects invalid enum and Option tags in scalar ABI (returning sentinel .max).
let scalarSym = String(CommandLine.arguments[2])
typealias ScalarFullRaw = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt16, UInt8, UInt32, UInt8, UInt64, UInt8) -> UInt32
let rawScalar = LeanParser.featureSymbol(scalarSym, as: ScalarFullRaw.self)!
precondition(rawScalar(0, 99, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) == UInt32.max, "scalar must reject invalid enum tag")
precondition(rawScalar(0, 0, 3, 0, 0, 0, 0, 0, 0, 0, 0, 0) == UInt32.max, "scalar must reject invalid Option Bool tag")
precondition(rawScalar(0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0) == UInt32.max, "scalar must reject none with non-zero payload")
precondition(rawScalar(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 9) == UInt32.max, "scalar must reject invalid Option Enum tag")

// The generated scanner entry points retain the synchronous callback ABI.
// Reading a token does not require materializing or walking the rest of the input.
struct BorrowedState { var reads = 0; var value: UInt32 = 42 }
let readBorrowedToken: @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32 = { state, index in
    precondition(index == 0)
    let value = state.assumingMemoryBound(to: BorrowedState.self)
    value.pointee.reads += 1
    return value.pointee.value
}
let contextScan = AnonymousFunctionStartFFIBorrowedTokenScan(resolve: LeanParser.resolve)!
let compoundScan = CompoundAssignmentFFIBorrowedTokenScan(resolve: LeanParser.resolve)!
precondition(AnonymousFunctionStartFFIBorrowedTokenScan(resolve: { _ in nil }) == nil)
var borrowed = BorrowedState()
withUnsafeMutablePointer(to: &borrowed) { state in
    let raw = UnsafeMutableRawPointer(state)
    precondition(contextScan.call(raw, readBorrowedToken, 1_000_000) == 42)
    precondition(state.pointee.reads == 1)
    precondition(compoundScan.call(raw, readBorrowedToken, 1_000_000) == 42 * 8 + 1)
    precondition(state.pointee.reads == 2)
    precondition(contextScan.call(raw, readBorrowedToken, 0) == 0)
    precondition(compoundScan.call(raw, readBorrowedToken, 0) == UInt64.max)
    precondition(state.pointee.reads == 2)
}
// All five factories share a C signature but resolve distinct symbols.
// Check logical large input/late start, safe no-read paths, and distinct
// initialization and IO rejection sentinels.
struct BorrowedStartState { var reads = 0; var index: Int; var value: UInt32 }
let startReader: @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32 = { state, index in
    let value = state.assumingMemoryBound(to: BorrowedStartState.self)
    precondition(index == value.pointee.index)
    value.pointee.reads += 1
    return value.pointee.value
}
let startScans = [
    BorrowedTokenStartScan.annotationTypeArgumentEnd(resolve: LeanParser.resolve)!,
    BorrowedTokenStartScan.delegateSemicolonSpan(resolve: LeanParser.resolve)!,
    BorrowedTokenStartScan.constructorArgumentEnd(resolve: LeanParser.resolve)!,
    BorrowedTokenStartScan.supertypeConstructorTail(resolve: LeanParser.resolve)!,
    BorrowedTokenStartScan.topLevelSemicolonSpan(resolve: LeanParser.resolve)!,
]
precondition(BorrowedTokenStartScan.topLevelSemicolonSpan(resolve: { _ in nil }) == nil)
typealias FailPreparation = @convention(c) (UInt8) -> Void
let failPreparation = LeanParser.featureSymbol("kswiftk_test_fail_preparation", as: FailPreparation.self)!
let primaryScan = PrimaryConstructorHeaderBorrowedScan(resolve: LeanParser.resolve)!
struct HeaderTrace { var indices: [Int] = []; var items: [[Int]] = [] }
var headerTrace = HeaderTrace()
let headerRead: PrimaryConstructorHeaderBorrowedScan.Reader = { state, index in
    state.assumingMemoryBound(to: HeaderTrace.self).pointee.indices.append(index)
    return 1539
}
let headerEmit: PrimaryConstructorHeaderBorrowedScan.Callback = { state, kind, start, first, last, args, end in
    state.assumingMemoryBound(to: HeaderTrace.self).pointee.items.append([Int(kind), start, first, last, args, end])
}
withUnsafeMutablePointer(to: &headerTrace) { state in
    failPreparation(1)
    precondition(primaryScan.call(state, headerRead, headerEmit, 5, 0) == .max)
    failPreparation(0)
    precondition(primaryScan.call(state, headerRead, headerEmit, 0, 1) == .max)
    precondition(primaryScan.call(state, headerRead, headerEmit, 8, 8) == 8)
    let start = Int.max - 5
    precondition(primaryScan.call(state, headerRead, headerEmit, Int.max, start) == UInt64(Int.max))
    precondition(state.pointee.indices == [start])
    precondition(state.pointee.items == [
        [0, start, 0, 0, 0, 0], [1, start + 1, start + 2, start + 3, start + 4, Int.max],
    ])
}
let headScan = AnnotationHeadBorrowedScan(resolve: LeanParser.resolve)!
let headReader: AnnotationHeadBorrowedScan.Reader = { state, index in
    state.assumingMemoryBound(to: [[Int]].self).pointee.append([index])
    return 1555
}
let headEmitter: AnnotationHeadBorrowedScan.Callback = { state, first, end, target, invalid in
    state.assumingMemoryBound(to: [[Int]].self).pointee.append([first, end, target, invalid])
}
var headEvents: [[Int]] = []
withUnsafeMutablePointer(to: &headEvents) { state in
    failPreparation(1)
    precondition(headScan.call(state, headReader, headEmitter, 5, 1, 1) == .max)
    failPreparation(0)
    precondition(headScan.call(state, headReader, headEmitter, 0, 1, 1) == .max)
    precondition(headScan.call(state, headReader, headEmitter, 0, 0, 0) == 0)
    let start = Int.max - 4
    precondition(headScan.call(state, headReader, headEmitter, Int.max, start, 1) == 0)
    precondition(headScan.call(state, headReader, headEmitter, 7, 3, 0) == 0)
    precondition(state.pointee == [[start], [start + 2, Int.max, start, 0], [3], [5, 7, 0, 3]])
}
let bracketScan = BracketLiteralBorrowedScan(resolve: LeanParser.resolve)!
struct BracketTrace {
    var reads: [Int] = []
    var elements: [Int] = []
}
let bracketReader: BracketLiteralBorrowedScan.Reader = { state, index in
    state.assumingMemoryBound(to: BracketTrace.self).pointee.reads.append(index)
    return index == 0 ? 9 : 19
}
let bracketElement: BracketLiteralBorrowedScan.Callback = { state, index in
    state.assumingMemoryBound(to: BracketTrace.self).pointee.elements.append(index)
    return 0x8000_0000_0000_0001
}
var bracketTrace = BracketTrace()
withUnsafeMutablePointer(to: &bracketTrace) { state in
    failPreparation(1)
    precondition(bracketScan.call(state, bracketReader, bracketElement, 4, 1) == .max)
    failPreparation(0)
    precondition(bracketScan.call(state, bracketReader, bracketElement, 0, 1) == .max)
    precondition(bracketScan.call(state, bracketReader, bracketElement, 0, 0) == 0)
    precondition(bracketScan.call(state, bracketReader, bracketElement, 1, 0) == 3)
    precondition(bracketScan.call(state, bracketReader, bracketElement, Int.max, Int.max - 2) == 0x8000_0000_0000_0001)
    precondition(state.pointee.reads == [0, Int.max - 2])
    precondition(state.pointee.elements == [Int.max - 2])
}
let localTailScan = LocalFunctionHeaderTailBorrowedScan(resolve: LeanParser.resolve)!
var localTailState = BorrowedStartState(index: Int.max - 3, value: 1)
withUnsafeMutablePointer(to: &localTailState) { state in
    let start = Int.max - 3
    failPreparation(1)
    precondition(localTailScan.call(state, startReader, Int.max, start, 1) == nil)
    failPreparation(0)
    precondition(localTailScan.call(state, startReader, 0, 0, 0) == nil)
    precondition(localTailScan.call(state, startReader, 1, 0, 0) == nil)
    precondition(localTailScan.call(state, startReader, 2, 0, 1) == nil)
    precondition(localTailScan.call(state, startReader, 3, 0, 1) == nil)
    precondition(localTailScan.call(state, startReader, 5, 6, 0) == nil)
    precondition(state.pointee.reads == 0)
    let split = localTailScan.call(state, startReader, Int.max, start, 1)!
    precondition(split.returnTypeEnd == start + 1 && split.bodyStart == Int.max)
    let same = localTailScan.call(state, startReader, Int.max, start, 0)!
    precondition(same.returnTypeEnd == start + 1 && same.bodyStart == start + 1)
    precondition(state.pointee.reads == 2)
}
let declarationTailScan = LocalDeclarationTailBorrowedScan(resolve: LeanParser.resolve)!
var declarationTailState = BorrowedStartState(index: Int.max - 1, value: 1)
withUnsafeMutablePointer(to: &declarationTailState) { state in
    failPreparation(1)
    precondition(declarationTailScan.call(state, startReader, Int.max) == nil)
    failPreparation(0)
    let empty = declarationTailScan.call(state, startReader, 0)!
    precondition(empty.annotation == nil && empty.initializerMarker == nil && !empty.isDelegated)
    for count in 1 ... 6 {
        precondition(declarationTailScan.call(state, startReader, count) == nil)
    }
    precondition(state.pointee.reads == 0)
    let tail = declarationTailScan.call(state, startReader, Int.max)!
    precondition(tail.annotation?.tokens == 1 ..< (Int.max - 1))
    precondition(tail.annotation?.diagnosticIndex == Int.max - 1)
    precondition(tail.initializerMarker == Int.max - 1 && tail.isDelegated)
    precondition(state.pointee.reads == 1)
}
let delegationScan = SecondaryConstructorDelegationBorrowedScan(resolve: LeanParser.resolve)!
precondition(SecondaryConstructorDelegationBorrowedScan(resolve: { _ in nil }) == nil)
var delegationState = BorrowedStartState(index: 0, value: 1)
withUnsafeMutablePointer(to: &delegationState) { state in
    failPreparation(1)
    precondition(delegationScan.call(state, startReader, 3, 0) == .unavailable)
    failPreparation(0)
    precondition(delegationScan.call(state, startReader, 0, 0) == .absent)
    precondition(delegationScan.call(state, startReader, 1, 0) == .unavailable)
    precondition(delegationScan.call(state, startReader, 2, 0) == .unavailable)
    precondition(state.pointee.reads == 0)
    precondition(delegationScan.call(state, startReader, 3, 0) == .found(.this, keywordIndex: 1, arguments: nil))
    precondition(delegationScan.call(state, startReader, 4, 0) == .found(.this, keywordIndex: 1, arguments: 3 ..< 3))
    precondition(delegationScan.call(state, startReader, 5, 0) == .unavailable)
    precondition(delegationScan.call(state, startReader, 6, 0) == .unavailable)
    state.pointee.value = 3
    precondition(delegationScan.call(state, startReader, 7, 0) == .unavailable)
    state.pointee = BorrowedStartState(index: Int.max - 4, value: 2)
    let match = delegationScan.call(state, startReader, Int.max, Int.max - 4)
    precondition(match == .found(.super_, keywordIndex: Int.max - 3, arguments: (Int.max - 1) ..< Int.max))
    precondition(state.pointee.reads == 1)
}
var startState = BorrowedStartState(index: 999_999, value: 42)
withUnsafeMutablePointer(to: &startState) { state in
    let raw = UnsafeMutableRawPointer(state)
    for (offset, scanner) in startScans.enumerated() {
        failPreparation(1)
        precondition(scanner.call(raw, startReader, 1_000_000, 999_999) == (offset == 0 ? UInt64.max : 0))
        failPreparation(0)
        precondition(state.pointee.reads == offset)
        precondition(scanner.call(raw, startReader, 1_000_000, 999_999) == UInt64(43 + offset))
        precondition(state.pointee.reads == offset + 1)
        precondition(scanner.call(raw, startReader, 1_000_000, 1_000_001) == 0)
        precondition(scanner.call(raw, startReader, 1_000_000, 1_000_000) == UInt64.max)
        precondition(state.pointee.reads == offset + 1)
    }
}
// Extra machine-width parameters and the pure return do not change the
// reader's borrowed lifetime. Exercise distinct ordered UInt8 flag values.
let balancedScan = BalancedDelimiterBorrowedTokenScan(resolve: LeanParser.resolve)!
let braceScan = BraceBodyBorrowedTokenScan(resolve: LeanParser.resolve)!
let headerScan = SupertypeHeaderBorrowedTokenScan(resolve: LeanParser.resolve)!
let nominalScan = LocalNominalHeaderBorrowedTokenScan(resolve: LeanParser.resolve)!
precondition(LocalNominalHeaderBorrowedTokenScan(resolve: { _ in nil }) == nil)
var extraState = BorrowedStartState(index: 999_999, value: 42)
withUnsafeMutablePointer(to: &extraState) { state in
    let raw = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(balancedScan.call(raw, startReader, 1_000_000, 999_999, 3, 255) == UInt64.max)
    precondition(braceScan.call(raw, startReader, 1_000_000, 999_999, 1) == 0)
    precondition(headerScan.call(raw, startReader, 1_000_000, 999_999, 1_000_000, 7, 251) == UInt64.max)
    precondition(nominalScan.call(raw, startReader, 1_000_000, 999_999) == UInt64.max)
    failPreparation(0)
    precondition(state.pointee.reads == 0)
    precondition(balancedScan.call(raw, startReader, 1_000_000, 999_999, 3, 255) == 42 + 3 * 256 + 255)
    precondition(braceScan.call(raw, startReader, 1_000_000, 999_999, 1) == 43)
    precondition(headerScan.call(raw, startReader, 1_000_000, 999_999, 1_000_000, 7, 251)
                 == 42 + UInt64(1_000_000) * 65536 + 7 * 256 + 251)
    precondition(nominalScan.call(raw, startReader, 1_000_000, 999_999) == 42)
    precondition(state.pointee.reads == 4)
    precondition(balancedScan.call(raw, startReader, 1_000_000, 1_000_000, 3, 255) == UInt64.max)
    precondition(braceScan.call(raw, startReader, 1_000_000, 1_000_000, 1) == UInt64.max)
    precondition(headerScan.call(raw, startReader, 1_000_000, 1_000_000, 1_000_000, 7, 251) == UInt64.max)
    precondition(nominalScan.call(raw, startReader, 1_000_000, 1_000_000) == 0)
    precondition(state.pointee.reads == 4)
}
let scalarScan = TemplateIdentifierBorrowedScalarScan(resolve: LeanParser.resolve)!
precondition(TemplateIdentifierBorrowedScalarScan(resolve: { _ in nil }) == nil)
nonisolated(unsafe) var scalarCallbackCount = 0
nonisolated(unsafe) var scalarExpectedPointer: UnsafePointer<UInt8>?
let scalarClassifier: TemplateIdentifierBorrowedScalarScan.Classifier = { bytes, count in
    precondition(bytes == scalarExpectedPointer && count == 2 && bytes.pointee == 0xC3)
    scalarCallbackCount += 1
    return 17
}
let scalarBytes: [UInt8] = [65, 0xC3, 0xA9]
scalarBytes.withUnsafeBufferPointer { bytes in
    let start = bytes.baseAddress!
    scalarExpectedPointer = start.advanced(by: 1)
    failPreparation(1)
    precondition(scalarScan.call(start, 0, 0, scalarClassifier) == 0)
    precondition(scalarScan.call(start, bytes.count, 0, scalarClassifier) == UInt.max)
    precondition(scalarCallbackCount == 0)
    failPreparation(0)
    precondition(scalarScan.call(start, bytes.count, 0, scalarClassifier) == 65 + 17 * 256)
    precondition(scalarScan.call(start, bytes.count, 1, scalarClassifier) == 17)
    precondition(scalarCallbackCount == 2)
    precondition(scalarScan.call(start, 1, 0, scalarClassifier) == 65)
    precondition(scalarCallbackCount == 2)
}
scalarExpectedPointer = nil
let eventScan = StringBodyBorrowedScalarEventScan(resolve: LeanParser.resolve)!
precondition(StringBodyBorrowedScalarEventScan(resolve: { _ in nil }) == nil)
typealias Event = [Int]
let eventEmitter: StringBodyBorrowedScalarEventScan.Emitter = { output, kind, start, end in
    output.assumingMemoryBound(to: [Event].self).pointee.append([kind, start, end])
}
var events: [Event] = []
scalarCallbackCount = 0
scalarBytes.withUnsafeBufferPointer { bytes in
    let start = bytes.baseAddress!
    scalarExpectedPointer = start.advanced(by: 1)
    withUnsafeMutablePointer(to: &events) { events in
        let output = UnsafeMutableRawPointer(events)
        failPreparation(1)
        precondition(eventScan.call(nil, 0, scalarClassifier, output, eventEmitter) == 0)
        precondition(events.pointee.isEmpty && scalarCallbackCount == 0)
        failPreparation(0)
        precondition(eventScan.call(nil, 0, scalarClassifier, output, eventEmitter) == 1)
        precondition(events.pointee == [[7, 0, 0]])
        events.pointee.removeAll()
        precondition(eventScan.call(start, bytes.count, scalarClassifier, output, eventEmitter) == 1)
        precondition(events.pointee == [[65, 0, 1], [17, 1, 3], [0, 3, 3]])
        precondition(scalarCallbackCount == 1)
    }
}
scalarExpectedPointer = nil
let failingEventBytes: [UInt8] = [255]
failingEventBytes.withUnsafeBufferPointer { bytes in
    events.removeAll()
    withUnsafeMutablePointer(to: &events) { events in
        for _ in 0..<128 {
            precondition(eventScan.call(bytes.baseAddress, 1, scalarClassifier, UnsafeMutableRawPointer(events), eventEmitter) == 0)
        }
    }
    precondition(events.isEmpty && scalarCallbackCount == 1)
}
let queryScan = NominalInvokeBorrowedQueryScan(resolve: LeanParser.resolve)!
precondition(NominalInvokeBorrowedQueryScan(resolve: { _ in nil }) == nil)
struct QueryState {
    var statuses: [UInt8]
    var visited: [UInt8] = []
}
var queryState = QueryState(statuses: [1, 2, 255])
let queryCallback: NominalInvokeBorrowedQueryScan.Query = { state, tier in
    let state = UnsafeMutableRawPointer(mutating: state).assumingMemoryBound(to: QueryState.self)
    state.pointee.visited.append(tier)
    return state.pointee.statuses[Int(tier)]
}
withUnsafeMutablePointer(to: &queryState) { state in
    failPreparation(1)
    precondition(queryScan.call(state, queryCallback) == UInt64.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(queryScan.call(state, queryCallback) == 1)
    precondition(state.pointee.visited == [0, 1])
    state.pointee = QueryState(statuses: [0, 1, 0])
    precondition(queryScan.call(state, queryCallback) == 3)
    precondition(state.pointee.visited == [0, 1, 2])
    for _ in 0..<128 {
        state.pointee = QueryState(statuses: [255, 2, 2])
        precondition(queryScan.call(state, queryCallback) == UInt64.max)
        precondition(state.pointee.visited == [0])
    }
}
let abstractQueryScan = AbstractActualMemberBorrowedQueryScan(resolve: LeanParser.resolve)!
struct AbstractQueryState {
    var count: UInt
    var visited: [[Int]] = []
}
var abstractState = AbstractQueryState(count: 17)
let abstractCallback: AbstractActualMemberBorrowedQueryScan.Query = { pointer, stage, expected, actual in
    let state = pointer.assumingMemoryBound(to: AbstractQueryState.self)
    state.pointee.visited.append([Int(stage), expected, actual])
    return state.pointee.count
}
withUnsafeMutablePointer(to: &abstractState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(abstractQueryScan.call(pointer, abstractCallback, 1, 1, 1, 1) == 0)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(abstractQueryScan.call(pointer, abstractCallback, 1, 1, 0, 1) == 1)
    precondition(state.pointee.visited.isEmpty)
    precondition(abstractQueryScan.call(pointer, abstractCallback, 1, 1, 1, 1) == 1)
    precondition(state.pointee.visited == [[1, 0, 0], [8, 17, 18]])
    for _ in 0..<128 {
        state.pointee = AbstractQueryState(count: 0)
        precondition(abstractQueryScan.call(pointer, abstractCallback, 1, 1, 1, 1) == 0)
        precondition(state.pointee.visited == [[1, 0, 0]])
    }
}
let lateinitQueryScan = LateinitBorrowedQueryScan(resolve: LeanParser.resolve)!
struct LateinitQueryState {
    var answer: UInt64
    var visited: [[UInt64]] = []
}
var lateinitState = LateinitQueryState(answer: UInt64.max)
let lateinitCallback: LateinitBorrowedQueryScan.Query = { pointer, kind, id in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: LateinitQueryState.self)
    state.pointee.visited.append([UInt64(kind), id])
    return kind == 0 ? state.pointee.answer : 2
}
withUnsafeMutablePointer(to: &lateinitState) { state in
    failPreparation(1)
    precondition(lateinitQueryScan.call(state, 1, UInt64.max, UInt64.max - 1, 4, lateinitCallback) == -1)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(lateinitQueryScan.call(state, 0, UInt64.max, UInt64.max - 1, 4, lateinitCallback) == 0)
    precondition(state.pointee.visited.isEmpty)
    precondition(lateinitQueryScan.call(state, 1, UInt64.max, UInt64.max - 1, 4, lateinitCallback) == 5)
    precondition(state.pointee.visited == [[0, UInt64.max], [5, UInt64.max - 1]])
    for _ in 0..<128 {
        state.pointee = LateinitQueryState(answer: 0)
        precondition(lateinitQueryScan.call(state, 1, 17, 19, 4, lateinitCallback) == -1)
        precondition(state.pointee.visited == [[0, 17]])
    }
}
let signatureQueryScan = ExpectActualSignatureBorrowedQueryScan(resolve: LeanParser.resolve)!
struct SignatureQueryState {
    var answer: UInt8
    var visited: [[Int]] = []
}
var signatureState = SignatureQueryState(answer: 255)
let signatureCallback: ExpectActualSignatureBorrowedQueryScan.Query = { pointer, stage, index in
    let state = pointer.assumingMemoryBound(to: SignatureQueryState.self)
    state.pointee.visited.append([Int(stage), index])
    return state.pointee.answer
}
withUnsafeMutablePointer(to: &signatureState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(signatureQueryScan.call(pointer, signatureCallback, 17, 17, 0) == UInt8.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(signatureQueryScan.call(pointer, signatureCallback, 17, 19, 0) == 0)
    precondition(state.pointee.visited == [[0, 17]])
    state.pointee.visited.removeAll()
    precondition(signatureQueryScan.call(pointer, signatureCallback, 19, 19, 1) == 1)
    precondition(state.pointee.visited == [[0, 19]])
    state.pointee.visited.removeAll()
    precondition(signatureQueryScan.call(pointer, signatureCallback, 19, 19, 0) == 1)
    precondition(state.pointee.visited == [[0, 19], [11, 19]])
    for _ in 0..<128 {
        state.pointee = SignatureQueryState(answer: 0)
        precondition(signatureQueryScan.call(pointer, signatureCallback, 0, 0, 0) == UInt8.max)
        precondition(state.pointee.visited == [[0, 0]])
    }
}
let contextQueryScan = JVMContextBorrowedQueryScan(resolve: LeanParser.resolve)!
struct ContextQueryState {
    var answers: [UInt8]
    var visited: [[Int]] = []
}
var contextQueryState = ContextQueryState(answers: [1, 255, 1])
let contextCallback: JVMContextBorrowedQueryScan.Query = { pointer, kind, index in
    let state = pointer.assumingMemoryBound(to: ContextQueryState.self)
    state.pointee.visited.append([Int(kind), index])
    return state.pointee.answers[Int(kind)]
}
withUnsafeMutablePointer(to: &contextQueryState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(contextQueryScan.call(pointer, contextCallback, 1, 3, 5) == UInt64.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(contextQueryScan.call(pointer, contextCallback, 1, 3, 5) == 1)
    precondition(state.pointee.visited == [[0, 0]])
    state.pointee = ContextQueryState(answers: [0, 0, 1])
    precondition(contextQueryScan.call(pointer, contextCallback, 1, 3, 5) == 1)
    precondition(state.pointee.visited == [[0, 0], [1, 3], [2, 5]])
    for _ in 0..<128 {
        state.pointee = ContextQueryState(answers: [1, 255, 1])
        precondition(contextQueryScan.call(pointer, contextCallback, 0, 3, 5) == UInt64.max)
        precondition(state.pointee.visited == [[1, 3]])
    }
}
let catchQueryScan = CatchTypeBorrowedQueryScan(resolve: LeanParser.resolve)!
let catchLookup: CatchTypeBorrowedQueryScan.Query = { state, operation, index in
    precondition(operation == 2 && index == Int.max)
    return state.load(as: UInt8.self)
}
withUnsafePointer(to: UInt8(2)) { state in
    failPreparation(1)
    precondition(catchQueryScan.call(state, catchLookup, 0, 1, 1) == UInt64.max)
    failPreparation(0)
    precondition(catchQueryScan.call(state, catchLookup, 0, 0, 1) == 0)
    precondition(catchQueryScan.call(state, catchLookup, 0, 1, 0) == 1)
    precondition(catchQueryScan.call(state, catchLookup, Int.max, 1, 1) == 2)
}
withUnsafePointer(to: UInt8.max) { state in
    precondition(catchQueryScan.call(state, catchLookup, Int.max, 1, 1) == UInt64.max)
}
let annotationSymbolScan = AnnotationSymbolBorrowedQueryScan(resolve: LeanParser.resolve)!
let annotationLookup: AnnotationSymbolBorrowedQueryScan.Query = { state, op, index, depth in
    state.assumingMemoryBound(to: [[Int]].self).pointee.append([Int(op), index, depth])
    return op == 3 ? UInt64(UInt32.max) : UInt64.max - 1
}
var annotationVisits: [[Int]] = []
withUnsafeMutablePointer(to: &annotationVisits) { state in
    failPreparation(1)
    precondition(annotationSymbolScan.call(state, annotationLookup, 1, 2, 3, 1, 1) == UInt64.max)
    failPreparation(0)
    precondition(annotationSymbolScan.call(state, annotationLookup, Int.max, 2, 3, 1, 0) == UInt64(UInt32.max))
    precondition(annotationSymbolScan.call(state, annotationLookup, 1, 2, 3, 0, 1) == UInt64.max - 1)
    precondition(annotationSymbolScan.call(state, annotationLookup, 1, 2, 3, 0, 0) == UInt64.max)
    precondition(state.pointee == [[3, 2, Int.max], [9, 3, 0]])
}
let identityQueryScan = MethodIdentityBorrowedQueryScan(resolve: LeanParser.resolve)!
struct IdentityQueryState {
    var answer: UInt64
    var visited: [[UInt64]] = []
}
var identityState = IdentityQueryState(answer: .max)
let identityCallback: MethodIdentityBorrowedQueryScan.Query = { pointer, field, id, peer, index in
    let state = pointer.assumingMemoryBound(to: IdentityQueryState.self)
    state.pointee.visited.append([UInt64(field), UInt64(id), UInt64(peer), UInt64(index)])
    return state.pointee.answer
}
withUnsafeMutablePointer(to: &identityState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(identityQueryScan.call(pointer, identityCallback, UInt32.max, 17, 1) == UInt8.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(identityQueryScan.call(pointer, identityCallback, 17, 17, 1) == 1)
    precondition(state.pointee.visited.isEmpty)
    precondition(identityQueryScan.call(pointer, identityCallback, UInt32.max, 17, 0) == 0)
    precondition(state.pointee.visited == [[1, UInt64(UInt32.max), 17, 0]])
    state.pointee.visited.removeAll()
    precondition(identityQueryScan.call(pointer, identityCallback, UInt32.max, 17, 1) == 1)
    precondition(state.pointee.visited == [[6, 17, UInt64(UInt32.max), 17]])
}
let classifierQueryScan = ClassifierLookupBorrowedQueryScan(resolve: LeanParser.resolve)!
struct ClassifierQueryState {
    var first: UInt8
    var visited: [UInt8] = []
}
var classifierState = ClassifierQueryState(first: 0)
let classifierCallback: ClassifierLookupBorrowedQueryScan.Query = { pointer, operation in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: ClassifierQueryState.self)
    state.pointee.visited.append(operation)
    return operation == 0 ? state.pointee.first : 254
}
withUnsafeMutablePointer(to: &classifierState) { state in
    failPreparation(1)
    precondition(classifierQueryScan.call(state, classifierCallback) == UInt64.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(classifierQueryScan.call(state, classifierCallback) == 254)
    precondition(state.pointee.visited == [0, 3])
    state.pointee = ClassifierQueryState(first: 128)
    precondition(classifierQueryScan.call(state, classifierCallback) == 128)
    precondition(state.pointee.visited == [0])
    for _ in 0..<128 {
        state.pointee = ClassifierQueryState(first: 255)
        precondition(classifierQueryScan.call(state, classifierCallback) == UInt64.max)
        precondition(state.pointee.visited == [0])
    }
}
let zipEventScan = ZipDirectoryBorrowedByteEventScan(resolve: LeanParser.resolve)!
let zipEmitter: ZipDirectoryBorrowedByteEventScan.Emitter = { pointer,a,b,c,d,method,crc,size in
    pointer.assumingMemoryBound(to: [[UInt64]].self).pointee.append([a,b,c,d,UInt64(method),UInt64(crc),UInt64(size)])
}
var zipRows: [[UInt64]] = []
var errorName: [UInt64] = [7,9]
withUnsafeMutablePointer(to: &zipRows) { rows in
    errorName.withUnsafeMutableBufferPointer { error in
        let pointer = UnsafeMutableRawPointer(rows)
        failPreparation(1)
        precondition(zipEventScan.call(nil,0,0,0,pointer,zipEmitter,error.baseAddress!) == UInt64.max)
        precondition(rows.pointee.isEmpty && Array(error) == [7,9])
        failPreparation(0)
        precondition(zipEventScan.call(nil,0,0,0,pointer,zipEmitter,error.baseAddress!) == 1)
        precondition(rows.pointee.isEmpty)
        [UInt8(17)].withUnsafeBufferPointer { bytes in
            precondition(zipEventScan.call(bytes.baseAddress,1,UInt64.max,UInt64.max-1,pointer,zipEmitter,error.baseAddress!) == 0)
        }
        precondition(rows.pointee == [[0,1,UInt64.max,UInt64.max-1,17,0xffffffff,0xfffffffe]])
        [UInt8(254)].withUnsafeBufferPointer { bytes in
            precondition(zipEventScan.call(bytes.baseAddress,1,UInt64.max,UInt64.max-1,pointer,zipEmitter,error.baseAddress!) == 6)
        }
        precondition(Array(error) == [UInt64.max,UInt64.max-1])
        [UInt8(255)].withUnsafeBufferPointer { bytes in
            for _ in 0..<128 {
                precondition(zipEventScan.call(bytes.baseAddress,1,0,0,pointer,zipEmitter,error.baseAddress!) == UInt64.max)
            }
        }
        precondition(rows.pointee.count == 1)
    }
}
let rawMethod = JVMRawBorrowedByteEventScan(resolve: LeanParser.resolve, kind: .method)!
let rawCode = JVMRawBorrowedByteEventScan(resolve: LeanParser.resolve, kind: .code)!
struct JVMRawScanState {
    var names: [UInt16] = []
    var rows: [[Int]] = []
}
var rawState = JVMRawScanState()
let rawMatchName: JVMRawBorrowedByteEventScan.MatchName = { state, name in
    state.assumingMemoryBound(to: JVMRawScanState.self).pointee.names.append(name)
    return name == UInt16.max ? 1 : 0
}
let rawEmitter: JVMRawBorrowedByteEventScan.Emitter = { state,a,b,c,d in
    state.assumingMemoryBound(to: JVMRawScanState.self).pointee.rows.append([a,b,c,d])
}
var rawWords = Array(repeating: -1, count: 6)
withUnsafeMutablePointer(to: &rawState) { state in
    let opaque = UnsafeMutableRawPointer(state)
    rawWords.withUnsafeMutableBufferPointer { words in
        failPreparation(1)
        precondition(rawMethod.call(nil,0,0,opaque,rawMatchName,rawEmitter,words.baseAddress!) == UInt64.max)
        precondition(state.pointee.rows.isEmpty && state.pointee.names.isEmpty && Array(words) == Array(repeating:-1,count:6))
        failPreparation(0)
        precondition(rawMethod.call(nil,0,0,opaque,rawMatchName,rawEmitter,words.baseAddress!) == 0)
        [UInt8(17), 23].withUnsafeBufferPointer { bytes in
            precondition(rawMethod.call(bytes.baseAddress,1,2,opaque,rawMatchName,rawEmitter,words.baseAddress!) == 1)
            precondition(rawCode.call(bytes.baseAddress,0,2,opaque,rawMatchName,rawEmitter,words.baseAddress!) == 1)
        }
        precondition(state.pointee.names == [UInt16.max] && state.pointee.rows == [[1,2,17,19],[1,2,3,4]])
        precondition(Array(words) == [23,-1,-1,-1,-1,2])
        [UInt8(254)].withUnsafeBufferPointer { bytes in
            precondition(rawCode.call(bytes.baseAddress,0,1,opaque,rawMatchName,rawEmitter,words.baseAddress!) == UInt64.max)
        }
        precondition(Array(words) == [23,-1,-1,-1,-1,2])
        [UInt8(255)].withUnsafeBufferPointer { bytes in
            precondition(rawCode.call(bytes.baseAddress,0,1,opaque,rawMatchName,rawEmitter,words.baseAddress!) == UInt64.max)
        }
        precondition(Array(words) == [0,-1,-1,-1,-1,2])
    }
}
let aliasTarget = ActualTypeAliasTargetBorrowedQueryScan(resolve: LeanParser.resolve)!
let aliasMember = ActualTypeAliasMemberBorrowedQueryScan(resolve: LeanParser.resolve)!
struct AliasQueryState {
    var answer: UInt64
    var visited: [[UInt64]] = []
}
var aliasState = AliasQueryState(answer: UInt64.max - 1)
let aliasCallback: ActualTypeAliasTargetBorrowedQueryScan.Query = { pointer,field,id in
    let state = pointer.assumingMemoryBound(to: AliasQueryState.self)
    state.pointee.visited.append([UInt64(field),UInt64(id)])
    return state.pointee.answer
}
withUnsafeMutablePointer(to: &aliasState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(aliasTarget.call(pointer,aliasCallback,UInt32.max,255) == UInt64.max)
    precondition(aliasMember.call(pointer,aliasCallback,UInt32.max,255,1,2) == UInt64.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(aliasTarget.call(pointer,aliasCallback,UInt32.max,255) == UInt64.max - 1)
    precondition(state.pointee.visited == [[255,UInt64(UInt32.max)]])
    state.pointee.visited.removeAll()
    precondition(aliasMember.call(pointer,aliasCallback,UInt32.max,255,1,2) == 1)
    precondition(state.pointee.visited == [[255,UInt64(UInt32.max)],[2,1]])
    for _ in 0..<128 {
        state.pointee = AliasQueryState(answer: 0)
        precondition(aliasTarget.call(pointer,aliasCallback,1,2) == UInt64.max)
        precondition(state.pointee.visited == [[2,1]])
    }
}
let componentScan = ComponentExtensionBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ComponentQueryState {
    var first: UInt64
    var count: Int
    var visited: [Int] = []
}
var componentState = ComponentQueryState(first: 0, count: 7)
let componentLoad: ComponentExtensionBorrowedMultiQueryScan.Query0 = { pointer in
    let state = pointer.assumingMemoryBound(to: ComponentQueryState.self)
    state.pointee.visited.append(-1)
    return state.pointee.count
}
let componentRead: ComponentExtensionBorrowedMultiQueryScan.Query1 = { pointer,index in
    let state = pointer.assumingMemoryBound(to: ComponentQueryState.self)
    state.pointee.visited.append(index)
    return index == 2 ? state.pointee.first : UInt64.max - 1
}
withUnsafeMutablePointer(to: &componentState) { state in
    let pointer = UnsafeMutableRawPointer(state)
    failPreparation(1)
    precondition(componentScan.call(pointer,2,componentLoad,componentRead) == UInt64.max)
    precondition(state.pointee.visited.isEmpty)
    failPreparation(0)
    precondition(componentScan.call(pointer,2,componentLoad,componentRead) == UInt64.max - 1)
    precondition(state.pointee.visited == [2,-1,7])
    state.pointee = ComponentQueryState(first: 1, count: 7)
    precondition(componentScan.call(pointer,2,componentLoad,componentRead) == 1)
    precondition(state.pointee.visited == [2])
    state.pointee = ComponentQueryState(first: 0, count: 0)
    precondition(componentScan.call(pointer,0,componentLoad,componentRead) == 0)
    precondition(state.pointee.visited == [-1])
    for _ in 0..<128 {
        state.pointee = ComponentQueryState(first: 255, count: 7)
        precondition(componentScan.call(pointer,2,componentLoad,componentRead) == UInt64.max)
        precondition(state.pointee.visited == [2])
    }
}
let constructorScan = KlibConstructorBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ConstructorQueryState {
    var arity: UInt64
    var trace: [[UInt64]] = []
}
var constructorState = ConstructorQueryState(arity: UInt64.max - 1)
let constructorArity: KlibConstructorBorrowedMultiQueryScan.Query0 = { pointer,candidate in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: ConstructorQueryState.self)
    state.pointee.trace.append([0,candidate])
    return state.pointee.arity
}
let constructorCompatibility: KlibConstructorBorrowedMultiQueryScan.Query1 = { pointer,candidate,argument in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: ConstructorQueryState.self)
    state.pointee.trace.append([1,candidate,argument])
    return 255
}
withUnsafeMutablePointer(to: &constructorState) { state in
    failPreparation(1)
    precondition(constructorScan.call(UInt64.max - 1,UInt64.max,state,constructorArity,constructorCompatibility) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(constructorScan.call(17,0,state,constructorArity,constructorCompatibility) == 0)
    precondition(state.pointee.trace.isEmpty)
    precondition(constructorScan.call(UInt64.max - 1,UInt64.max,state,constructorArity,constructorCompatibility) == 255)
    precondition(state.pointee.trace == [[0,UInt64.max],[1,UInt64.max,UInt64.max-1]])
    state.pointee.trace.removeAll()
    precondition(constructorScan.call(17,19,state,constructorArity,constructorCompatibility) == 0)
    precondition(state.pointee.trace == [[0,19]])
}
let shapeScan = FunctionCallableShapeBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ShapeState {
    var dispatch: UInt8 = 1
    var tag: UInt8 = 7
    var trace: [[UInt64]] = []
}
var shapeState = ShapeState()
let shapeDispatch: FunctionCallableShapeBorrowedMultiQueryScan.Query0 = { pointer in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: ShapeState.self)
    state.pointee.trace.append([0])
    return state.pointee.dispatch
}
let shapeProbe: FunctionCallableShapeBorrowedMultiQueryScan.Query1 = { pointer,index,explicit,first,second in
    let state = UnsafeMutableRawPointer(mutating: pointer).assumingMemoryBound(to: ShapeState.self)
    state.pointee.trace.append([1,index,UInt64(explicit)])
    precondition(first.pointee == 0 && second.pointee == 0)
    if state.pointee.tag == 7 { first.pointee = UInt64.max; second.pointee = 41 }
    return state.pointee.tag
}
withUnsafeMutablePointer(to: &shapeState) { state in
    failPreparation(1)
    precondition(shapeScan.call(state,shapeDispatch,shapeProbe,0,1,1,0,0,0,UInt64.max,UInt64.max,UInt64.max) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(shapeScan.call(state,shapeDispatch,shapeProbe,255,1,1,0,0,0,1,1,1) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    precondition(shapeScan.call(state,shapeDispatch,shapeProbe,0,1,1,0,0,0,UInt64.max,UInt64.max,UInt64.max) == 1)
    precondition(state.pointee.trace == [[0],[1,UInt64.max,1]])
    state.pointee = ShapeState(dispatch: 0)
    precondition(shapeScan.call(state,shapeDispatch,shapeProbe,0,0,1,0,0,0,0,0,1) == 0)
    precondition(state.pointee.trace == [[0]])
    state.pointee = ShapeState(tag: 1)
    precondition(shapeScan.call(state,shapeDispatch,shapeProbe,0,0,1,0,0,0,0,0,4) == 1)
    precondition(state.pointee.trace == [[0],[1,4,0]])
}
let annotationScopeScan = TypeAnnotationScopeBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct AnnotationScopeTrace {
    var reads: [[UInt64]] = []
    var writes: [[UInt32]] = []
}
var annotationScopeTrace = AnnotationScopeTrace()
let scopeQuery: TypeAnnotationScopeBorrowedMultiQueryScan.Query0 = { pointer, operation, index in
    pointer.assumingMemoryBound(to: AnnotationScopeTrace.self).pointee.reads.append([UInt64(operation), index])
    if operation == 0 { return index == 1 ? .max : 0x1_0000_0001 }
    return 0xffff_fffe_8000_0001
}
let scopeEmit: TypeAnnotationScopeBorrowedMultiQueryScan.Query1 = { pointer, name, symbol in
    pointer.assumingMemoryBound(to: AnnotationScopeTrace.self).pointee.writes.append([name, symbol])
}
withUnsafeMutablePointer(to: &annotationScopeTrace) { state in
    failPreparation(1)
    precondition(annotationScopeScan.call(state, scopeQuery, scopeEmit, 2) == .max)
    failPreparation(0)
    precondition(annotationScopeScan.call(state, scopeQuery, scopeEmit, 0) == .max)
    precondition(annotationScopeScan.call(state, scopeQuery, scopeEmit, 1) == .max)
    precondition(state.pointee.writes.isEmpty)
    precondition(annotationScopeScan.call(state, scopeQuery, scopeEmit, .max) == 0)
    precondition(state.pointee.reads == [[0, 1], [0, UInt64(UInt32.max)], [5, 0x1_0000_0001]])
    precondition(state.pointee.writes == [[0xffff_fffe, 0x8000_0001]])
}
let arrayScan = RuntimeArrayComponentBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ArrayState {
    var result: UInt64 = 17
    var trace: [[UInt64]] = []
}
var arrayState = ArrayState()
let arrayQuery: RuntimeArrayComponentBorrowedMultiQueryScan.Query0 = { pointer,op,id in
    let state = pointer.assumingMemoryBound(to: ArrayState.self)
    state.pointee.trace.append([0,UInt64(op),UInt64(id)])
    return state.pointee.result
}
let arrayEmit: RuntimeArrayComponentBorrowedMultiQueryScan.Query1 = { pointer,reified,id in
    pointer.assumingMemoryBound(to: ArrayState.self).pointee.trace.append([1,UInt64(reified),UInt64(id)])
}
withUnsafeMutablePointer(to: &arrayState) { state in
    failPreparation(1)
    precondition(arrayScan.call(state,UInt32.max,UInt32.max,1,arrayQuery,arrayEmit) == 0)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(arrayScan.call(state,0,UInt32.max,0,arrayQuery,arrayEmit) == 1)
    precondition(state.pointee.trace.isEmpty)
    precondition(arrayScan.call(state,UInt32.max,UInt32.max,1,arrayQuery,arrayEmit) == 1)
    precondition(state.pointee.trace == [[0,255,UInt64(UInt32.max)],[1,1,17],[1,0,UInt64(UInt32.max)]])
    state.pointee = ArrayState(result: UInt64.max)
    precondition(arrayScan.call(state,UInt32.max,0,0,arrayQuery,arrayEmit) == 0)
    precondition(state.pointee.trace == [[0,255,UInt64(UInt32.max)]])
}
let outerScan = ObjectLiteralOuterReceiversBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
withUnsafeMutablePointer(to: &arrayState) { state in
    state.pointee = ArrayState(result: UInt64(UInt32.max))
    failPreparation(1)
    precondition(outerScan.call(1,UInt64.max,state,arrayQuery,arrayEmit) == 0)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(outerScan.call(UInt64.max,UInt64.max,state,arrayQuery,arrayEmit) == 1)
    precondition(state.pointee.trace.isEmpty)
    precondition(outerScan.call(17,UInt64.max,state,arrayQuery,arrayEmit) == 1)
    precondition(state.pointee.trace == [[0,255,17],[1,2,UInt64(UInt32.max)],[1,1,UInt64(UInt32.max)]])
    state.pointee = ArrayState(result: UInt64.max)
    precondition(outerScan.call(17,0,state,arrayQuery,arrayEmit) == 0)
    precondition(state.pointee.trace == [[0,255,17]])
}
let containScan = NestedCallTypeContainsBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ContainState { var node: UInt64 = 1; var child: UInt64 = 2; var trace: [[UInt64]] = [] }
var containState = ContainState()
let containNode: NestedCallTypeContainsBorrowedMultiQueryScan.Query0 = { pointer,type in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to: ContainState.self)
    state.pointee.trace.append([0,UInt64(type)])
    return state.pointee.node
}
let containChild: NestedCallTypeContainsBorrowedMultiQueryScan.Query1 = { pointer,type,index in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to: ContainState.self)
    state.pointee.trace.append([1,UInt64(type),UInt64(bitPattern:Int64(index))])
    return state.pointee.child
}
withUnsafeMutablePointer(to: &containState) { state in
    failPreparation(1)
    precondition(containScan.call(state,UInt32.max,1,UInt64.max,containNode,containChild) == UInt8.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(containScan.call(state,UInt32.max,1,0,containNode,containChild) == 0)
    precondition(state.pointee.trace.isEmpty)
    precondition(containScan.call(state,UInt32.max,1,UInt64.max,containNode,containChild) == 1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
    state.pointee = ContainState()
    precondition(containScan.call(state,UInt32.max,2,UInt64.max,containNode,containChild) == 2)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)],[1,UInt64(UInt32.max),UInt64.max]])
    state.pointee = ContainState(child:UInt64.max)
    precondition(containScan.call(state,0,2,1,containNode,containChild) == 0)
    precondition(state.pointee.trace == [[0,0],[1,0,1]])
}
let variableScan = TypeVariableSearchBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct VariableState { var node: UInt64 = 1; var child: UInt32 = UInt32.max; var trace: [[UInt64]] = [] }
var variableState = VariableState()
let variableNode: TypeVariableSearchBorrowedMultiQueryScan.Query0 = { pointer,id in
    let state = pointer.assumingMemoryBound(to: VariableState.self)
    state.pointee.trace.append([0,UInt64(id)])
    return state.pointee.node
}
let variableChild: TypeVariableSearchBorrowedMultiQueryScan.Query1 = { pointer,index in
    let state = pointer.assumingMemoryBound(to: VariableState.self)
    state.pointee.trace.append([1,UInt64(bitPattern:Int64(index))])
    return state.pointee.child
}
withUnsafeMutablePointer(to: &variableState) { state in
    failPreparation(1)
    precondition(variableScan.call(UInt32.max,state,variableNode,variableChild) == -1)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(variableScan.call(0,state,variableNode,variableChild) == 0)
    precondition(state.pointee.trace.isEmpty)
    precondition(variableScan.call(UInt32.max,state,variableNode,variableChild) == 1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
    state.pointee = VariableState(node:UInt64.max-1)
    precondition(variableScan.call(UInt32.max,state,variableNode,variableChild) == 1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)],[1,UInt64.max-1]])
    state.pointee = VariableState(node:UInt64.max)
    precondition(variableScan.call(UInt32.max,state,variableNode,variableChild) == -1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
}
let expectedScan = NestedCallExpectedTypeBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ExpectedState { var shape: UInt64 = UInt64.max-1; var linked = true; var trace: [[UInt64]] = [] }
var expectedState = ExpectedState()
let expectedShape: NestedCallExpectedTypeBorrowedMultiQueryScan.Query0 = { pointer,id in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to:ExpectedState.self)
    state.pointee.trace.append([0,UInt64(id)])
    return state.pointee.shape
}
let expectedArg: NestedCallExpectedTypeBorrowedMultiQueryScan.Query1 = { pointer,id,index in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to:ExpectedState.self)
    state.pointee.trace.append([1,UInt64(id),UInt64(bitPattern:Int64(index))])
    return UInt64.max-2
}
let expectedMap: NestedCallExpectedTypeBorrowedMultiQueryScan.Query2 = { pointer in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to:ExpectedState.self)
    state.pointee.trace.append([2])
    return state.pointee.linked ? 1 : 0
}
let expectedEmit: NestedCallExpectedTypeBorrowedMultiQueryScan.Query3 = { pointer,id in
    pointer.assumingMemoryBound(to:ExpectedState.self).pointee.trace.append([3,UInt64(id)])
}
withUnsafeMutablePointer(to:&expectedState) { state in
    failPreparation(1)
    precondition(expectedScan.call(1,UInt32.max,UInt32.max,state,expectedShape,expectedArg,expectedMap,expectedEmit) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(expectedScan.call(255,UInt32.max,UInt32.max,state,expectedShape,expectedArg,expectedMap,expectedEmit) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    precondition(expectedScan.call(0,UInt32.max,0,state,expectedShape,expectedArg,expectedMap,expectedEmit) == UInt64.max-1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
    state.pointee = ExpectedState(linked:false)
    precondition(expectedScan.call(1,UInt32.max,0,state,expectedShape,expectedArg,expectedMap,expectedEmit) == 0)
    precondition(state.pointee.trace == [[2]])
    state.pointee = ExpectedState()
    precondition(expectedScan.call(1,UInt32.max,0,state,expectedShape,expectedArg,expectedMap,expectedEmit) == UInt64.max-2)
    precondition(state.pointee.trace == [[2],[0,UInt64(UInt32.max)],[1,0,UInt64.max-1],[3,UInt64(UInt32.max)-2]])
}
let annotationScan = AnnotationConstantBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct AnnotationState { var node: UInt64 = 1; var trace: [[UInt64]] = [] }
var annotationState = AnnotationState()
let annotationNode: AnnotationConstantBorrowedMultiQueryScan.Query0 = { pointer,id in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to:AnnotationState.self)
    state.pointee.trace.append([0,UInt64(id)])
    return state.pointee.node
}
let annotationArgument: AnnotationConstantBorrowedMultiQueryScan.Query1 = { pointer,id,index in
    let state = UnsafeMutableRawPointer(mutating:pointer).assumingMemoryBound(to:AnnotationState.self)
    state.pointee.trace.append([1,UInt64(id),UInt64(bitPattern:Int64(index))])
    return UInt32.max
}
withUnsafeMutablePointer(to:&annotationState) { state in
    failPreparation(1)
    precondition(annotationScan.call(UInt32.max,state,annotationNode,annotationArgument) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(annotationScan.call(0,state,annotationNode,annotationArgument) == 0)
    precondition(state.pointee.trace.isEmpty)
    precondition(annotationScan.call(UInt32.max,state,annotationNode,annotationArgument) == 1)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
    state.pointee = AnnotationState(node:UInt64.max-1)
    precondition(annotationScan.call(UInt32.max,state,annotationNode,annotationArgument) == UInt64(UInt32.max))
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)],[1,UInt64(UInt32.max),UInt64.max-1]])
    state.pointee = AnnotationState(node:UInt64.max)
    precondition(annotationScan.call(UInt32.max,state,annotationNode,annotationArgument) == UInt64.max)
    precondition(state.pointee.trace == [[0,UInt64(UInt32.max)]])
}
let metadataScan = JVMMetadataIndexedTypesBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct MetadataState { var header: UInt64 = 1; var finish: UInt8 = 1; var trace: [[UInt64]] = [] }
var metadataState = MetadataState()
let metadataLoad: JVMMetadataIndexedTypesBorrowedMultiQueryScan.Query0 = { pointer,id in
    let state = pointer.assumingMemoryBound(to:MetadataState.self)
    state.pointee.trace.append([0,id]); return state.pointee.header
}
let metadataChild: JVMMetadataIndexedTypesBorrowedMultiQueryScan.Query1 = { pointer,index in
    pointer.assumingMemoryBound(to:MetadataState.self).pointee.trace.append([1,UInt64(bitPattern:Int64(index))])
    return UInt64.max
}
let metadataFinish: JVMMetadataIndexedTypesBorrowedMultiQueryScan.Query2 = { pointer,id,nullable in
    let state = pointer.assumingMemoryBound(to:MetadataState.self)
    state.pointee.trace.append([2,id,UInt64(nullable)])
    return state.pointee.finish
}
withUnsafeMutablePointer(to:&metadataState) { state in
    failPreparation(1)
    precondition(metadataScan.call(UInt64.max,-1,-1,state,metadataLoad,metadataChild,metadataFinish) == 0)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(metadataScan.call(UInt64.max,0,-1,state,metadataLoad,metadataChild,metadataFinish) == 0)
    precondition(state.pointee.trace.isEmpty)
    precondition(metadataScan.call(UInt64.max,-1,-1,state,metadataLoad,metadataChild,metadataFinish) == 1)
    precondition(state.pointee.trace == [[0,UInt64.max],[1,UInt64.max],[2,UInt64.max,1]])
    state.pointee = MetadataState(finish:0)
    precondition(metadataScan.call(UInt64.max,-1,-1,state,metadataLoad,metadataChild,metadataFinish) == 0)
    precondition(state.pointee.trace == [[0,UInt64.max],[1,UInt64.max],[2,UInt64.max,1]])
    state.pointee = MetadataState(header:UInt64.max)
    precondition(metadataScan.call(UInt64.max,-1,-1,state,metadataLoad,metadataChild,metadataFinish) == 0)
    precondition(state.pointee.trace == [[0,UInt64.max]])
}
let checkedScan = JavaCheckedListBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
var checkedTrace = [UInt64]()
let checkedQuery: JavaCheckedListBorrowedMultiQueryScan.Query1 = { pointer,index in
    pointer.assumingMemoryBound(to:[UInt64].self).pointee.append(UInt64(bitPattern:Int64(index)))
    return UInt64.max-1
}
withUnsafeMutablePointer(to:&checkedTrace) { state in
    [UInt64.max-1].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(checkedScan.call(words.baseAddress!,words.count,state,checkedQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
        failPreparation(0)
        precondition(checkedScan.call(words.baseAddress!,0,state,checkedQuery) == 0)
        precondition(state.pointee.isEmpty)
        precondition(checkedScan.call(words.baseAddress!,words.count,state,checkedQuery) == UInt64.max-1)
        precondition(state.pointee == [UInt64.max-1])
    }
    [UInt64.max].withUnsafeBufferPointer { words in
        state.pointee.removeAll()
        precondition(checkedScan.call(words.baseAddress!,words.count,state,checkedQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
    }
}
let samScan = EffectiveSAMBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
var samTrace = [UInt64]()
let samQuery: EffectiveSAMBorrowedMultiQueryScan.Query1 = { pointer,kind,first,second in
    pointer.assumingMemoryBound(to:[UInt64].self).pointee += [UInt64(kind),first,second]
    return UInt64.max-2
}
withUnsafeMutablePointer(to:&samTrace) { state in
    precondition(samScan.call(nil,0,0,state,samQuery) == 0)
    precondition(state.pointee.isEmpty)
    [UInt64.max-1].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(samScan.call(words.baseAddress,1,-1,state,samQuery) == UInt64.max)
        failPreparation(0)
        precondition(samScan.call(words.baseAddress,1,0,state,samQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
        precondition(samScan.call(words.baseAddress,1,-1,state,samQuery) == UInt64.max-2)
        precondition(state.pointee == [255,UInt64.max-1,UInt64.max])
    }
    [UInt64.max].withUnsafeBufferPointer { words in
        state.pointee.removeAll()
        precondition(samScan.call(words.baseAddress,1,1,state,samQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
    }
}
let importedScan = ImportedObjectDispatchBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
var importedTrace = [UInt64]()
let importedQuery: ImportedObjectDispatchBorrowedMultiQueryScan.Query1 = { pointer,kind,first,second in
    pointer.assumingMemoryBound(to:[UInt64].self).pointee += [UInt64(kind),first,second]
    return 1
}
withUnsafeMutablePointer(to:&importedTrace) { state in
    precondition(importedScan.call(nil,0,0,0,state,importedQuery) == 1)
    precondition(importedScan.call(nil,0,-1,1,state,importedQuery) == UInt64.max)
    precondition(importedScan.call(nil,0,1,-1,state,importedQuery) == UInt64.max)
    precondition(importedScan.call(nil,1,0,1,state,importedQuery) == UInt64.max)
    precondition(state.pointee.isEmpty)
    [0,1,2,UInt64.max-1].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(importedScan.call(words.baseAddress,1,1,1,state,importedQuery) == UInt64.max)
        failPreparation(0)
        precondition(importedScan.call(words.baseAddress,0,1,1,state,importedQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
        precondition(importedScan.call(words.baseAddress,UInt64.max,1,1,state,importedQuery) == 1)
        precondition(state.pointee == [11,UInt64.max,UInt64.max-1])
    }
    [0,1,2,UInt64.max].withUnsafeBufferPointer { words in
        state.pointee.removeAll()
        precondition(importedScan.call(words.baseAddress,1,1,1,state,importedQuery) == UInt64.max)
        precondition(state.pointee.isEmpty)
    }
}
let inlineScan = InlineMetadataDependenciesBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct InlineState { var length: Int; var trace: [UInt64] = [] }
let inlineLoad: InlineMetadataDependenciesBorrowedMultiQueryScan.Query1 = { pointer,node in
    let state = pointer.assumingMemoryBound(to:InlineState.self)
    state.pointee.trace += [0,node]
    return state.pointee.length
}
let inlineEdge: InlineMetadataDependenciesBorrowedMultiQueryScan.Query2 = { pointer,index in
    pointer.assumingMemoryBound(to:InlineState.self).pointee.trace += [1,UInt64(bitPattern:Int64(index))]
    return UInt64.max-1
}
let inlineEmit: InlineMetadataDependenciesBorrowedMultiQueryScan.Query3 = { pointer,symbol in
    pointer.assumingMemoryBound(to:InlineState.self).pointee.trace += [2,UInt64(symbol)]
}
var inlineState = InlineState(length:0)
withUnsafeMutablePointer(to:&inlineState) { state in
    [UInt64.max-1].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(inlineScan.call(words.baseAddress!,1,state,inlineLoad,inlineEdge,inlineEmit) == 0)
        failPreparation(0)
        precondition(inlineScan.call(words.baseAddress!,0,state,inlineLoad,inlineEdge,inlineEmit) == 1)
        precondition(state.pointee.trace.isEmpty)
        precondition(inlineScan.call(words.baseAddress!,1,state,inlineLoad,inlineEdge,inlineEmit) == 0)
        precondition(state.pointee.trace == [0,UInt64.max-1])
        state.pointee = InlineState(length:-1)
        precondition(inlineScan.call(words.baseAddress!,1,state,inlineLoad,inlineEdge,inlineEmit) == 1)
        precondition(state.pointee.trace == [0,UInt64.max-1,1,UInt64.max-1,2,UInt64(UInt32.max-1)])
    }
    [UInt64.max].withUnsafeBufferPointer { words in
        state.pointee.trace.removeAll()
        precondition(inlineScan.call(words.baseAddress!,1,state,inlineLoad,inlineEdge,inlineEmit) == 0)
        precondition(state.pointee.trace.isEmpty)
    }
}
let layoutScan = NominalLayoutOrderBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct LayoutState { var length: Int; var trace: [UInt64] = [] }
let layoutLoad: NominalLayoutOrderBorrowedMultiQueryScan.Query1 = { pointer,node in
    let state = pointer.assumingMemoryBound(to:LayoutState.self)
    state.pointee.trace += [0,UInt64(node)]
    return state.pointee.length
}
let layoutRead: NominalLayoutOrderBorrowedMultiQueryScan.Query2 = { pointer,index in
    pointer.assumingMemoryBound(to:LayoutState.self).pointee.trace += [1,UInt64(bitPattern:Int64(index))]
    return UInt32.max-1
}
let layoutEmit: NominalLayoutOrderBorrowedMultiQueryScan.Query3 = { pointer,kind,node in
    pointer.assumingMemoryBound(to:LayoutState.self).pointee.trace += [2,UInt64(kind),UInt64(node)]
}
var layoutState = LayoutState(length:0)
withUnsafeMutablePointer(to:&layoutState) { state in
    [UInt32.max-1,17].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(layoutScan.call(words.baseAddress!,2,1,0,state,layoutLoad,layoutRead,layoutEmit) == 0)
        failPreparation(0)
        precondition(layoutScan.call(words.baseAddress!,0,1,0,state,layoutLoad,layoutRead,layoutEmit) == 1)
        precondition(state.pointee.trace.isEmpty)
        precondition(layoutScan.call(words.baseAddress!,2,1,0,state,layoutLoad,layoutRead,layoutEmit) == 0)
        precondition(state.pointee.trace == [0,UInt64(UInt32.max-1)])
        state.pointee = LayoutState(length:-1)
        precondition(layoutScan.call(words.baseAddress!,2,UInt64.max,UInt64.max,state,layoutLoad,layoutRead,layoutEmit) == 1)
        precondition(state.pointee.trace == [0,UInt64(UInt32.max-1),1,UInt64.max-1,2,255,UInt64(UInt32.max-2)])
    }
    [UInt32.max].withUnsafeBufferPointer { words in
        state.pointee.trace.removeAll()
        precondition(layoutScan.call(words.baseAddress!,1,1,0,state,layoutLoad,layoutRead,layoutEmit) == 0)
        precondition(state.pointee.trace.isEmpty)
    }
}
let callableReferenceScan = CallableReferenceTargetBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
final class CallableReferenceState {
    var mode: UInt8 = 0
    var allow = false
    var trace: [UInt64] = []
}
let callableReferenceState = CallableReferenceState()
let callableReferencePointer = UnsafeRawPointer(Unmanaged.passUnretained(callableReferenceState).toOpaque())
let callableReferenceContext: CallableReferenceTargetBorrowedMultiQueryScan.Query1 = { pointer in
    let state = Unmanaged<CallableReferenceState>.fromOpaque(pointer).takeUnretainedValue()
    state.trace.append(0)
    return state.mode
}
let callableReferenceBinding: CallableReferenceTargetBorrowedMultiQueryScan.Query2 = { pointer,kind,candidate in
    Unmanaged<CallableReferenceState>.fromOpaque(pointer).takeUnretainedValue().trace += [1,UInt64(kind),UInt64(candidate)]
    return 255
}
let callableReferenceAllows: CallableReferenceTargetBorrowedMultiQueryScan.Query3 = { pointer,candidate in
    let state = Unmanaged<CallableReferenceState>.fromOpaque(pointer).takeUnretainedValue()
    state.trace += [2,UInt64(candidate)]
    return state.allow ? 1 : 0
}
precondition(callableReferenceScan.call(nil,0,callableReferencePointer,callableReferenceContext,callableReferenceBinding,callableReferenceAllows) == 0)
precondition(callableReferenceState.trace.isEmpty)
[UInt32.max-1,17].withUnsafeBufferPointer { words in
    failPreparation(1)
    precondition(callableReferenceScan.call(words.baseAddress,2,callableReferencePointer,callableReferenceContext,callableReferenceBinding,callableReferenceAllows) == UInt64.max)
    failPreparation(0)
    precondition(callableReferenceScan.call(words.baseAddress,2,callableReferencePointer,callableReferenceContext,callableReferenceBinding,callableReferenceAllows) == UInt64.max)
    precondition(callableReferenceState.trace == [0])
    callableReferenceState.mode = 254
    for allow in [false,true] {
        callableReferenceState.trace.removeAll()
        callableReferenceState.allow = allow
        precondition(callableReferenceScan.call(words.baseAddress,2,callableReferencePointer,callableReferenceContext,callableReferenceBinding,callableReferenceAllows) == (allow ? UInt64(UInt32.max-1)+255 : 0))
        precondition(callableReferenceState.trace == [0,1,254,UInt64(UInt32.max-1),2,UInt64(UInt32.max-1)])
    }
}
[UInt32.max].withUnsafeBufferPointer { words in
    callableReferenceState.trace.removeAll()
    precondition(callableReferenceScan.call(words.baseAddress,1,callableReferencePointer,callableReferenceContext,callableReferenceBinding,callableReferenceAllows) == UInt64.max)
    precondition(callableReferenceState.trace.isEmpty)
}
let localOperatorScan = LocalOperatorExtensionBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
final class LocalOperatorState { var trace: [UInt64] = [] }
let localOperatorState = LocalOperatorState()
let localOperatorPointer = UnsafeRawPointer(Unmanaged.passUnretained(localOperatorState).toOpaque())
let localOperatorQuery: LocalOperatorExtensionBorrowedMultiQueryScan.Query0 = { pointer,candidate,fact in
    Unmanaged<LocalOperatorState>.fromOpaque(pointer).takeUnretainedValue().trace += [UInt64(bitPattern:Int64(candidate)),UInt64(bitPattern:Int64(fact))]
    return UInt8.max
}
precondition(localOperatorScan.call(0,0,0,localOperatorPointer,localOperatorQuery,nil,0) == 0)
precondition(localOperatorScan.call(0,0,0,localOperatorPointer,localOperatorQuery,nil,1) == UInt64.max)
precondition(localOperatorState.trace.isEmpty)
var localOutput = [UInt64](repeating:17,count:4)
localOutput.withUnsafeMutableBufferPointer { words in
    failPreparation(1)
    precondition(localOperatorScan.call(1,255,-1,localOperatorPointer,localOperatorQuery,words.baseAddress,2) == UInt64.max)
    failPreparation(0)
    precondition(localOperatorScan.call(3,255,-1,localOperatorPointer,localOperatorQuery,words.baseAddress,2) == UInt64.max)
    precondition(localOperatorState.trace.isEmpty)
    precondition(Array(words) == [17,17,17,17])
    precondition(localOperatorScan.call(1,255,-1,localOperatorPointer,localOperatorQuery,words.baseAddress,1) == UInt64.max)
    precondition(Array(words) == [UInt64.max,17,17,17])
    precondition(localOperatorScan.call(2,255,-1,localOperatorPointer,localOperatorQuery,words.baseAddress,2) == UInt64.max)
    precondition(Array(words) == [UInt64.max,255,17,17])
    precondition(localOperatorScan.call(1,255,-1,localOperatorPointer,localOperatorQuery,words.baseAddress,4) == 2)
    precondition(Array(words) == [UInt64.max,255,17,17])
    precondition(localOperatorState.trace == [UInt64.max,255,UInt64.max,255,UInt64.max,255])
}
let suiteHookScan = TestSuiteHooksBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
final class SuiteHookState { var trace: [UInt64] = []; var less = false }
let suiteHookState = SuiteHookState()
let suiteHookPointer = UnsafeRawPointer(Unmanaged.passUnretained(suiteHookState).toOpaque())
let suiteHookLT: TestSuiteHooksBorrowedMultiQueryScan.Query1 = { pointer,lhs,rhs in
    let state = Unmanaged<SuiteHookState>.fromOpaque(pointer).takeUnretainedValue()
    state.trace += [UInt64(bitPattern:Int64(lhs)),UInt64(bitPattern:Int64(rhs))]
    return state.less ? 1 : 0
}
var suiteHookOutput = [UInt64](repeating:17,count:4)
suiteHookOutput.withUnsafeMutableBufferPointer { output in
    [UInt8(253),252].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(suiteHookScan.call(words.baseAddress!,2,1,suiteHookPointer,suiteHookLT,output.baseAddress!,2) == UInt64.max)
        failPreparation(0)
        precondition(suiteHookScan.call(words.baseAddress!,0,1,suiteHookPointer,suiteHookLT,output.baseAddress!,1) == 1)
        precondition(Array(output) == [0,17,17,17] && suiteHookState.trace.isEmpty)
        precondition(suiteHookScan.call(words.baseAddress!,2,1,suiteHookPointer,suiteHookLT,output.baseAddress!,1) == UInt64.max)
        precondition(Array(output) == [252,17,17,17])
        precondition(suiteHookScan.call(words.baseAddress!,2,0,suiteHookPointer,suiteHookLT,output.baseAddress!,2) == UInt64.max)
        precondition(Array(output) == [252,252,17,17])
        suiteHookState.less = true
        precondition(suiteHookScan.call(words.baseAddress!,2,1,suiteHookPointer,suiteHookLT,output.baseAddress!,4) == 2)
        precondition(Array(output) == [253,252,17,17])
        precondition(suiteHookState.trace == [2,1,2,1,2,1])
    }
    [UInt8(255),254].withUnsafeBufferPointer { words in
        suiteHookState.trace.removeAll()
        precondition(suiteHookScan.call(words.baseAddress!,2,1,suiteHookPointer,suiteHookLT,output.baseAddress!,2) == UInt64.max)
        precondition(suiteHookState.trace.isEmpty)
        precondition(Array(output) == [253,252,17,17])
    }
    [UInt8(254)].withUnsafeBufferPointer { words in
        precondition(suiteHookScan.call(words.baseAddress!,1,1,suiteHookPointer,suiteHookLT,output.baseAddress!,2) == UInt64.max)
        precondition(Array(output) == [253,252,17,17])
    }
}
let klibPublicScan = KlibPublicSignatureBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct KlibPublicState { var tag: UInt8 = 0; var write = false; var allow = true; var trace: [UInt64] = [] }
let klibPublicRead: KlibPublicSignatureBorrowedMultiQueryScan.Query0 = { pointer,frame,index,first,second in
    let state = pointer.assumingMemoryBound(to:KlibPublicState.self)
    precondition(first.pointee == 0 && second.pointee == 0)
    state.pointee.trace += [frame,index]
    if state.pointee.write { first.pointee = UInt64.max; second.pointee = UInt64.max-1 }
    return state.pointee.tag
}
let klibPublicAssemble: KlibPublicSignatureBorrowedMultiQueryScan.Query1 = { pointer,frame in
    let state = pointer.assumingMemoryBound(to:KlibPublicState.self)
    state.pointee.trace += [frame]
    return state.pointee.allow ? 1 : 0
}
var klibPublicState = KlibPublicState()
withUnsafeMutablePointer(to:&klibPublicState) { state in
    failPreparation(1)
    precondition(klibPublicScan.call(state,klibPublicRead,klibPublicAssemble,UInt64.max) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    failPreparation(0)
    precondition(klibPublicScan.call(state,klibPublicRead,klibPublicAssemble,9) == 0)
    precondition(state.pointee.trace == [UInt64.max,9,0])
    state.pointee = KlibPublicState(tag:254,write:true)
    precondition(klibPublicScan.call(state,klibPublicRead,klibPublicAssemble,UInt64.max-2) == UInt64.max-1)
    precondition(state.pointee.trace == [UInt64.max,UInt64.max-2,UInt64.max])
    state.pointee = KlibPublicState(tag:254,write:true,allow:false)
    precondition(klibPublicScan.call(state,klibPublicRead,klibPublicAssemble,7) == 0)
    precondition(state.pointee.trace == [UInt64.max,7,UInt64.max])
    state.pointee = KlibPublicState(tag:255,write:true)
    precondition(klibPublicScan.call(state,klibPublicRead,klibPublicAssemble,8) == UInt64.max)
    precondition(state.pointee.trace == [UInt64.max,8])
}
let klibCallable = KlibCallableSignatureBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct KlibCallableState { var bytes:[UInt8] = []; var trace:[UInt64] = [] }
let klibResolve: KlibCallableSignatureBorrowedMultiQueryScan.Query1 = { p,index,slot,write in
    let state = p!.assumingMemoryBound(to:KlibCallableState.self)
    state.pointee.trace.append(index)
    switch index {
    case 0: return
    case 1: write(slot,nil,0)
    case 2: write(slot,nil,2)
    case 3:
        [UInt8(1)].withUnsafeBufferPointer { write(slot,$0.baseAddress,$0.count) }
        Array("日本語😀\0".utf8).withUnsafeBufferPointer { write(slot,$0.baseAddress,$0.count) }
    default:
        [UInt8(65)].withUnsafeBufferPointer { write(slot,$0.baseAddress,$0.count) }
    }
}
let klibWrite: KlibCallableSignatureBorrowedMultiQueryScan.WriteText = { p,bytes,count in
    p!.assumingMemoryBound(to:KlibCallableState.self).pointee.bytes=Array(UnsafeBufferPointer(start:bytes,count:count))
}
var klibState=KlibCallableState()
withUnsafeMutablePointer(to:&klibState) { state in
    precondition(klibCallable.call(nil,0,0,0,state,klibResolve,klibWrite) == -1)
    for index in 0...4 {
        [UInt64(index),0,1,2,3].withUnsafeBufferPointer { words in
            state.pointee=KlibCallableState()
            failPreparation(1)
            precondition(klibCallable.call(words.baseAddress,words.count,0,1,state,klibResolve,klibWrite) == -1)
            failPreparation(0)
            precondition(klibCallable.call(words.baseAddress,4,0,1,state,klibResolve,klibWrite) == -1)
            precondition(klibCallable.call(words.baseAddress,words.count,8,1,state,klibResolve,klibWrite) == -1)
            precondition(state.pointee.trace.isEmpty)
            let status=klibCallable.call(words.baseAddress,words.count,0,1,state,klibResolve,klibWrite)
            precondition(status == (index == 0 ? 0 : index == 2 ? -1 : 1))
            precondition(state.pointee.trace == [UInt64(index)])
            let expected = index == 1 ? ":1:1" : index == 3 ? "日本語😀\0:1:1" : index == 4 ? "A:1:1" : ""
            precondition(state.pointee.bytes == Array(expected.utf8))
            state.pointee=KlibCallableState()
            precondition(klibCallable.call(words.baseAddress,words.count,6,1,state,klibResolve,klibWrite) == -1)
            precondition(state.pointee.trace.isEmpty && state.pointee.bytes.isEmpty)
            if index == 3 {
                precondition(klibCallable.call(words.baseAddress,words.count,7,1,state,klibResolve,klibWrite) == -1)
                precondition(state.pointee.bytes.isEmpty)
            }
        }
    }
}
let importedMethod = ImportedMethodBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ImportedMethodState { let bytes:UnsafeMutablePointer<UInt8>; var trace:[UInt64] = []; var bad:Bool = false }
let importedRead: ImportedMethodBorrowedMultiQueryScan.Query1 = { p,source,index,count in
    let state=p.assumingMemoryBound(to:ImportedMethodState.self)
    precondition(count.pointee == 0)
    state.pointee.trace += [0,UInt64(source),UInt64(bitPattern:Int64(index))]
    count.pointee=2
    return state.pointee.bad ? nil : UnsafeRawPointer(state.pointee.bytes)
}
let importedLoad: ImportedMethodBorrowedMultiQueryScan.Query2 = { p,index in
    let state=p.assumingMemoryBound(to:ImportedMethodState.self)
    state.pointee.trace += [1,UInt64(index)]
    state.pointee.bytes[0]=1
    return UInt64.max
}
let importedBytes=UnsafeMutablePointer<UInt8>.allocate(capacity:2)
importedBytes.initialize(repeating:0,count:2)
defer {importedBytes.deinitialize(count:2);importedBytes.deallocate()}
var importedState=ImportedMethodState(bytes:importedBytes)
withUnsafeMutablePointer(to:&importedState) { state in
    failPreparation(1)
    precondition(importedMethod.call(nil,0,0,0,state,importedRead,importedLoad) == UInt64.max)
    failPreparation(0)
    precondition(importedMethod.call(nil,0,0,0,state,importedRead,importedLoad) == 0)
    precondition(importedMethod.call(nil,-1,0,0,state,importedRead,importedLoad) == UInt64.max)
    precondition(state.pointee.trace.isEmpty)
    [UInt64.max-1,0,0,0,0].withUnsafeBufferPointer { words in
        for flag in [UInt8(0),1] {
            importedBytes[0]=255
            state.pointee.trace=[]
            precondition(importedMethod.call(words.baseAddress,1,UInt64.max,flag,state,importedRead,importedLoad) == (flag == 0 ? UInt64.max-1 : UInt64.max))
            precondition(state.pointee.trace == [0,0,0,1,1,0,1,UInt64.max])
        }
        state.pointee.bad=true
        precondition(importedMethod.call(words.baseAddress,1,0,0,state,importedRead,importedLoad) == UInt64.max)
    }
}
let annotationValue = JVMAnnotationValueBorrowedByteQuery(resolve: LeanParser.resolve)!
let annotationConstant = JVMAnnotationConstantBorrowedByteQuery(resolve: LeanParser.resolve)!
let annotationEmit: JVMAnnotationValueBorrowedByteQuery.Emit = { p,word in
    p.assumingMemoryBound(to:[UInt64].self).pointee.append(word)
}
var annotationWords:[UInt64] = []
var annotationBits:UInt64 = 77
withUnsafeMutablePointer(to:&annotationWords) { state in
    failPreparation(1)
    precondition(annotationValue.call(nil,0,0,state,annotationEmit) == UInt.max)
    failPreparation(0)
    precondition(annotationValue.call(nil,0,0,state,annotationEmit) == 0)
    precondition(annotationValue.call(nil,1,0,state,annotationEmit) == UInt.max)
    for first in [UInt8(0),1,255] {
        [first,0,0,0,0,0,0,0].withUnsafeBufferPointer { bytes in
            precondition(annotationConstant.call(bytes.baseAddress,3,0,&annotationBits) == 0)
            precondition(annotationBits == 77)
            let status = annotationValue.call(bytes.baseAddress,4,0,state,annotationEmit)
            if first == 0 { precondition(status == 0 && state.pointee.isEmpty) }
            if first == 1 { precondition(status == UInt.max && state.pointee.isEmpty) }
            if first == 255 {
                precondition(status == 4 && state.pointee == [255,UInt64.max])
                state.pointee=[]
                precondition(annotationValue.call(bytes.baseAddress,4,1,state,annotationEmit) == 4 && state.pointee.isEmpty)
            }
            precondition(annotationConstant.call(bytes.baseAddress,8,1,&annotationBits) == (first == 1 ? 0 : 1))
            precondition(annotationBits == (first == 0 ? 0xFFFFFFFFFFFFFF00 : first == 1 ? 77 : UInt64.max))
            annotationBits=77
        }
    }
}
let snapshotArray = InlineSnapshotBorrowedArrayQuery(resolve: LeanParser.resolve)!
struct SnapshotArrayState { var trace:[UInt32] = []; var emitted:[UInt32] = [] }
let snapshotScan: InlineSnapshotBorrowedArrayQuery.Scan = { p,symbol,output,append in
    p.assumingMemoryBound(to:SnapshotArrayState.self).pointee.trace.append(symbol)
    append(output,UInt32.max,0)
    append(output,symbol-1,255)
    append(output,symbol-1,1)
}
let snapshotEmit: InlineSnapshotBorrowedArrayQuery.Emit = { p,symbol in
    p.assumingMemoryBound(to:SnapshotArrayState.self).pointee.emitted.append(symbol)
}
var snapshotState = SnapshotArrayState()
withUnsafeMutablePointer(to:&snapshotState) { state in
    failPreparation(1)
    precondition(snapshotArray.call(nil,0,state,snapshotScan,snapshotEmit) == 0)
    failPreparation(0)
    precondition(snapshotArray.call(nil,0,state,snapshotScan,snapshotEmit) == 1)
    precondition(snapshotArray.call(nil,1,state,snapshotScan,snapshotEmit) == 0)
    precondition(state.pointee.trace.isEmpty && state.pointee.emitted.isEmpty)
    [UInt32.max,0].withUnsafeBufferPointer { words in
        precondition(snapshotArray.call(words.baseAddress,words.count,state,snapshotScan,snapshotEmit) == 0)
        precondition(state.pointee.trace == [UInt32.max] && state.pointee.emitted.isEmpty)
    }
    [UInt32.max,2].withUnsafeBufferPointer { words in
        state.pointee.trace.removeAll()
        precondition(snapshotArray.call(words.baseAddress,words.count,state,snapshotScan,snapshotEmit) == 1)
        precondition(state.pointee.trace == [UInt32.max,2])
        precondition(state.pointee.emitted == [UInt32.max-1,UInt32.max-1,UInt32.max,1,1,2])
    }
}
let overrideArray = NearestOverrideCandidatesBorrowedArrayQuery(resolve: LeanParser.resolve)!
struct OverrideArrayState { var trace:[UInt64] = []; var emitted:[UInt32] = [] }
let overrideLoad: NearestOverrideCandidatesBorrowedArrayQuery.Load = { p,owner,matches in
    p.assumingMemoryBound(to:OverrideArrayState.self).pointee.trace += [0,UInt64(owner),UInt64(matches)]
    return matches == 0 ? 0 : 2
}
let overrideRead: NearestOverrideCandidatesBorrowedArrayQuery.Read = { p,index in
    p.assumingMemoryBound(to:OverrideArrayState.self).pointee.trace += [1,UInt64(index)]
    return UInt32.max - UInt32(index)
}
let overrideEmit: NearestOverrideCandidatesBorrowedArrayQuery.Emit = { p,symbol in
    p.assumingMemoryBound(to:OverrideArrayState.self).pointee.emitted.append(symbol)
}
var overrideState = OverrideArrayState()
withUnsafeMutablePointer(to:&overrideState) { state in
    failPreparation(1)
    precondition(overrideArray.call(UInt32.max,state,overrideLoad,overrideRead,overrideEmit) == 0)
    failPreparation(0)
    precondition(overrideArray.call(0,state,overrideLoad,overrideRead,overrideEmit) == 1)
    precondition(overrideArray.call(1,state,overrideLoad,overrideRead,overrideEmit) == 0)
    precondition(state.pointee.trace.isEmpty && state.pointee.emitted.isEmpty)
    precondition(overrideArray.call(UInt32.max,state,overrideLoad,overrideRead,overrideEmit) == 1)
    precondition(state.pointee.trace == [0,UInt64(UInt32.max),0,0,UInt64(UInt32.max),1,1,0,1,1])
    precondition(state.pointee.emitted == [UInt32.max,UInt32.max-1])
}
typealias RawOverrideLoad = @convention(c) (UnsafeMutableRawPointer?, UInt32, UInt8) -> Int
typealias RawOverrideRead = @convention(c) (UnsafeMutableRawPointer?, Int) -> UInt32
typealias RawOverrideEmit = @convention(c) (UnsafeMutableRawPointer?, UInt32) -> Void
typealias RawOverrideEntry = @convention(c) (UInt32, UnsafeMutableRawPointer?, RawOverrideLoad?, RawOverrideRead?, RawOverrideEmit?) -> Int32
let overrideRaw = unsafeBitCast(LeanParser.resolve("kswiftk_lean_parser_nearest_override_candidates")!, to: RawOverrideEntry.self)
let nilOverrideLoad: RawOverrideLoad = { state,_,matches in
    precondition(state == nil)
    return matches == 0 ? 0 : 2
}
let nilOverrideRead: RawOverrideRead = { state,index in
    precondition(state == nil)
    return UInt32.max - UInt32(index)
}
let nilOverrideEmit: RawOverrideEmit = { state,_ in precondition(state == nil) }
precondition(overrideRaw(0,nil,nil,nil,nil) == 1)
precondition(overrideRaw(1,nil,nil,nil,nil) == 0)
precondition(overrideRaw(2,nil,nil,nil,nil) == 0)
precondition(overrideRaw(2,nil,nilOverrideLoad,nil,nil) == 0)
precondition(overrideRaw(2,nil,nilOverrideLoad,nilOverrideRead,nil) == 0)
precondition(overrideRaw(2,nil,nilOverrideLoad,nilOverrideRead,nilOverrideEmit) == 1)
let samOutputScan = FunctionValueSAMBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
let samOutputQuery: FunctionValueSAMBorrowedMultiQueryScan.Query0 = { p,op,a,b in
    precondition(b == 0)
    return p.assumingMemoryBound(to: UInt64.self).pointee
}
var samOutputValue = UInt64.max - 1
var samOutputFirst: UInt64 = 77
var samOutputSecond: UInt64 = 88
withUnsafePointer(to:&samOutputValue) { state in
    failPreparation(1)
    precondition(samOutputScan.call(1,0,state,samOutputQuery,&samOutputFirst,&samOutputSecond) == UInt64.max)
    failPreparation(0)
    precondition(samOutputScan.call(0,UInt64.max,state,samOutputQuery,&samOutputFirst,&samOutputSecond) == UInt64.max-1)
    precondition(samOutputFirst == 77 && samOutputSecond == 88)
    precondition(samOutputScan.call(1,1,state,samOutputQuery,&samOutputFirst,&samOutputSecond) == 0)
    precondition(samOutputFirst == 77 && samOutputSecond == 88)
    precondition(samOutputScan.call(1,0,state,samOutputQuery,&samOutputFirst,&samOutputSecond) == 2)
    precondition(samOutputFirst == UInt64.max-1 && samOutputSecond == UInt64.max-2)
    withUnsafeMutablePointer(to:&samOutputFirst) { same in
        precondition(samOutputScan.call(1,0,state,samOutputQuery,same,same) == 2)
        precondition(same.pointee == UInt64.max-2)
    }
    precondition(samOutputScan.call(3,0,state,samOutputQuery,&samOutputFirst,&samOutputSecond) == UInt64.max)
}
typealias SamRawQuery = @convention(c) (UnsafeRawPointer?, UInt8, UInt64, UInt64) -> UInt64
typealias SamRawEntry = @convention(c) (UInt8, UInt64, UnsafeRawPointer?, SamRawQuery?, UnsafeMutablePointer<UInt64>?, UnsafeMutablePointer<UInt64>?) -> UInt64
let samRaw = unsafeBitCast(LeanParser.resolve("kswiftk_lean_parser_function_value_sam_plan_v1")!, to: SamRawEntry.self)
let nilSamQuery: SamRawQuery = { state,_,_,_ in
    precondition(state == nil)
    return UInt64.max-1
}
precondition(samRaw(1,1,nil,nil,nil,nil) == 0)
precondition(samRaw(255,0,nil,nil,nil,nil) == UInt64.max)
precondition(samRaw(0,0,nil,nil,nil,nil) == UInt64.max)
precondition(samRaw(0,0,nil,nilSamQuery,nil,nil) == UInt64.max-1)
var untouchedSamOutput: UInt64 = 77
precondition(samRaw(1,0,nil,nilSamQuery,&untouchedSamOutput,nil) == UInt64.max)
precondition(untouchedSamOutput == 77)
precondition(samRaw(1,0,nil,nilSamQuery,nil,&untouchedSamOutput) == UInt64.max)
precondition(untouchedSamOutput == 77)
let constraintScan = ConstraintSolutionBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct ConstraintState { var trace: [UInt64] = [] }
let constraintLower: ConstraintSolutionBorrowedMultiQueryScan.Query1 = { p,row in
    p.assumingMemoryBound(to:ConstraintState.self).pointee.trace += [0,UInt64(row)]
    return UInt32.max
}
let constraintUpper: ConstraintSolutionBorrowedMultiQueryScan.Query2 = { p,row in
    p.assumingMemoryBound(to:ConstraintState.self).pointee.trace += [1,UInt64(row)]
    return UInt32.max-1
}
let constraintSubtype: ConstraintSolutionBorrowedMultiQueryScan.Query3 = { p,a,b in
    p.assumingMemoryBound(to:ConstraintState.self).pointee.trace += [2,UInt64(a),UInt64(b)]
    return 1
}
let constraintEmit: ConstraintSolutionBorrowedMultiQueryScan.Query4 = { p,kind,row,a,b in
    p.assumingMemoryBound(to:ConstraintState.self).pointee.trace += [3,UInt64(kind),UInt64(row),UInt64(a),UInt64(b)]
}
var constraintState = ConstraintState()
withUnsafeMutablePointer(to:&constraintState) { state in
    precondition(constraintScan.call(nil,0,0,UInt32.max,state,constraintLower,constraintUpper,constraintSubtype,constraintEmit) == 1)
    precondition(constraintScan.call(nil,0,-1,UInt32.max,state,constraintLower,constraintUpper,constraintSubtype,constraintEmit) == 0)
    precondition(state.pointee.trace.isEmpty)
    for mode in 0...3 {
        [UInt64(mode),0,0,0].withUnsafeBufferPointer { words in
            state.pointee.trace.removeAll()
            failPreparation(1)
            precondition(constraintScan.call(words.baseAddress,4,1,UInt32.max,state,constraintLower,constraintUpper,constraintSubtype,constraintEmit) == 0)
            precondition(state.pointee.trace.isEmpty)
            failPreparation(0)
            precondition(constraintScan.call(words.baseAddress,3,1,UInt32.max,state,constraintLower,constraintUpper,constraintSubtype,constraintEmit) == 0)
            precondition(state.pointee.trace.isEmpty)
            let result = constraintScan.call(words.baseAddress,4,1,UInt32.max,state,constraintLower,constraintUpper,constraintSubtype,constraintEmit)
            precondition(result == (mode == 0 ? 1 : 0))
            let high = UInt64(UInt32.max), low = high-1
            let expected: [UInt64] = mode == 1 ? [2,0,0] : mode == 2 ? [0,0,1,0,2,high,low] : [0,0,1,0,3,0,0,high,low,2,high,low]
            precondition(state.pointee.trace == expected)
        }
    }
}
let mavenTraversalScan = MavenDependencyTraversalBorrowedMultiQueryScan(resolve: LeanParser.resolve)!
struct MavenTraversalState { var count: UInt = 0; var trace: [UInt64] = [] }
let mavenRead: MavenDependencyTraversalBorrowedMultiQueryScan.Query1 = { pointer,index,module,version in
    precondition(module.pointee == 0 && version.pointee == 0)
    pointer.assumingMemoryBound(to:MavenTraversalState.self).pointee.trace += [0,UInt64(bitPattern:Int64(index))]
    module.pointee = UInt64.max-1
    version.pointee = UInt64.max-2
    return 1
}
let mavenLoad: MavenDependencyTraversalBorrowedMultiQueryScan.Query2 = { pointer,module,constraints in
    let state = pointer.assumingMemoryBound(to:MavenTraversalState.self)
    precondition(constraints.pointee == 0)
    state.pointee.trace += [1,module]
    if state.pointee.count != UInt.max { constraints.pointee = UInt.max-1 }
    return state.pointee.count
}
let mavenEmit: MavenDependencyTraversalBorrowedMultiQueryScan.Query3 = { pointer,version,strict in
    pointer.assumingMemoryBound(to:MavenTraversalState.self).pointee.trace += [2,version,UInt64(strict)]
}
let mavenFinish: MavenDependencyTraversalBorrowedMultiQueryScan.Query4 = { pointer,module in
    pointer.assumingMemoryBound(to:MavenTraversalState.self).pointee.trace += [3,module]
}
var mavenState = MavenTraversalState()
withUnsafeMutablePointer(to:&mavenState) { state in
    precondition(mavenTraversalScan.call(state,0,nil,0,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 1)
    precondition(state.pointee.trace.isEmpty)
    [UInt64.max-1].withUnsafeBufferPointer { words in
        failPreparation(1)
        precondition(mavenTraversalScan.call(state,-1,words.baseAddress,1,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 0)
        precondition(state.pointee.trace.isEmpty)
        failPreparation(0)
        precondition(mavenTraversalScan.call(state,-1,words.baseAddress,1,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 0)
        precondition(state.pointee.trace == [0,UInt64.max,1,UInt64.max-1])
        state.pointee = MavenTraversalState(count:UInt.max-1)
        precondition(mavenTraversalScan.call(state,-1,words.baseAddress,1,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 1)
        precondition(state.pointee.trace == [0,UInt64.max,1,UInt64.max-1,2,UInt64.max-2,1,3,UInt64.max-1])
        state.pointee = MavenTraversalState(count:UInt.max)
        precondition(mavenTraversalScan.call(state,-1,words.baseAddress,1,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 1)
        precondition(state.pointee.trace == [0,UInt64.max,1,UInt64.max-1,2,UInt64.max-2,1,3,0])
    }
    [UInt64.max].withUnsafeBufferPointer { words in
        state.pointee.trace.removeAll()
        precondition(mavenTraversalScan.call(state,1,words.baseAddress,1,mavenRead,mavenLoad,mavenEmit,mavenFinish) == 0)
        precondition(state.pointee.trace.isEmpty)
    }
}
print("PASS: end-to-end Lean -> C -> Swift 6 enum/Option/borrowed token, scalar and event execution tests")
EOF

swiftc -swift-version 6 -package-name KSwiftK \
  "$REPO_ROOT/Sources/CompilerCore/Parser/LeanWordBridgeSupport.swift" \
  "$lean_proj/gen/Generated.swift" \
  "$lean_proj/gen/Scalar.swift" \
  "$TMP_DIR/main.swift" \
  -o "$TMP_DIR/run_test"

scalar_full_sym=$(grep -A4 'struct ScalarFullScalar' "$lean_proj/gen/Scalar.swift" | sed -n 's/.*resolve("\([^"]*\)").*/\1/p')
"$TMP_DIR/run_test" "$test_lib" "$scalar_full_sym"
