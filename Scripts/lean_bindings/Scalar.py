"""Specialize fixed-width records to scalar arguments and a packed return value."""
import hashlib
import json

from TypeSchema import enum_raw_type, is_enum, is_option, lean_type_name, swift_enum_name

WIDTH = {f"UInt{bits}": bits for bits in (8, 16, 32, 64)}
CARRIER_MAX = {
    "UInt8": "0xff",
    "UInt16": "0xffff",
    "UInt32": "0xffffffff",
    "UInt64": "0xffffffffffffffff",
}


def scalar_input_wire_type(typ):
    if isinstance(typ, str):
        if typ in WIDTH:
            return typ
        if typ == "Bool":
            return "UInt8"
        return None
    if is_enum(typ):
        return enum_raw_type(len(typ["cases"]))
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            return "UInt8"
        if inner == "UInt8":
            return "UInt16"
        if inner == "UInt16":
            return "UInt32"
        if inner == "UInt32":
            return "UInt64"
        if is_enum(inner):
            return enum_raw_type(len(inner["cases"]) + 1)
    return None


def scalar_output_bits(typ):
    if isinstance(typ, str):
        if typ in WIDTH:
            return WIDTH[typ]
        if typ == "Bool":
            return 1
        return None
    if is_enum(typ):
        count = len(typ["cases"])
        return max(1, (count - 1).bit_length())
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            return 2
        if inner in ("UInt8", "UInt16", "UInt32"):
            return WIDTH[inner] + 1
        if is_enum(inner):
            return len(inner["cases"]).bit_length()
    return None


def lean_scalar_input_decoder(field, typ, wire_type):
    target_type = lean_type_name(typ)
    fn_name = f"decode_{field}"
    if typ == "Bool":
        return fn_name, [
            f"@[inline] private def {fn_name} : {wire_type} → Option Bool",
            "  | 0 => some false",
            "  | 1 => some true",
            "  | _ => none",
        ]
    if is_enum(typ):
        enum_name = typ["name"]
        lines = [f"@[inline] private def {fn_name} : {wire_type} → Option {enum_name}"]
        for index, case in enumerate(typ["cases"]):
            lines.append(f"  | {index} => some {enum_name}.{case}")
        lines.append("  | _ => none")
        return fn_name, lines
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            return fn_name, [
                f"@[inline] private def {fn_name} : {wire_type} → Option (Option Bool)",
                "  | 0 => some none",
                "  | 1 => some (some false)",
                "  | 2 => some (some true)",
                "  | _ => none",
            ]
        if inner in ("UInt8", "UInt16", "UInt32"):
            limit = 1 << WIDTH[inner]
            return fn_name, [
                f"@[inline] private def {fn_name} (raw : {wire_type}) : Option ({target_type}) :=",
                f"  if raw == 0 then some none else if raw <= {limit} then some (some (raw - 1).to{inner}) else none",
            ]
        if is_enum(inner):
            enum_name = inner["name"]
            lines = [f"@[inline] private def {fn_name} : {wire_type} → Option ({target_type})",
                     "  | 0 => some none"]
            for index, case in enumerate(inner["cases"]):
                lines.append(f"  | {index + 1} => some (some {enum_name}.{case})")
            lines.append("  | _ => none")
            return fn_name, lines
    raise ValueError(f"unsupported scalar input decoder for {field}: {typ}")


def lean_scalar_output_pack_expr(field, typ, carrier):
    if isinstance(typ, str):
        if typ in WIDTH:
            return f"result.{field}.to{carrier}"
        if typ == "Bool":
            return f"(if result.{field} then (1 : {carrier}) else 0)"
    if is_enum(typ):
        arms = " ".join(
            f"| .{case} => ({index} : {carrier})" if index == 0 else f"| .{case} => {index}"
            for index, case in enumerate(typ["cases"])
        )
        return f"(match result.{field} with {arms})"
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            return f"(match result.{field} with | none => (0 : {carrier}) | some false => 1 | some true => 2)"
        if inner in ("UInt8", "UInt16", "UInt32"):
            return f"(match result.{field} with | none => (0 : {carrier}) | some v => v.to{carrier} + 1)"
        if is_enum(inner):
            arms = " ".join(f"| some .{case} => {index + 1}" for index, case in enumerate(inner["cases"]))
            return f"(match result.{field} with | none => (0 : {carrier}) {arms})"
    raise ValueError(f"unsupported scalar output packing for {field}: {typ}")


def swift_scalar_input_arg(field, typ, wire_type):
    if isinstance(typ, str):
        if typ in WIDTH:
            return f"row.{field}"
        if typ == "Bool":
            return f"(row.{field} ? UInt8(1) : UInt8(0))"
    if is_enum(typ):
        return f"row.{field}.rawValue"
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            return f"(row.{field}.map {{ $0 ? UInt8(2) : UInt8(1) }} ?? 0)"
        if inner in ("UInt8", "UInt16", "UInt32"):
            return f"(row.{field}.map {{ {wire_type}($0) + 1 }} ?? 0)"
        if is_enum(inner):
            return f"(row.{field}.map {{ {wire_type}($0.rawValue) + 1 }} ?? 0)"
    raise ValueError(f"unsupported Swift scalar input for {field}: {typ}")


def swift_scalar_output_decode(field, typ, source, bits):
    mask = (1 << bits) - 1
    if isinstance(typ, str):
        if typ in WIDTH:
            return [], f"{field}: {typ}(truncatingIfNeeded: {source})"
        if typ == "Bool":
            return [], f"{field}: (({source}) & 1) != 0"
    if is_enum(typ):
        enum_name = swift_enum_name(typ["name"])
        raw_type = enum_raw_type(len(typ["cases"]))
        stmts = [
            f"        guard let {field} = {enum_name}(rawValue: {raw_type}(truncatingIfNeeded: ({source}) & {mask})) else {{ return nil }}"
        ]
        return stmts, f"{field}: {field}"
    if is_option(typ):
        inner = typ["inner"]
        if inner == "Bool":
            stmts = [
                f"        let {field}: Bool?",
                f"        switch ({source}) & 3 {{",
                f"        case 0: {field} = nil",
                f"        case 1: {field} = false",
                f"        case 2: {field} = true",
                "        default: return nil",
                "        }",
            ]
            return stmts, f"{field}: {field}"
        if inner in ("UInt8", "UInt16", "UInt32"):
            limit = 1 << WIDTH[inner]
            stmts = [
                f"        let {field}Raw = ({source}) & {mask}",
                f"        let {field}: {inner}?",
                f"        if {field}Raw == 0 {{",
                f"            {field} = nil",
                f"        }} else if {field}Raw <= {limit} {{",
                f"            {field} = {inner}(truncatingIfNeeded: {field}Raw - 1)",
                "        } else {",
                "            return nil",
                "        }",
            ]
            return stmts, f"{field}: {field}"
        if is_enum(inner):
            enum_name = swift_enum_name(inner["name"])
            raw_type = enum_raw_type(len(inner["cases"]))
            stmts = [
                f"        let {field}Raw = ({source}) & {mask}",
                f"        let {field}: {enum_name}?",
                f"        if {field}Raw == 0 {{",
                f"            {field} = nil",
                f"        }} else if let decoded = {enum_name}(rawValue: {raw_type}(truncatingIfNeeded: {field}Raw - 1)) {{",
                f"            {field} = decoded",
                "        } else {",
                "            return nil",
                "        }",
            ]
            return stmts, f"{field}: {field}"
    raise ValueError(f"unsupported Swift scalar output for {field}: {typ}")


def generate_scalars(operations, out):
    imports = set()
    lean = []
    c = ['#include "BridgeSupport.h"']
    swift = []
    for operation in operations:
        op = operation["signature"]
        inputs = op["input"]["fields"]
        outputs = op["output"]["fields"]
        input_wires = []
        for field, typ in inputs:
            wire_type = scalar_input_wire_type(typ)
            if wire_type is None:
                raise ValueError(f"unsupported scalar ABI for {op['function']}")
            input_wires.append((field, typ, wire_type))
        output_specs = []
        for field, typ in outputs:
            bits = scalar_output_bits(typ)
            if bits is None:
                raise ValueError(f"unsupported scalar ABI for {op['function']}")
            output_specs.append((field, typ, bits))
        bits = sum(b for _, _, b in output_specs)
        # Reserve the all-ones value for a runtime initialization or input validation failure.
        carrier = next((typ for typ, width in WIDTH.items() if width > bits), None)
        if carrier is None:
            raise ValueError(f"unsupported scalar ABI for {op['function']}")

        function = op["function"]
        feature = function.split(".")[-2]
        schema = json.dumps(["scalar-v1", op], sort_keys=True, separators=(",", ":"))
        symbol = "kswiftk_scalar_" + hashlib.sha256(schema.encode()).hexdigest()[:16]
        imports.add(operation["module"])
        params = " ".join(f"({field} : {wire_type})" for field, _, wire_type in input_wires)

        decoders = []
        decoded_bindings = []
        field_exprs = []
        for field, typ, wire_type in input_wires:
            if isinstance(typ, str) and typ in WIDTH:
                field_exprs.append(f"{field} := {field}")
            else:
                fn_name, lines = lean_scalar_input_decoder(field, typ, wire_type)
                decoders.extend(lines)
                decoded_bindings.append((field, fn_name, f"{field}Val"))
                field_exprs.append(f"{field} := {field}Val")
        fields = ", ".join(field_exprs)

        offset = 0
        packed = []
        decode_stmts = []
        decoded_args = []
        for field, typ, field_bits in output_specs:
            value = lean_scalar_output_pack_expr(field, typ, carrier)
            packed.append(f"({value} <<< {offset})" if offset else value)
            source = f"raw >> {offset}" if offset else "raw"
            stmts, arg = swift_scalar_output_decode(field, typ, source, field_bits)
            decode_stmts.extend(stmts)
            decoded_args.append(arg)
            offset += field_bits
        # Packing inside each match arm avoids allocating the intermediate Lean record.
        result_type = op["output"]["name"]
        lean += [f"namespace ParserProofs.Runtime.{feature}",
                 f"@[inline] private def packScalar (result : {result_type}) : {carrier} :=",
                 "  " + " ||| ".join(packed)]
        lean.extend(decoders)
        lean += [f"@[export {symbol}_compute]",
                 f"def scalar {params} : {carrier} :="]
        body_proof = [
            f"(show {{word : {carrier} // word = packScalar ({function} {{ {fields} }})}} from by",
            f"  unfold {function}",
            "  try dsimp only",
            "  first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val",
        ]
        if decoded_bindings:
            scrutinees = ", ".join(f"{fn_name} {field}" for field, fn_name, _ in decoded_bindings)
            patterns = ", ".join(f"some {val}" for _, _, val in decoded_bindings)
            wildcards = ", ".join("_" for _ in decoded_bindings)
            lean.append(f"  match {scrutinees} with")
            lean.append(f"  | {patterns} =>")
            lean.extend("    " + line for line in body_proof)
            lean.append(f"  | {wildcards} => {CARRIER_MAX[carrier]}")
        else:
            lean.extend("  " + line for line in body_proof)
        lean.append(f"end ParserProofs.Runtime.{feature}")

        ctype = f"uint{WIDTH[carrier]}_t"
        args = ", ".join(f"uint{WIDTH[wire_type]}_t {field}" for field, _, wire_type in input_wires)
        names = ", ".join(field for field, _, _ in input_wires)
        c += [f"extern {ctype} {symbol}_compute({args});",
              f"{ctype} {symbol}({args}) {{",
              f"    if (!kswiftk_lean_bridge_prepare_thread()) return UINT{WIDTH[carrier]}_MAX;",
              f"    return {symbol}_compute({names});", "}"]

        types = ", ".join(wire_type for _, _, wire_type in input_wires)
        members = ", ".join(swift_scalar_input_arg(field, typ, wire_type) for field, typ, wire_type in input_wires)
        swift += [f"struct {feature}Scalar: Sendable {{",
                  f"    private typealias Entry = @convention(c) ({types}) -> {carrier}",
                  "    private let entry: Entry",
                  "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
                  f'        guard let address = resolve("{symbol}") else {{ return nil }}',
                  "        entry = unsafeBitCast(address, to: Entry.self)", "    }",
                  f"    func call(_ row: {feature}Input) -> {feature}Result? {{",
                  f"        let raw = entry({members})",
                  "        guard raw != .max else { return nil }"]
        swift.extend(decode_stmts)
        swift += [f"        return {feature}Result(" + ", ".join(decoded_args) + ")",
                  "    }", "}"]
    names = [op["signature"]["function"].split(".")[-2] for op in operations]
    swift += ["", "struct LeanScalarBindings: Sendable {"]
    for name in names:
        swift.append(f"    let {name[0].lower() + name[1:]}: {name}Scalar")
    swift.append("    init?(resolve: (String) -> UnsafeMutableRawPointer?) {")
    for name in names:
        member = name[0].lower() + name[1:]
        swift.append(f"        guard let {member} = {name}Scalar(resolve: resolve) else {{ return nil }}")
        swift.append(f"        self.{member} = {member}")
    swift += ["    }", "}"]
    lean_imports = [f"import {module}" for module in sorted(imports, reverse=True)]
    (out / "TypedScalar.lean").write_text("\n".join(lean_imports + lean) + "\n")
    (out / "TypedScalar.c").write_text("\n".join(c) + "\n")
    (out / "Scalar.swift").write_text("\n".join(swift) + "\n")
