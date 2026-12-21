"""Specialize fixed-width records to scalar arguments and a packed return value."""
import hashlib
import json

from FieldTypes import (
    enum_bit_width,
    enum_raw_type,
    is_enum,
    is_option,
    lean_ctor_name,
    lean_ident,
    lean_qualified_name,
    option_enum_bit_width,
    option_enum_raw_type,
    swift_enum_type,
    swift_ident,
)

WIDTH = {f"UInt{bits}": bits for bits in (8, 16, 32, 64)}
SENTINEL = {
    "UInt8": "0xff",
    "UInt16": "0xffff",
    "UInt32": "0xffffffff",
    "UInt64": "0xffffffffffffffff",
}


# Preserve the prototype and failure value of migrated external C entry points.
# These widths are distinct from the generated packed carrier (which reserves .max).
LEGACY_SCALAR_EXPORTS = {
    "ParserProofs.Runtime.JVMImplicitReceiverPlan.run": (
        "kswiftk_lean_jvm_implicit_receiver_plan",
        (("memberExtension", "Bool"),),
        ("candidates", "UInt32"),
        "uint32_t", "0",
    ),
    "ParserProofs.Runtime.JVMImportedContextArgumentMode.run": (
        "kswiftk_lean_parser_jvm_imported_context_arguments",
        (
            ("contextCount", "UInt64"),
            ("sourceCount", "UInt64"),
            ("signatureContextCount", "UInt64"),
            ("signatureParameterCount", "UInt64"),
            ("hasReceiver", "Bool"),
            ("hasContextMapping", "Bool"),
        ),
        ("mode", "UInt8"),
        "uint8_t", "UINT8_MAX",
    ),
    "ParserProofs.Runtime.ParserBeforeNewline.run": (
        "kswiftk_lean_parser_classify_before_newline",
        (("kind", "UInt8"),),
        ("continues", "Bool"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.ParserSplitOnNewline.run": (
        "kswiftk_lean_parser_classify_split_on_newline",
        (("kind", "UInt8"),),
        ("splits", "Bool"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.ParserStatementStop.run": (
        "kswiftk_lean_parser_classify_statement_stop",
        (("kind", "UInt8"), ("inBlock", "UInt8"), ("newline", "UInt8")),
        ("stops", "Bool"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.ParserControlFlowBody.run": (
        "kswiftk_lean_parser_dispatch_control_flow_body",
        (("kind", "UInt8"),),
        ("dispatch", "UInt8"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.ParserTypeRefArgumentStep.run": (
        "kswiftk_lean_parser_type_ref_argument_step",
        (("phase", "UInt8"), ("kind", "UInt8")),
        ("action", "UInt8"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.LSPReferenceSymbol.run": (
        "kswiftk_lean_lsp_reference_symbol",
        (("identifier", "UInt8"), ("call", "UInt8"), ("callableTarget", "UInt8"), ("callableValue", "UInt8")),
        ("source", "UInt8"),
        "uint8_t", "UINT8_MAX",
    ),
    "ParserProofs.Runtime.CallableConflictFFI.run": (
        "kswiftk_lean_parser_callable_conflict_comparison",
        (("incoming", "UInt8"), ("existing", "UInt8"), ("context", "UInt8")),
        ("comparison", "UInt8"),
        "uint8_t", "UINT8_MAX",
    ),
    "ParserProofs.Runtime.WhenCoverageInputActions.run": (
        "kswiftk_lean_parser_when_coverage_input_selection",
        (
            ("conditionKind", "UInt8"), ("conditionValue", "UInt8"), ("conditionTypeIsBoolean", "UInt8"),
            ("checksSubject", "UInt8"), ("hasTargetType", "UInt8"), ("isNegated", "UInt8"),
            ("isGuarded", "UInt8"),
        ),
        ("actions", "UInt8"),
        "int32_t", "-1",
    ),
    "ParserProofs.Runtime.MemberTransformInferenceFFI.run": (
        "kswiftk_lean_member_transform_inference",
        (
            ("operation", "UInt8"), ("expectedUseful", "UInt8"), ("expectedSequence", "UInt8"),
            ("iterableAvailable", "UInt8"), ("sequenceAvailable", "UInt8"), ("isFallback", "UInt8"),
            ("emittedError", "UInt8"),
        ),
        ("decision", "UInt32"),
        "uint32_t", "UINT32_MAX",
    ),
    "ParserProofs.Runtime.LexerUnicodeEscape.run": (
        "kswiftk_lean_parser_scan_unicode_escape",
        (
            ("count", "UInt8"), ("first", "UInt8"), ("second", "UInt8"),
            ("third", "UInt8"), ("fourth", "UInt8"), ("fifth", "UInt8"),
        ),
        ("encoded", "UInt32"),
        "uint64_t", "UINT64_MAX",
    ),
    "ParserProofs.Runtime.LexerUTF8Scalar.run": (
        "kswiftk_lean_parser_scan_utf8_scalar",
        (
            ("count", "UInt8"), ("first", "UInt8"), ("second", "UInt8"),
            ("third", "UInt8"), ("fourth", "UInt8"), ("fifth", "UInt8"),
        ),
        ("encoded", "UInt32"),
        "uint64_t", "UINT64_MAX",
    ),
}


LEGACY_SCALAR_RETURN_TYPES = {
    "uint8_t": (8, "UINT8_MAX"),
    "uint32_t": (32, "UINT32_MAX"),
    "uint64_t": (64, "UINT64_MAX"),
    "int32_t": (31, "INT32_MAX"),
}


# Some already-typed operations retain a different historical result encoding.
# Forward the legacy transport to its existing Lean encoder, not the typed packer.
LEGACY_SCALAR_FORWARD_EXPORTS = {
    "ParserProofs.Runtime.PropertyReferenceGetDelegatePlanFFI.run": (
        "kswiftk_lean_property_reference_get_delegate_plan",
        "kswiftk_lean_property_reference_get_delegate_plan_compute",
        (
            ("receiverArity", "UInt8"), ("hasParameterReceiver", "Bool"), ("hasCapturedReceiver", "Bool"),
            ("hasDelegateStorage", "Bool"), ("ownerKind", "UInt8"),
            ("hasMemberStorageOffset", "Bool"), ("hasStorageName", "Bool"),
        ),
        "uint8_t", "UINT8_MAX",
    ),
}


def scalar_input_supported(typ):
    if isinstance(typ, str):
        return typ == "Bool" or typ in WIDTH
    if is_enum(typ):
        return True
    if is_option(typ):
        inner = typ["inner"]
        return (isinstance(inner, str) and (inner == "Bool" or inner in WIDTH)) or is_enum(inner)
    return False


def scalar_output_bit_width(typ):
    if isinstance(typ, str):
        if typ == "Bool":
            return 1
        return WIDTH.get(typ)
    if is_enum(typ):
        return enum_bit_width(len(typ["cases"]))
    if is_option(typ):
        inner = typ["inner"]
        if isinstance(inner, str):
            if inner == "Bool":
                return 2
            if inner in WIDTH:
                return 1 + WIDTH[inner]
            return None
        if is_enum(inner):
            return option_enum_bit_width(len(inner["cases"]))
    return None


def generate_scalars(operations, out):
    imports = set()
    lean = []
    c = ['#include "BridgeSupport.h"']
    swift = []
    decode_enum_helpers = {}
    decode_opt_enum_helpers = {}

    def register_decode_enum(spec, carrier_in):
        key = (spec["name"], carrier_in)
        entry = decode_enum_helpers.get(key)
        if entry is None:
            helper = f"decodeEnum_{len(decode_enum_helpers)}"
            decode_enum_helpers[key] = (helper, list(spec["cases"]))
            return helper
        return entry[0]

    def register_decode_opt_enum(spec, carrier_in):
        key = (spec["name"], carrier_in)
        entry = decode_opt_enum_helpers.get(key)
        if entry is None:
            helper = f"decodeOptEnum_{len(decode_opt_enum_helpers)}"
            decode_opt_enum_helpers[key] = (helper, list(spec["cases"]))
            return helper
        return entry[0]

    for operation in operations:
        op = operation["signature"]
        inputs = op["input"]["fields"]
        outputs = op["output"]["fields"]
        if any(not scalar_input_supported(typ) for _, typ in inputs):
            raise ValueError(f"unsupported scalar ABI for {op['function']}")
        output_widths = [scalar_output_bit_width(typ) for _, typ in outputs]
        if any(width is None for width in output_widths):
            raise ValueError(f"unsupported scalar ABI for {op['function']}")
        bits = sum(output_widths)
        # Reserve the all-ones value for a runtime initialization failure or rejected input.
        carrier = next((typ for typ, width in WIDTH.items() if width > bits), None)
        if carrier is None:
            raise ValueError(f"unsupported scalar ABI for {op['function']}")

        function = op["function"]
        feature = function.split(".")[-2]
        schema = json.dumps(["scalar-v1", op], sort_keys=True, separators=(",", ":"))
        symbol = "kswiftk_scalar_" + hashlib.sha256(schema.encode()).hexdigest()[:16]
        imports.add(operation["module"])

        lean_params = []
        lean_fields = []
        fallible = []
        c_params = []
        c_names = []
        swift_entry_types = []
        swift_call_args = []

        for idx, (field, typ) in enumerate(inputs):
            lean_f = lean_ident(field)
            swift_f = swift_ident(field)
            if isinstance(typ, str) and typ in WIDTH:
                p = f"arg_{idx}"
                lean_params.append(f"({p} : {typ})")
                lean_fields.append(f"{lean_f} := {p}")
                c_params.append(f"uint{WIDTH[typ]}_t {p}")
                c_names.append(p)
                swift_entry_types.append(typ)
                swift_call_args.append(f"row.{swift_f}")
            elif typ == "Bool":
                p = f"arg_{idx}"
                lean_params.append(f"({p} : UInt8)")
                lean_fields.append(f"{lean_f} := ({p} != 0)")
                c_params.append(f"uint8_t {p}")
                c_names.append(p)
                swift_entry_types.append("UInt8")
                swift_call_args.append(f"row.{swift_f} ? 1 : 0")
            elif is_enum(typ):
                carrier_in = enum_raw_type(len(typ["cases"]))
                helper = register_decode_enum(typ, carrier_in)
                p = f"arg_{idx}"
                var = f"decoded_{idx}"
                lean_params.append(f"({p} : {carrier_in})")
                fallible.append((var, f"ParserProofs.Runtime.TypedScalarHelpers.{helper} {p}"))
                lean_fields.append(f"{lean_f} := {var}")
                c_params.append(f"uint{WIDTH[carrier_in]}_t {p}")
                c_names.append(p)
                swift_entry_types.append(carrier_in)
                swift_call_args.append(f"row.{swift_f}.rawValue")
            elif is_option(typ):
                inner = typ["inner"]
                if inner == "Bool":
                    p = f"arg_{idx}"
                    var = f"decoded_{idx}"
                    lean_params.append(f"({p} : UInt8)")
                    fallible.append((
                        var,
                        f"(match {p} with | 0 => some none | 1 => some (some false) | 2 => some (some true) | _ => none)",
                    ))
                    lean_fields.append(f"{lean_f} := {var}")
                    c_params.append(f"uint8_t {p}")
                    c_names.append(p)
                    swift_entry_types.append("UInt8")
                    swift_call_args.append(f"row.{swift_f}.map {{ $0 ? 2 : 1 }} ?? 0")
                elif is_enum(inner):
                    carrier_in = option_enum_raw_type(len(inner["cases"]))
                    helper = register_decode_opt_enum(inner, carrier_in)
                    p = f"arg_{idx}"
                    var = f"decoded_{idx}"
                    lean_params.append(f"({p} : {carrier_in})")
                    fallible.append((var, f"ParserProofs.Runtime.TypedScalarHelpers.{helper} {p}"))
                    lean_fields.append(f"{lean_f} := {var}")
                    c_params.append(f"uint{WIDTH[carrier_in]}_t {p}")
                    c_names.append(p)
                    swift_entry_types.append(carrier_in)
                    swift_call_args.append(f"row.{swift_f}.map {{ {carrier_in}($0.rawValue) + 1 }} ?? 0")
                else:
                    p_has = f"arg_{idx}_has"
                    p_val = f"arg_{idx}_val"
                    var = f"decoded_{idx}"
                    lean_params.append(f"({p_has} : UInt8)")
                    lean_params.append(f"({p_val} : {inner})")
                    fallible.append((
                        var,
                        f"(match {p_has}, {p_val} with | 0, 0 => some none | 1, v => some (some v) | _, _ => none)",
                    ))
                    lean_fields.append(f"{lean_f} := {var}")
                    c_params.append(f"uint8_t {p_has}")
                    c_params.append(f"uint{WIDTH[inner]}_t {p_val}")
                    c_names.extend([p_has, p_val])
                    swift_entry_types.extend(["UInt8", inner])
                    swift_call_args.extend([f"row.{swift_f} != nil ? 1 : 0", f"row.{swift_f} ?? 0"])

        offset = 0
        packed = []
        swift_decode_lines = []
        swift_ctor_args = []
        for idx, ((field, typ), width) in enumerate(zip(outputs, output_widths)):
            lean_f = lean_ident(field)
            shifted = f"(raw >> {offset})" if offset else "raw"
            mask = hex((1 << width) - 1)
            var = f"decoded_{idx}"

            if isinstance(typ, str) and typ in WIDTH:
                expr = f"result.{lean_f}.to{carrier}"
                swift_decode_lines.append(f"        let {var} = {typ}(truncatingIfNeeded: {shifted})")
            elif typ == "Bool":
                expr = f"(if result.{lean_f} then (1 : {carrier}) else 0)"
                swift_decode_lines.append(f"        let {var} = ({shifted} & 1) != 0")
            elif is_enum(typ):
                arms = " ".join(
                    f"| {lean_ctor_name(typ['name'], case)} => ({case_idx} : {carrier})"
                    for case_idx, case in enumerate(typ["cases"])
                )
                expr = f"(match result.{lean_f} with {arms})"
                raw_type = enum_raw_type(len(typ["cases"]))
                enum_type = swift_enum_type(typ["name"])
                swift_decode_lines.append(
                    f"        guard let {var} = {enum_type}(rawValue: {raw_type}(truncatingIfNeeded: {shifted} & {mask})) else {{ return nil }}"
                )
            elif is_option(typ):
                inner = typ["inner"]
                if inner == "Bool":
                    expr = (
                        f"(match result.{lean_f} with"
                        f" | none => (0 : {carrier})"
                        f" | some false => (1 : {carrier})"
                        f" | some true => (2 : {carrier}))"
                    )
                    swift_decode_lines += [
                        f"        let {var}: Bool?",
                        f"        switch {shifted} & 0x3 {{",
                        f"        case 0: {var} = nil",
                        f"        case 1: {var} = false",
                        f"        case 2: {var} = true",
                        "        default: return nil",
                        "        }",
                    ]
                elif is_enum(inner):
                    arms = " ".join(
                        f"| some {lean_ctor_name(inner['name'], case)} => ({case_idx + 1} : {carrier})"
                        for case_idx, case in enumerate(inner["cases"])
                    )
                    expr = f"(match result.{lean_f} with | none => (0 : {carrier}) {arms})"
                    raw_type = enum_raw_type(len(inner["cases"]))
                    enum_type = swift_enum_type(inner["name"])
                    swift_decode_lines += [
                        f"        let {var}: {enum_type}?",
                        f"        let raw_{idx} = {shifted} & {mask}",
                        f"        if raw_{idx} == 0 {{",
                        f"            {var} = nil",
                        "        } else {",
                        f"            guard let value = {enum_type}(rawValue: {raw_type}(truncatingIfNeeded: raw_{idx} - 1)) else {{ return nil }}",
                        f"            {var} = value",
                        "        }",
                    ]
                else:
                    expr = (
                        f"(match result.{lean_f} with"
                        f" | none => (0 : {carrier})"
                        f" | some v => (1 : {carrier}) ||| (v.to{carrier} <<< (1 : {carrier})))"
                    )
                    payload_shifted = f"raw >> {offset + 1}"
                    swift_decode_lines += [
                        f"        let {var}: {inner}?",
                        f"        if ({shifted} & 1) == 0 {{",
                        f"            guard {inner}(truncatingIfNeeded: {payload_shifted}) == 0 else {{ return nil }}",
                        f"            {var} = nil",
                        "        } else {",
                        f"            {var} = {inner}(truncatingIfNeeded: {payload_shifted})",
                        "        }",
                    ]

            packed.append(f"((({expr}) : {carrier}) <<< ({offset} : {carrier}))" if offset else expr)
            swift_ctor_args.append(f"{field}: {var}")
            offset += width

        # Packing inside each match arm avoids allocating the intermediate Lean record.
        result_type = op["output"]["name"]
        params_str = " ".join(lean_params)
        fields_str = ", ".join(lean_fields)
        body_indent = "    " if fallible else "  "
        compute_body = [
            f"{body_indent}(show {{word : {carrier} // word = packScalar ({function} {{ {fields_str} }})}} from by",
            f"{body_indent}  unfold {function}",
            f"{body_indent}  try dsimp only",
            f"{body_indent}  first | (split <;> exact ⟨_, rfl⟩) | exact ⟨_, rfl⟩).val",
        ]
        lean += [
            f"namespace ParserProofs.Runtime.{feature}",
            f"@[inline] private def packScalar (result : {result_type}) : {carrier} :=",
            "  " + " ||| ".join(packed),
            f"@[export {symbol}_compute]",
            f"def scalar {params_str} : {carrier} :=",
        ]
        if fallible:
            match_exprs = ", ".join(expr for _, expr in fallible)
            some_pats = ", ".join(f"some {var}" for var, _ in fallible)
            none_pats = "none" if len(fallible) == 1 else ", ".join("_" for _ in fallible)
            lean.append(f"  match {match_exprs} with")
            lean.append(f"  | {some_pats} =>")
            lean.extend(compute_body)
            lean.append(f"  | {none_pats} => {SENTINEL[carrier]}")
        else:
            lean.extend(compute_body)
        lean.append(f"end ParserProofs.Runtime.{feature}")

        ctype = f"uint{WIDTH[carrier]}_t"
        args = ", ".join(c_params)
        names = ", ".join(c_names)
        c += [
            f"extern {ctype} {symbol}_compute({args});",
            f"{ctype} {symbol}({args}) {{",
            f"    if (!kswiftk_lean_bridge_prepare_thread()) return UINT{WIDTH[carrier]}_MAX;",
            f"    return {symbol}_compute({names});",
            "}",
        ]

        legacy = LEGACY_SCALAR_EXPORTS.get(function)
        if legacy is not None:
            legacy_symbol, legacy_inputs, legacy_output, legacy_ctype, legacy_failure = legacy
            legacy_bits, legacy_max = LEGACY_SCALAR_RETURN_TYPES[legacy_ctype]
            if (tuple(map(tuple, inputs)) != legacy_inputs
                    or tuple(map(tuple, outputs)) != (legacy_output,) or bits > legacy_bits):
                raise ValueError(f"legacy scalar ABI shape changed for {function}")
            condition = (f"result != UINT{WIDTH[carrier]}_MAX" if legacy_bits >= WIDTH[carrier]
                         else f"result <= {legacy_max}")
            c += [
                f"{legacy_ctype} {legacy_symbol}({args}) {{",
                f"    if (!kswiftk_lean_bridge_prepare_thread()) return {legacy_failure};",
                f"    {ctype} result = {symbol}_compute({names});",
                f"    return {condition} ? ({legacy_ctype})result : {legacy_failure};",
                "}",
            ]

        forward = LEGACY_SCALAR_FORWARD_EXPORTS.get(function)
        if forward is not None:
            legacy_symbol, legacy_compute, legacy_inputs, legacy_ctype, legacy_failure = forward
            if legacy is not None or tuple(map(tuple, inputs)) != legacy_inputs:
                raise ValueError(f"legacy scalar forwarding ABI shape changed for {function}")
            c += [
                f"extern {legacy_ctype} {legacy_compute}({args});",
                f"{legacy_ctype} {legacy_symbol}({args}) {{",
                f"    if (!kswiftk_lean_bridge_prepare_thread()) return {legacy_failure};",
                f"    return {legacy_compute}({names});",
                "}",
            ]

        types = ", ".join(swift_entry_types)
        members = ", ".join(swift_call_args)
        swift += [
            f"struct {feature}Scalar: Sendable {{",
            f"    private typealias Entry = @convention(c) ({types}) -> {carrier}",
            "    private let entry: Entry",
            "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
            f'        guard let address = resolve("{symbol}") else {{ return nil }}',
            "        entry = unsafeBitCast(address, to: Entry.self)",
            "    }",
            f"    func call(_ row: {feature}Input) -> {feature}Result? {{",
            f"        let raw = entry({members})",
            "        guard raw != .max else { return nil }",
        ] + swift_decode_lines + [
            f"        return {feature}Result(" + ", ".join(swift_ctor_args) + ")",
            "    }",
            "}",
        ]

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

    helper_lines = []
    if decode_enum_helpers or decode_opt_enum_helpers:
        helper_lines.append("namespace ParserProofs.Runtime.TypedScalarHelpers")
        for (enum_name, carrier_in), (helper, cases) in decode_enum_helpers.items():
            qname = lean_qualified_name(enum_name)
            helper_lines.append(f"def {helper} : {carrier_in} → Option {qname}")
            for idx, case in enumerate(cases):
                helper_lines.append(f"  | {idx} => some {lean_ctor_name(enum_name, case)}")
            helper_lines.append("  | _ => none")
        for (enum_name, carrier_in), (helper, cases) in decode_opt_enum_helpers.items():
            qname = lean_qualified_name(enum_name)
            helper_lines.append(f"def {helper} : {carrier_in} → Option (Option {qname})")
            helper_lines.append("  | 0 => some none")
            for idx, case in enumerate(cases):
                helper_lines.append(f"  | {idx + 1} => some (some {lean_ctor_name(enum_name, case)})")
            helper_lines.append("  | _ => none")
        helper_lines.append("end ParserProofs.Runtime.TypedScalarHelpers")

    lean_imports = [f"import {module}" for module in sorted(imports, reverse=True)]
    (out / "TypedScalar.lean").write_text("\n".join(lean_imports + helper_lines + lean) + "\n")
    (out / "TypedScalar.c").write_text("\n".join(c) + "\n")
    (out / "Scalar.swift").write_text("\n".join(swift) + "\n")
