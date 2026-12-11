"""Generate fixed-record bindings from Lean's elaborated function and field types."""
import hashlib
import json
import sys
from pathlib import Path

from Scalar import generate_scalars


SCAN_INPUT_TYPES = ("ByteArray", "Array UInt64", "List Nat")


def lean_scan_operation(function, inputs, outputs, key):
    """Single-row word operation whose first input field is a variable-length
    sequence (ByteArray, Array UInt64 or List Nat).

    Layout: word 1 is the element count, then the data words (packed
    little-endian for bytes, verbatim for UInt64), then each remaining fixed
    field in one word."""
    no = len(outputs)
    fixed = inputs[1:]
    nfixed = len(fixed)
    byte_field, byte_type = inputs[0]
    wordlist = byte_type != "ByteArray"
    if byte_type == "List Nat":
        decode = ["    let mut values : List Nat := []",
                  "    for j in [0:byteCount] do",
                  "      values := (readWord ctx (1 + byteCount - j).toUInt64).toNat :: values"]
    elif wordlist:
        decode = ["    let mut arr : Array UInt64 := #[]",
                  "    for j in [0:byteCount] do",
                  "      arr := arr.push (readWord ctx (2 + j).toUInt64)",
                  "    let byteArray := arr"]
    else:
        decode = ["    let mut arr : Array UInt8 := #[]",
                  "    for j in [0:byteCount] do",
                  "      arr := arr.push (((readWord ctx (2 + j / 8).toUInt64) >>> (8 * (j % 8)).toUInt64) &&& 255).toUInt8",
                  "    let byteArray := ByteArray.mk arr"]
    packed = "byteCount" if wordlist else "(byteCount + 7) / 8"
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            "  let byteCount := (readWord ctx 1).toNat",
            f"  let packedWords := {packed}",
            f"  if size.toNat != 2 + packedWords + {nfixed} then return 0xffffffffffffffff"] + [line[2:] for line in decode] + [
            f"  let result := {function} {{",
            f"    {byte_field} := " + ("values" if byte_type == "List Nat" else "byteArray")]
    for index, (field, typ) in enumerate(fixed):
        word = f"(readWord ctx (2 + packedWords + {index}).toUInt64)"
        value = {"Bool": f"({word} == 1)", "UInt64": word}.get(typ, f"{word}.to{typ}")
        lean.append(f"    {field} := {value}")
    lean.append("  }")
    array_out = [typ == "Array UInt64" for _, typ in outputs]
    if any(array_out):
        if sum(array_out) != 1 or not array_out[-1]:
            raise ValueError(f"Array UInt64 output must be the only array output and come last in {function}")
    fixed_out = outputs[:-1] if any(array_out) else outputs
    for index, (field, typ) in enumerate(fixed_out):
        word = f"result.{field}"
        if typ == "Bool":
            word = f"(if {word} then 1 else 0)"
        elif typ != "UInt64":
            if typ == "Nat":
                lean.append(f"  if {word} >= 2^64 then return 0xffffffffffffffff")
            word += ".toUInt64"
        lean.append(f"  writeWord ctx ({index} : UInt64) {word}")
    nfixedout = len(fixed_out)
    if any(array_out):
        afield = outputs[-1][0]
        lean.append(f"  let outCount := result.{afield}.size")
        lean.append("  for j in [0:outCount] do")
        lean.append(f"    writeWord ctx ({nfixedout} + j).toUInt64 (result.{afield}.getD j 0)")
        lean.append(f"  return (({nfixedout} + outCount) : Nat).toUInt64")
    else:
        lean.append(f"  return ({no} : UInt64)")
    return lean


def lean_fixed_variable_operation(function, inputs, outputs, key):
    """Single-row word operation with fixed inputs and a trailing Array UInt64
    output. Layout: words 1..ni are the fixed inputs; the output is the fixed
    output fields followed by the array elements, returning the total written
    count."""
    ni = len(inputs)
    array_out = [typ == "Array UInt64" for _, typ in outputs]
    if sum(array_out) != 1 or not array_out[-1]:
        raise ValueError(f"Array UInt64 output must be the only array output and come last in {function}")
    fixed_out = outputs[:-1]
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            f"  if size.toNat != 1 + {ni} then return 0xffffffffffffffff",
            f"  let result := {function} {{"]
    for index, (field, typ) in enumerate(inputs):
        word = f"(readWord ctx (1 + {index}).toUInt64)"
        value = {"Bool": f"({word} == 1)", "UInt64": word}.get(typ, f"{word}.to{typ}")
        lean.append(f"    {field} := {value}")
    lean.append("  }")
    for index, (field, typ) in enumerate(fixed_out):
        word = f"result.{field}"
        if typ == "Bool":
            word = f"(if {word} then 1 else 0)"
        elif typ != "UInt64":
            if typ == "Nat":
                lean.append(f"  if {word} >= 2^64 then return 0xffffffffffffffff")
            word += ".toUInt64"
        lean.append(f"  writeWord ctx ({index} : UInt64) {word}")
    nfixedout = len(fixed_out)
    afield = outputs[-1][0]
    lean.append(f"  let outCount := result.{afield}.size")
    lean.append("  for j in [0:outCount] do")
    lean.append(f"    writeWord ctx ({nfixedout} + j).toUInt64 (result.{afield}.getD j 0)")
    lean.append(f"  return (({nfixedout} + outCount) : Nat).toUInt64")
    return lean


def lean_operation(function, inputs, outputs, key):
    if any(typ == "List Nat" for _, typ in outputs):
        raise ValueError(f"List Nat is only supported as an input field in {function}")
    ni, no = len(inputs), len(outputs)
    if any(typ in SCAN_INPUT_TYPES for _, typ in inputs):
        variable = [typ for _, typ in inputs if typ in SCAN_INPUT_TYPES]
        if inputs[0][1] not in SCAN_INPUT_TYPES or len(variable) != 1:
            raise ValueError(f"variable-length input must be the only such field and come first in {function}")
        return lean_scan_operation(function, inputs, outputs, key)
    if any(typ == "Array UInt64" for _, typ in outputs):
        return lean_fixed_variable_operation(function, inputs, outputs, key)
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            f"  if (size.toNat - 1) % {ni} != 0 then return 0xffffffffffffffff",
            f"  let count := (size.toNat - 1) / {ni}", "  for i in [0:count] do"]
    fields = []
    for index, (field, typ) in enumerate(inputs):
        word = f"(readWord ctx (1 + i * {ni} + {index}).toUInt64)"
        value = {"Bool": f"({word} == 1)", "UInt64": word}.get(typ, f"{word}.to{typ}")
        fields.append(f"{field} := {value}")
    lean.append(f"    let result := {function} {{")
    lean.extend(f"      {field}" for field in fields)
    lean.append("    }")
    for index, (field, typ) in enumerate(outputs):
        word = f"result.{field}"
        if typ == "Bool":
            word = f"(if {word} then 1 else 0)"
        elif typ != "UInt64":
            if typ == "Nat":
                lean.append(f"    if {word} >= 2^64 then return 0xffffffffffffffff")
            word += ".toUInt64"
        lean.append(f"    writeWord ctx (i * {no} + {index}).toUInt64 {word}")
    lean.append(f"  return (count * {no}).toUInt64")

    return lean


def swift_scan_operation(name, inputs, outputs, key):
    no = len(outputs)
    fixed = inputs[1:]
    swift = []
    for suffix, fields in [("Input", inputs), ("Result", outputs)]:
        swift.append(f"struct {name}{suffix}: Equatable {{")
        for field, typ in fields:
            mapped = {"ByteArray": "[UInt8]", "Array UInt64": "[UInt64]", "List Nat": "[UInt64]"}.get(typ, "UInt64" if typ == "Nat" else typ)
            swift.append(f"    let {field}: {mapped}")
        swift.append("}")
    if key is None:
        return swift
    wordlist = inputs[0][1] != "ByteArray"
    if wordlist:
        field = inputs[0][0]
        encode = ["        var words: [UInt64] = []",
                  f"        words.reserveCapacity(self.{field}.count + {2 + len(fixed)})",
                  "        words.append(Self.key)",
                  f"        words.append(UInt64(self.{field}.count))",
                  f"        words.append(contentsOf: self.{field})"]
    else:
        encode = [f"        var words: [UInt64] = [Self.key, UInt64(self.{inputs[0][0]}.count)]",
                  "        var index = 0",
                  f"        while index < self.{inputs[0][0]}.count {{",
                  "            var word: UInt64 = 0",
                  "            var shift: UInt64 = 0",
                  f"            while index < self.{inputs[0][0]}.count, shift < 64 {{",
                  f"                word |= UInt64(self.{inputs[0][0]}[index]) << shift",
                  "                index += 1",
                  "                shift += 8",
                  "            }",
                  "            words.append(word)",
                  "        }"]
    swift += [f"extension {name}Input: LeanScanRequest {{",
              f"    static let key: UInt64 = {key}",
              f"    static let outputWidth = {no}",
              "    func encodeInvocationWords() -> [UInt64] {"] + encode
    for field, typ in fixed:
        val = f"self.{field}"
        val = f"{val} ? 1 : 0" if typ == "Bool" else f"UInt64({val})"
        swift.append(f"        words.append({val})")
    array_out = [typ == "Array UInt64" for _, typ in outputs]
    has_array = any(array_out)
    fixed_no = len(outputs) - (1 if has_array else 0)
    swift += ["        return words", "    }",
              f"    static var fixedOutputWidth: Int {{ {fixed_no} }}",
              f"    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> {name}Result {{"]
    args = []
    for index, (field, typ) in enumerate(outputs):
        if typ == "Array UInt64":
            val = f"(0 ..< max(0, written - {fixed_no})).map {{ words[start + {fixed_no} + $0] }}"
        else:
            val = f"words[start + {index}]"
            if typ == "Bool":
                val += " == 1"
            elif typ not in ("UInt64", "Nat"):
                val = f"{typ}({val})"
        args.append(f"{field}: {val}")
    swift += [f"        {name}Result(" + ", ".join(args) + ")", "    }", "}"]
    return swift


def swift_fixed_variable_operation(name, inputs, outputs, key):
    no = len(outputs)
    array_out = [typ == "Array UInt64" for _, typ in outputs]
    fixed_no = len(outputs) - 1
    swift = []
    for suffix, fields in [("Input", inputs), ("Result", outputs)]:
        swift.append(f"struct {name}{suffix}: Equatable {{")
        for field, typ in fields:
            mapped = {"Array UInt64": "[UInt64]"}.get(typ, "UInt64" if typ == "Nat" else typ)
            swift.append(f"    let {field}: {mapped}")
        swift.append("}")
    if key is None:
        return swift
    swift += [f"extension {name}Input: LeanScanRequest {{",
              f"    static let key: UInt64 = {key}",
              f"    static let outputWidth = {no}",
              "    func encodeInvocationWords() -> [UInt64] {",
              "        var words: [UInt64] = [Self.key]"]
    for field, typ in inputs:
        val = f"self.{field}"
        val = f"{val} ? 1 : 0" if typ == "Bool" else f"UInt64({val})"
        swift.append(f"        words.append({val})")
    swift += ["        return words", "    }",
              f"    static var fixedOutputWidth: Int {{ {fixed_no} }}",
              f"    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> {name}Result {{"]
    args = []
    for index, (field, typ) in enumerate(outputs):
        if typ == "Array UInt64":
            val = f"(0 ..< max(0, written - {fixed_no})).map {{ words[start + {fixed_no} + $0] }}"
        else:
            val = f"words[start + {index}]"
            if typ == "Bool":
                val += " == 1"
            elif typ not in ("UInt64", "Nat"):
                val = f"{typ}({val})"
        args.append(f"{field}: {val}")
    swift += [f"        {name}Result(" + ", ".join(args) + ")", "    }", "}"]
    return swift


def swift_operation(name, inputs, outputs, key):
    ni, no = len(inputs), len(outputs)
    if inputs and inputs[0][1] in SCAN_INPUT_TYPES:
        return swift_scan_operation(name, inputs, outputs, key)
    if any(typ == "Array UInt64" for _, typ in outputs):
        return swift_fixed_variable_operation(name, inputs, outputs, key)
    swift = []
    for suffix, fields in [("Input", inputs), ("Result", outputs)]:
        swift.append(f"struct {name}{suffix}: Equatable {{")
        for field, typ in fields:
            swift.append(f"    let {field}: {'UInt64' if typ == 'Nat' else typ}")
        swift.append("}")
    if key is None:
        return swift
    swift += [f"extension {name}Input: LeanWordRequest {{",
              f"    static let key: UInt64 = {key}",
              f"    static let inputWidth = {ni}",
              f"    static let outputWidth = {no}",
              "    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {"]
    for index, (field, typ) in enumerate(inputs):
        val = f"self.{field}"
        val = f"{val} ? 1 : 0" if typ == "Bool" else f"UInt64({val})"
        swift.append(f"        words[start + {index}] = {val}")
    swift += ["    }", f"    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> {name}Result {{"]
    args = []
    for index, (field, typ) in enumerate(outputs):
        val = f"words[start + {index}]"
        if typ == "Bool":
            val += " == 1"
        elif typ not in ("UInt64", "Nat"):
            val = f"{typ}({val})"
        args.append(f"{field}: {val}")
    swift += [f"        {name}Result(" + ", ".join(args) + ")", "    }", "}"]
    return swift


DISPATCH_SHARDS = 8

# Keep generated operation imports aligned with the Lean file that contains each namespace.
RUNTIME_MODULE_IMPORTS = {
    "ParserProofs.Runtime.AllOpenSelection": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.NoArgOverlap": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.PowerAssertCaptures": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.PluginOptions": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.SerializerMask": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.SerializerProperties": "ParserProofs.Runtime.CompilerPluginsCoreRuntime",
    "ParserProofs.Runtime.HiltViewModelCallPlan": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.HiltViewModelClasspath": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.HiltViewModelMethodIdentity": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.MetroEntrySelection": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.MetroQualifierKey": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.GlanceActivityActionCall": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.GlanceActivityActionTarget": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
    "ParserProofs.Runtime.ComposeMaskPlan": "ParserProofs.Runtime.AndroidDIPluginsRuntime",
}


def generate(operations, out):
    generate_scalars([op for op in operations if op["abi"] == "scalar"], out)
    shard_imports = [[] for _ in range(DISPATCH_SHARDS)]
    shard_defs = [[] for _ in range(DISPATCH_SHARDS)]
    c_decls = ['#include "../BridgeSupport.h"', ""]
    c_cases = []
    swift = []
    seen = set()
    for op in operations:
        signature = json.dumps([1, op], sort_keys=True, separators=(",", ":")).encode()
        key = int.from_bytes(hashlib.sha256(signature).digest()[:8], "big")
        if key in seen:
            raise ValueError("operation identifier collision")
        seen.add(key)
        function = op["function"]
        inputs = op["input"]["fields"]
        outputs = op["output"]["fields"]
        if op["abi"] == "word":
            shard = key % DISPATCH_SHARDS
            namespace = function.rsplit(".", 1)[0]
            mod = RUNTIME_MODULE_IMPORTS.get(namespace, namespace)
            if mod not in shard_imports[shard]:
                shard_imports[shard].append(mod)
            shard_defs[shard].extend(lean_operation(function, inputs, outputs, key))
            c_decls.append(f"extern lean_object *kswiftk_typed_op_{key}(size_t, uint64_t, lean_object *);")
            c_cases.append(f"    case {key}ULL: return kswiftk_typed_op_{key};")
        elif op["abi"] == "scalar":
            key = None
        else:
            raise ValueError(f"unknown ABI {op['abi']}")
        swift.extend(swift_operation(function.split(".")[-2], inputs, outputs, key))

    for shard in range(DISPATCH_SHARDS):
        lean = ["import " + mod for mod in shard_imports[shard]]
        lean += [f"namespace ParserProofs.Runtime.TypedDispatch{shard}"]
        if shard_defs[shard]:
            lean += ['@[extern "kswiftk_lean_word_plan_read_input"]',
                     'opaque readWord (ctx : USize) (index : UInt64) : UInt64',
                     '@[extern "kswiftk_lean_word_plan_write_output"]',
                     'opaque writeWord (ctx : USize) (index value : UInt64) : IO Unit']
            lean.extend(shard_defs[shard])
        lean += [f"end ParserProofs.Runtime.TypedDispatch{shard}"]
        (out / f"TypedDispatch{shard}.lean").write_text("\n".join(lean) + "\n")

    c_lines = c_decls + [
        "",
        "kswiftk_lean_word_plan_compute kswiftk_typed_lookup(uint64_t key) {",
        "    switch (key) {",
    ] + c_cases + [
        "    default: return NULL;",
        "    }",
        "}",
    ]
    (out / "TypedDispatch.c").write_text("\n".join(c_lines) + "\n")
    (out / "Generated.swift").write_text("\n".join(swift) + "\n")


if __name__ == "__main__":
    generate([json.loads(line) for line in sys.stdin if line.strip()], Path(sys.argv[1]))
