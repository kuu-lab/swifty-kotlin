"""Generate fixed-record bindings from Lean's elaborated function and field types."""
from collections import Counter
import hashlib
import json
import re
import sys
from pathlib import Path
from typing import Callable, NamedTuple, Optional

from FieldTypes import (
    collect_enums,
    enum_raw_type,
    field_word_width,
    is_enum,
    is_option,
    lean_ctor_name,
    lean_ident,
    lean_qualified_name,
    register_enum,
    render_swift_enums,
    swift_enum_type,
    swift_ident,
    swift_type_name,
)
from Scalar import generate_scalars


SCAN_INPUT_TYPES = ("ByteArray", "Array UInt64", "List Nat")
# Keep other operations on the scalar output path until their real workload
# warrants a bulk writer. This is a transport choice, not part of the v1 layout
# or the operation's hashed signature.
BULK_WORD_SCAN_OUTPUTS = {
    "ParserProofs.Runtime.CompactMetadataStrings.run",
    "ParserProofs.Runtime.DeflateHuffman.run",
    "ParserProofs.Runtime.SourceLineStarts.run",
    "ParserProofs.Runtime.TypeDisplayPlan.run",
}

# A migrated typed operation may still have an already-shipped raw word-plan
# entry. Generate that compatibility wrapper using the original compute
# export, so its input framing and return conventions remain unchanged.
LEGACY_WORD_PLAN_EXPORTS = {
    "ParserProofs.Runtime.ClassRefReceiverNullabilityFFI.run": (
        "kswiftk_lean_parser_class_ref_receiver_nullability",
        "kswiftk_lean_class_ref_receiver_nullability_compute",
    ),
    "ParserProofs.Runtime.WasmBoxUnboxFFI.run": (
        "kswiftk_lean_parser_wasm_box_unbox_classify",
        "kswiftk_lean_wasm_box_unbox_classify",
    ),
    "ParserProofs.Runtime.CollectionLiteralOfFFI.run": (
        "kswiftk_lean_parser_collection_literal_of_targets",
        "kswiftk_lean_collection_literal_of_targets",
    ),
    "ParserProofs.Runtime.WasmMemberThunkFFI.run": (
        "kswiftk_lean_parser_wasm_member_thunk",
        "kswiftk_lean_wasm_member_thunk_compute",
    ),
    "ParserProofs.Runtime.WasmModuleSectionsFFI.run": (
        "kswiftk_lean_parser_wasm_module_sections",
        "kswiftk_lean_wasm_module_sections_compute",
    ),
}


def mask_swift_comments(source):
    """Remove comments from enum discovery without treating string text as comments."""
    token = re.compile(r'//|/\*|(?P<hashes>\#*)(?P<quote>"""|")')
    block = re.compile(r'/\*|\*/')
    parts = []
    pos = 0
    while match := token.search(source, pos):
        parts.append(source[pos:match.start()])
        end = match.end()
        if match[0] == "//":
            newline = source.find("\n", end)
            end = len(source) if newline < 0 else newline
        elif match[0] == "/*":
            depth = 1
            while depth:
                marker = block.search(source, end)
                if marker is None:
                    raise ValueError("unterminated Swift block comment")
                end = marker.end()
                depth += 1 if marker[0] == "/*" else -1
        else:
            hashes = match["hashes"]
            terminator = match["quote"] + hashes
            escape = "\\" + hashes
            # Skip escaped characters before deciding whether a quote closes
            # the string (also for raw strings and multiline literals).
            while end < len(source):
                if source.startswith(escape, end):
                    end += len(escape) + 1
                elif source.startswith(terminator, end):
                    end += len(terminator)
                    break
                else:
                    end += 1
            parts.append(source[match.start():end])
            pos = end
            continue
        parts.append("".join("\n" if char == "\n" else " " for char in source[match.start():end]))
        pos = end
    parts.append(source[pos:])
    return "".join(parts)


def swift_enum_case_lines(source, name):
    source = mask_swift_comments(source)
    declaration = re.search(rf"\benum\s+{re.escape(name)}\b[^\{{]*\{{", source)
    if declaration is None:
        raise ValueError(f"missing Swift enum {name}")
    opening = source.find("{", declaration.start())
    depth = 0
    closing = None
    for index in range(opening, len(source)):
        if source[index] == "{":
            depth += 1
        elif source[index] == "}":
            depth -= 1
            if depth == 0:
                closing = index
                break
    if closing is None:
        raise ValueError(f"unterminated Swift enum {name}")
    body = source[opening + 1:closing]
    case_lines = []
    depth = 0
    for line in body.splitlines():
        code = line
        if depth == 0 and re.match(r"\s*case\b", code):
            case_lines.append(code)
        for character in code:
            if character == "{":
                depth += 1
            elif character == "}":
                depth -= 1
    return case_lines


def parse_swift_enum_cases(source, name, max_value=255):
    case_lines = swift_enum_case_lines(source, name)
    cases = []
    next_value = 0
    for line in case_lines:
        normalized = line.replace(chr(96), "").strip()[len("case"):]
        for member in normalized.split(","):
            match = re.fullmatch(r"\s*([A-Za-z_]\w*)\s*(?:=\s*(\d+))?\s*", member)
            if match is None:
                raise ValueError(f"expected integer-valued cases in {name}: {member.strip()}")
            value = int(match.group(2)) if match.group(2) is not None else next_value
            cases.append((match.group(1), value))
            next_value = value + 1
    names = [case for case, _ in cases]
    values = [value for _, value in cases]
    if not cases or len(set(names)) != len(names) or len(set(values)) != len(values):
        raise ValueError(f"enum {name} must have unique cases and values")
    if len(cases) > max_value + 1 or any(value < 0 or value > max_value for value in values):
        raise ValueError(f"enum {name} exceeds its transport range")
    return cases


def parse_swift_enum_case_names(source, name):
    case_lines = [code.strip()[len("case"):] for code in swift_enum_case_lines(source, name)]
    names = []
    for line in case_lines:
        member_start = 0
        paren_depth = 0
        members = []
        for index, character in enumerate(line):
            if character == "(":
                paren_depth += 1
            elif character == ")":
                paren_depth -= 1
            elif character == "," and paren_depth == 0:
                members.append(line[member_start:index])
                member_start = index + 1
        members.append(line[member_start:])
        for member in members:
            match = re.match(r"\s*`?([A-Za-z_]\w*)`?", member)
            if match is None:
                raise ValueError(f"expected Swift enum case name in {name}: {member.strip()}")
            names.append(match.group(1))
    if not names or len(set(names)) != len(names):
        raise ValueError(f"Swift enum {name} must have unique cases")
    return names


NATIVE_NAME_SYMBOL_CODES = {
    "package": "N",
    "class": "C",
    "interface": "I",
    "object": "O",
    "enumClass": "E",
    "annotationClass": "A",
    "typeAlias": "T",
    "function": "F",
    "constructor": "K",
    "property": "P",
    "field": "D",
    "backingField": "BF",
    "typeParameter": "Y",
    "valueParameter": "V",
    "local": "L",
    "label": "B",
}

NATIVE_NAME_DECL_CODES = {"automatic": "", "getter": "G", "setter": "S"}
KCALLABLE_VISIBILITY_CODES = {"public": 0, "protected": 1, "internal": 2, "private": 3}
TYPE_SIGNATURE_PRIMITIVE_CODES = {
    "boolean": "Z",
    "char": "C",
    "int": "I",
    "long": "J",
    "uint": "UI",
    "ulong": "UJ",
    "ubyte": "UB",
    "ushort": "US",
    "byte": "B",
    "short": "S",
    "float": "F",
    "double": "D",
}
JVM_NUMERIC_KIND_CODES = {
    "int": 0,
    "long": 1,
    "float": 2,
    "double": 3,
    "boolean": 4,
    "byte": 5,
    "short": 6,
    "char": 7,
    "uint": 8,
    "ulong": 9,
    "ubyte": 10,
    "ushort": 11,
    "unit": 12,
}
BINARY_OPERATOR_CODES = {
    "add": 1,
    "subtract": 2,
    "multiply": 3,
    "divide": 4,
    "modulo": 5,
    "equal": 6,
    "notEqual": 7,
    "identityEqual": 8,
    "notIdentityEqual": 9,
    "lessThan": 10,
    "lessOrEqual": 11,
    "greaterThan": 12,
    "greaterOrEqual": 13,
    "logicalAnd": 14,
    "logicalOr": 15,
    "elvis": 16,
    "rangeTo": 17,
    "rangeUntil": 18,
    "downTo": 19,
    "step": 20,
    "bitwiseAnd": 21,
    "bitwiseOr": 22,
    "bitwiseXor": 23,
    "shl": 24,
    "shr": 25,
    "ushr": 26,
}


def lean_constant(prefix, name):
    return prefix + name[0].upper() + name[1:]


def swift_case(name):
    return f"`{name}`" if name in {"class", "public", "private", "internal"} else name


def swift_enum_return_property(type_name, property_name, return_type, cases, default=None):
    lines = [f"extension {type_name} {{", f"    var {property_name}: {return_type} {{", "        switch self {"]
    lines.extend(f"        case .{swift_case(name)}: return {value}" for name, value in cases)
    if default is not None:
        lines.append(f"        default: return {default}")
    lines += ["        }", "    }", "}"]
    return lines


def generate_enum_codes(
    symbol_kind_source, visibility_source, primitive_type_source, native_name_source, annotation_source,
    parser_source, annotation_member_type_source, jvm_value_type_source, binary_op_source, nullability_source, out
):
    symbol_kinds = parse_swift_enum_cases(symbol_kind_source.read_text(), "SymbolKind")
    visibilities = parse_swift_enum_cases(visibility_source.read_text(), "Visibility")
    primitive_types = parse_swift_enum_cases(primitive_type_source.read_text(), "PrimitiveType")
    nullabilities = parse_swift_enum_cases(nullability_source.read_text(), "Nullability")
    native_decl_kinds = parse_swift_enum_cases(
        native_name_source.read_text(), "MangledDeclKind", max_value=0xFFFFFFFFFFFFFFFF
    )
    annotation_shapes = parse_swift_enum_cases(annotation_source.read_text(), "AnnotationNodeShape")
    annotation_symbol_kinds = parse_swift_enum_cases(
        annotation_source.read_text(), "AnnotationNodeSymbolKindCode", max_value=15
    )
    annotation_member_type_kinds = parse_swift_enum_cases(
        annotation_member_type_source.read_text(), "AnnotationMemberTypeNodeKind"
    )
    jvm_value_type_names = set(parse_swift_enum_case_names(jvm_value_type_source.read_text(), "JVMValueType"))
    binary_operators = parse_swift_enum_case_names(binary_op_source.read_text(), "BinaryOp")
    parser_text = parser_source.read_text()
    annotation_categories = parse_swift_enum_cases(parser_text, "AnnotationDeclCategory")
    annotation_targets = parse_swift_enum_cases(parser_text, "AnnotationUseSiteTargetCode")
    annotation_sites = parse_swift_enum_cases(parser_text, "ExplicitAnnotationUsageSite")
    token_codes = parse_swift_enum_cases(parser_text, "TokenCode")
    symbol_names = {name for name, _ in symbol_kinds}
    if symbol_names != set(NATIVE_NAME_SYMBOL_CODES):
        raise ValueError("native name symbol-code table must cover every SymbolKind case exactly once")
    native_decl_names = {name for name, _ in native_decl_kinds}
    if native_decl_names != set(NATIVE_NAME_DECL_CODES):
        raise ValueError("native name declaration-code table must cover every declaration-kind case exactly once")
    visibility_names = {name for name, _ in visibilities}
    if visibility_names != set(KCALLABLE_VISIBILITY_CODES):
        raise ValueError("KCallable visibility-code table must cover every Visibility case exactly once")
    if {name for name, _ in primitive_types} != set(TYPE_SIGNATURE_PRIMITIVE_CODES):
        raise ValueError("type-signature primitive-code table must cover every PrimitiveType case exactly once")
    if {name for name, _ in nullabilities} != {"nonNull", "nullable", "platformType"}:
        raise ValueError("nullability codes must cover every Nullability case exactly once")
    if jvm_value_type_names != set(JVM_NUMERIC_KIND_CODES) | {"string", "unsignedArray", "reference"}:
        raise ValueError("JVM numeric-kind codes must account for every JVMValueType case")
    if set(binary_operators) != set(BINARY_OPERATOR_CODES):
        raise ValueError("binary-operator codes must cover every BinaryOp case exactly once")
    for table_name, codes in (
        ("native name symbol-code", NATIVE_NAME_SYMBOL_CODES),
        ("native name declaration-code", NATIVE_NAME_DECL_CODES),
        ("KCallable visibility-code", KCALLABLE_VISIBILITY_CODES),
        ("type-signature primitive-code", TYPE_SIGNATURE_PRIMITIVE_CODES),
        ("binary-operator code", BINARY_OPERATOR_CODES),
    ):
        if len(set(codes.values())) != len(codes):
            raise ValueError(f"{table_name} values must be unique")
    if not {name for name, _ in annotation_symbol_kinds} <= symbol_names | {"other"}:
        raise ValueError("annotation symbol-kind codes must match SymbolKind cases")
    annotation_other_code = dict(annotation_symbol_kinds).get("other")
    if annotation_other_code is None:
        raise ValueError("annotation symbol-kind codes must define the fallback case")
    out.mkdir(parents=True, exist_ok=True)
    lean = ["namespace ParserProofs.GeneratedEnumCodes"]
    swift = []
    generated_swift_enums = (
        ("symbolKind", symbol_kinds, "SymbolKind", "UInt8"),
        ("swiftVisibility", visibilities, "Visibility", "UInt8"),
        ("primitiveType", primitive_types, "PrimitiveType", "UInt8"),
        ("nullability", nullabilities, "Nullability", "UInt8"),
        ("nativeNameManglingDeclKind", native_decl_kinds, "MangledDeclKind", "UInt64"),
        ("annotationDeclCategory", annotation_categories, "LeanParser.AnnotationDeclCategory", "UInt8"),
        ("annotationUseSiteTarget", annotation_targets, "LeanParser.AnnotationUseSiteTargetCode", "UInt8"),
        ("annotationUseSite", annotation_sites, "LeanParser.ExplicitAnnotationUsageSite", "UInt8"),
        ("annotationMemberTypeNodeKind", annotation_member_type_kinds, "AnnotationMemberTypeNodeKind", "UInt8"),
    )
    for prefix, cases, type_name, ordinal_type in generated_swift_enums:
        for name, value in cases:
            lean.append(f"def {lean_constant(prefix, name)} : Nat := {value}")
        swift.extend(swift_enum_return_property(type_name, "transportOrdinal", ordinal_type, cases))
        if type_name == "Nullability":
            swift += ["extension Nullability {", "    static func fromTransportOrdinal(_ ordinal: UInt8) -> Nullability? {", "        switch ordinal {"]
            swift.extend(f"        case {value}: .{name}" for name, value in cases)
            swift += ["        default: nil", "        }", "    }", "}"]

    swift.extend(swift_enum_return_property("SymbolKind", "nativeNameManglingCodeByteCount", "Int",
        ((name, len(NATIVE_NAME_SYMBOL_CODES[name].encode('utf-8'))) for name, _ in symbol_kinds)))
    swift.extend(swift_enum_return_property("Visibility", "kCallableOrdinal", "Int",
        ((name, KCALLABLE_VISIBILITY_CODES[name]) for name, _ in visibilities)))
    swift.extend(swift_enum_return_property("SymbolKind", "annotationNodeSymbolKindCode", "UInt64",
        ((name, value) for name, value in annotation_symbol_kinds if name != "other"),
        default=annotation_other_code))
    scope_owner_codes = {
        "package": 0, "class": 1, "interface": 1, "object": 1, "enumClass": 1,
        "annotationClass": 1, "typeAlias": 2, "function": 0, "constructor": 0,
        "property": 0, "field": 0, "backingField": 0, "typeParameter": 0,
        "valueParameter": 0, "local": 0, "label": 0,
    }
    if symbol_names != set(scope_owner_codes):
        raise ValueError("type-annotation owner-code table must cover every SymbolKind case exactly once")
    swift.extend(swift_enum_return_property("SymbolKind", "typeAnnotationScopeOwnerCode", "UInt64",
        ((name, scope_owner_codes[name]) for name, _ in symbol_kinds)))
    for name, symbol in (("other", "package"), ("nominal", "class"), ("typeAlias", "typeAlias")):
        code = scope_owner_codes[symbol]
        lean.append(f"def {lean_constant('typeAnnotationScopeOwner', name)} : Nat := {code}")
    swift += ["extension PrimitiveType {", "    var typeSignatureOrdinal: UInt8 {", "        switch self {"]
    swift.extend(
        f"        case .{name}: return {ordinal}"
        for ordinal, name in enumerate(TYPE_SIGNATURE_PRIMITIVE_CODES)
    )
    swift += ["        }", "    }", "}"]
    swift += ["extension JVMValueType {", "    var leanNumericConversionCode: UInt8? {", "        switch self {"]
    swift.extend(
        f"        case .{name}: return {value}" for name, value in JVM_NUMERIC_KIND_CODES.items()
    )
    swift += ["        default: return nil", "        }", "    }", "    static func fromLeanNumericConversionCode(_ code: UInt8) -> JVMValueType? {", "        switch code {"]
    swift.extend(
        f"        case {value}: .{name}" for name, value in JVM_NUMERIC_KIND_CODES.items()
    )
    swift += ["        default: nil", "        }", "    }", "}"]
    swift += ["extension BinaryOp {", "    var leanCode: UInt8 {", "        switch self {"]
    swift.extend(f"        case .{name}: {BINARY_OPERATOR_CODES[name]}" for name in binary_operators)
    swift += ["        }", "    }", "    init?(leanCode: UInt8) {", "        switch leanCode {"]
    swift.extend(
        f"        case {BINARY_OPERATOR_CODES[name]}: self = .{name}" for name in binary_operators
    )
    swift += ["        default: return nil", "        }", "    }", "}"]

    for name, value in annotation_shapes:
        lean.append(f"def {lean_constant('annotationNodeShape', name)} : Nat := {value}")
    for name, value in annotation_symbol_kinds:
        lean.append(f"def {lean_constant('annotationSymbolKind', name)} : Nat := {value}")
    lean.append("def nativeNameManglingSymbolCode : Nat → String")
    lean.extend(f"  | {value} => \"{NATIVE_NAME_SYMBOL_CODES[name]}\"" for name, value in symbol_kinds)
    lean.append("  | _ => \"B\"")
    lean.append("def nativeNameManglingDeclCode : Nat → String")
    lean.extend(f"  | {value} => \"{NATIVE_NAME_DECL_CODES[name]}\"" for name, value in native_decl_kinds)
    lean.append("  | _ => \"\"")
    lean.extend(f"def {lean_constant('primitiveType', name)}Tag : Nat := {value + 1}" for name, value in primitive_types)
    lean.append(f"def primitiveTypeMax : Nat := {max(value for _, value in primitive_types)}")
    lean.append("def typeSignaturePrimitiveCode : Nat → Option String")
    lean.extend(
        f"  | {ordinal} => some \"{code}\""
        for ordinal, code in enumerate(TYPE_SIGNATURE_PRIMITIVE_CODES.values())
    )
    lean.append("  | _ => none")
    lean += [
        "inductive JVMNumericKind where",
        *[f"  | {name}" for name in JVM_NUMERIC_KIND_CODES],
        "  deriving DecidableEq, Repr",
        "def JVMNumericKind.transportCode : JVMNumericKind → UInt8",
        *[f"  | .{name} => {value}" for name, value in JVM_NUMERIC_KIND_CODES.items()],
        "def JVMNumericKind.ofCode : UInt8 → Option JVMNumericKind",
        *[f"  | {value} => some .{name}" for name, value in JVM_NUMERIC_KIND_CODES.items()],
        "  | _ => none",
    ]
    lean.append("end ParserProofs.GeneratedEnumCodes")
    lean += [
        "namespace ParserProofs.BinaryOperators",
        "inductive BinaryOperator where",
        *[f"  | {name}" for name in binary_operators],
        "  deriving DecidableEq",
        "def operatorCode : BinaryOperator → Nat",
        *[f"  | .{name} => {BINARY_OPERATOR_CODES[name]}" for name in binary_operators],
        "end ParserProofs.BinaryOperators",
    ]
    lean += [
        "namespace TypeArguments.FFI",
        "inductive Kind where",
        *[f"  | {name}" for name, _ in token_codes],
        "  deriving DecidableEq, Repr",
        "def Kind.ofCode : Nat → Option Kind",
        *[f"  | {value} => some .{name}" for name, value in token_codes],
        "  | _ => none",
        "end TypeArguments.FFI",
    ]
    primitive_names = [name for name, _ in primitive_types]
    lean += [
        "namespace ParserProofs.IndexedLiteralExpectedType",
        "inductive PrimitiveKind where",
        *[f"  | {name}" for name in primitive_names],
        "  deriving DecidableEq, Repr",
        "def PrimitiveKind.tag : PrimitiveKind → Nat",
        *[f"  | .{name} => ParserProofs.GeneratedEnumCodes.{lean_constant('primitiveType', name)}Tag"
          for name in primitive_names],
        "def PrimitiveKind.ofTag : Nat → Option PrimitiveKind",
        *[f"  | {value + 1} => some .{name}" for name, value in primitive_types],
        "  | _ => none",
        "end ParserProofs.IndexedLiteralExpectedType",
    ]
    (out / "GeneratedEnumCodes.lean").write_text("\n".join(lean) + "\n")
    (out / "GeneratedEnumCodes.swift").write_text("\n".join(swift) + "\n")


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.NativeVTableRootABIFFI.run"] = (
    "kswiftk_lean_parser_native_vtable_root_abi",
    "kswiftk_lean_native_vtable_root_abi_compute",
)


LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.LibraryManifestSchemaFFI.run": (
        "kswiftk_lean_parser_library_manifest_schema",
        "kswiftk_lean_library_manifest_schema_compute",
    ),
    "ParserProofs.Runtime.LinkPhaseObjectSelectionFFI.run": (
        "kswiftk_lean_parser_link_phase_object_selection",
        "kswiftk_lean_link_phase_object_selection_compute",
    ),
})


def register_shard_enum(table, prefix, spec):
    return register_enum(table, spec["name"], prefix, spec)


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.DeclarationHashRangesFFI.run"] = (
    "kswiftk_lean_parser_declaration_hash_ranges",
    "kswiftk_lean_declaration_hash_ranges_compute",
)


def lean_word_decode_field(field_idx, typ, word_at, decode_enums, indent):
    if typ == "Bool":
        return [], f"({word_at(0)} == 1)"
    if typ == "UInt64":
        return [], word_at(0)
    if isinstance(typ, str):
        return [], f"{word_at(0)}.to{typ}"
    var = f"decoded_{field_idx}"
    if is_enum(typ):
        helper = register_shard_enum(decode_enums, "decodeEnum", typ)
        return [f"{indent}let some {var} := {helper} {word_at(0)} | return 0xffffffffffffffff"], var
    if is_option(typ):
        inner = typ["inner"]
        lines = [f"{indent}let {var} ← match {word_at(0)}, {word_at(1)} with",
                 f"{indent}  | 0, 0 => pure none"]
        if inner == "Bool":
            lines += [f"{indent}  | 1, 0 => pure (some false)",
                      f"{indent}  | 1, 1 => pure (some true)"]
        elif inner == "UInt64":
            lines.append(f"{indent}  | 1, raw => pure (some raw)")
        elif isinstance(inner, str):
            lines.append(f"{indent}  | 1, raw => pure (some raw.to{inner})")
        elif is_enum(inner):
            helper = register_shard_enum(decode_enums, "decodeEnum", inner)
            lines += [f"{indent}  | 1, raw =>",
                      f"{indent}    match {helper} raw with",
                      f"{indent}    | some value => pure (some value)",
                      f"{indent}    | none => return 0xffffffffffffffff"]
        else:
            raise ValueError(f"unsupported Option inner type: {inner}")
        lines.append(f"{indent}  | _, _ => return 0xffffffffffffffff")
        return lines, var
    raise ValueError(f"unsupported input field type: {typ}")


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.NativeAssignmentTargetsFFI.run"] = (
    "kswiftk_lean_parser_native_assignment_targets",
    "kswiftk_lean_native_assignment_targets_compute",
)


LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.InlineCopyTargetTypeUpdateFFI.run": (
        "kswiftk_lean_parser_inline_copy_target_type_update",
        "kswiftk_lean_inline_copy_target_type_update_compute",
    ),
    "ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI.run": (
        "kswiftk_lean_parser_inline_primitive_invoke_results",
        "kswiftk_lean_inline_primitive_invoke_results_compute",
    ),
})


def lean_word_encode_field(field, typ, idx_at, encode_enums, indent):
    lean_f = lean_ident(field)
    if typ == "Bool":
        return [f"{indent}writeWord ctx {idx_at(0)} (if result.{lean_f} then 1 else 0)"]
    if typ == "UInt64":
        return [f"{indent}writeWord ctx {idx_at(0)} result.{lean_f}"]
    if typ == "Nat":
        return [
            f"{indent}if result.{lean_f} >= 2^64 then return 0xffffffffffffffff",
            f"{indent}writeWord ctx {idx_at(0)} result.{lean_f}.toUInt64",
        ]
    if isinstance(typ, str):
        return [f"{indent}writeWord ctx {idx_at(0)} result.{lean_f}.toUInt64"]
    if is_enum(typ):
        helper = register_shard_enum(encode_enums, "encodeEnum", typ)
        return [f"{indent}writeWord ctx {idx_at(0)} ({helper} result.{lean_f})"]
    if is_option(typ):
        inner = typ["inner"]
        lines = [
            f"{indent}match result.{lean_f} with",
            f"{indent}| none =>",
            f"{indent}  writeWord ctx {idx_at(0)} 0",
            f"{indent}  writeWord ctx {idx_at(1)} 0",
            f"{indent}| some value =>",
            f"{indent}  writeWord ctx {idx_at(0)} 1",
        ]
        if inner == "Bool":
            lines.append(f"{indent}  writeWord ctx {idx_at(1)} (if value then 1 else 0)")
        elif inner == "UInt64":
            lines.append(f"{indent}  writeWord ctx {idx_at(1)} value")
        elif inner == "Nat":
            lines.append(f"{indent}  if value >= 2^64 then return 0xffffffffffffffff")
            lines.append(f"{indent}  writeWord ctx {idx_at(1)} value.toUInt64")
        elif isinstance(inner, str):
            lines.append(f"{indent}  writeWord ctx {idx_at(1)} value.toUInt64")
        elif is_enum(inner):
            helper = register_shard_enum(encode_enums, "encodeEnum", inner)
            lines.append(f"{indent}  writeWord ctx {idx_at(1)} ({helper} value)")
        else:
            raise ValueError(f"unsupported Option inner type: {inner}")
        return lines
    raise ValueError(f"unsupported output field type: {typ}")


# These scans receive potentially large packed byte arrays (Kotlin metadata
# and complete source files). Keep the v1 frame and exported keys unchanged.
BULK_BYTE_SCAN_INPUTS = {
    "ParserProofs.Runtime.CompactMetadataStrings.run",
    "ParserProofs.Runtime.JSONRPCFrame.run",
    "ParserProofs.Runtime.KotlinMetadataD1Decode.run",
    "ParserProofs.Runtime.SourceLineStarts.run",
    "ParserProofs.Runtime.TypeDisplayPlan.run",
}


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.ExternalCalleeNamesFFI.run"] = (
    "kswiftk_lean_parser_callee_max_argument_counts",
    "kswiftk_lean_callee_max_argument_counts_compute",
)


LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.CollectionFallbackElementFFI.run": (
        "kswiftk_lean_parser_collection_fallback_element",
        "kswiftk_lean_collection_fallback_element_compute",
    ),
    "ParserProofs.Runtime.SourceBackedFlatMapOverloadTyped.run": (
        "kswiftk_lean_parser_source_backed_flat_map_overload",
        "kswiftk_lean_source_backed_flat_map_overload_compute",
    ),
})


def lean_decode_inputs(fields, word_at, decode_enums, indent):
    lines, assigns, offset = [], [], 0
    for field_idx, (field, typ) in enumerate(fields):
        prelude, value = lean_word_decode_field(
            field_idx, typ, lambda delta, b=offset: word_at(b + delta), decode_enums, indent
        )
        lines.extend(prelude)
        assigns.append(f"{lean_ident(field)} := {value}")
        offset += field_word_width(typ)
    return lines, assigns


def lean_encode_outputs(fields, index_at, encode_enums, indent):
    lines, offset = [], 0
    for field, typ in fields:
        lines.extend(lean_word_encode_field(
            field, typ, lambda delta, b=offset: index_at(b + delta), encode_enums, indent
        ))
        offset += field_word_width(typ)
    return lines, offset


def lean_single_row_result(function, outputs, field_assigns, encode_enums, has_array, bulk_array=False):
    lean = [f"  let result := {function} {{"]
    lean.extend(f"    {assign}" for assign in field_assigns)
    lean.append("  }")
    fixed_out = outputs[:-1] if has_array else outputs
    encoded, out_offset = lean_encode_outputs(
        fixed_out, lambda offset: f"({offset} : UInt64)", encode_enums, "  "
    )
    lean.extend(encoded)
    if has_array:
        afield = lean_ident(outputs[-1][0])
        lean.append(f"  let outCount := result.{afield}.size")
        if bulk_array:
            lean.append(f"  writeWords ctx {out_offset} result.{afield}")
        else:
            lean.append("  for j in [0:outCount] do")
            lean.append(f"    writeWord ctx ({out_offset} + j).toUInt64 (result.{afield}.getD j 0)")
        lean.append(f"  return (({out_offset} + outCount) : Nat).toUInt64")
    else:
        lean.append(f"  return ({out_offset} : UInt64)")
    return lean


def has_trailing_word_array(inputs):
    """A packed byte span followed by words that occupy the rest of the request."""
    return len(inputs) == 2 and inputs[0][1] == "ByteArray" and inputs[1][1] == "Array UInt64"


def lean_scan_operation(function, inputs, outputs, key, decode_enums, encode_enums):
    """Single-row word operation whose first input field is a variable-length
    sequence (ByteArray, Array UInt64 or List Nat).

    Layout: word 1 is the element count, then the data words (packed
    little-endian for bytes, verbatim for UInt64), then each remaining fixed
    field (1 word for scalars/enums, 2 words for Option). A single trailing
    word array after a byte span consumes the remainder without a count."""
    trailing_words = has_trailing_word_array(inputs)
    fixed = [] if trailing_words else inputs[1:]
    fixed_in_words = sum(field_word_width(typ) for _, typ in fixed)
    byte_field, byte_type = inputs[0]
    wordlist = byte_type != "ByteArray"
    if function in BULK_BYTE_SCAN_INPUTS:
        if byte_type != "ByteArray":
            raise ValueError(f"bulk byte input requires ByteArray, not {byte_type}")
        decode = ["    let byteArray := readBytes ctx 2 byteCount.toUInt64"]
    elif byte_type == "List Nat":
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
    size_check = "<" if trailing_words else "!="
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            "  let byteCount := (readWord ctx 1).toNat",
            f"  let packedWords := {packed}",
            f"  if size.toNat {size_check} 2 + packedWords + {fixed_in_words} then return 0xffffffffffffffff"] + [line[2:] for line in decode]

    field_assigns = [f"{lean_ident(byte_field)} := " + ("values" if byte_type == "List Nat" else "byteArray")]
    if trailing_words:
        lean.extend([
            "  let start := 2 + packedWords",
            "  let mut tail : Array UInt64 := Array.mkEmpty (size.toNat - start)",
            "  for j in [start:size.toNat] do",
            "    tail := tail.push (readWord ctx j.toUInt64)",
        ])
        field_assigns.append(f"{lean_ident(inputs[1][0])} := tail")
    prelude, fixed_assigns = lean_decode_inputs(
        fixed, lambda offset: f"(readWord ctx (2 + packedWords + {offset}).toUInt64)", decode_enums, "  "
    )
    lean.extend(prelude)
    field_assigns.extend(fixed_assigns)

    array_out = [typ == "Array UInt64" for _, typ in outputs]
    if any(array_out):
        if sum(array_out) != 1 or not array_out[-1]:
            raise ValueError(f"Array UInt64 output must be the only array output and come last in {function}")
    return lean + lean_single_row_result(
        function, outputs, field_assigns, encode_enums, any(array_out),
        bulk_array=function in BULK_WORD_SCAN_OUTPUTS,
    )


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.JVMAnnotationProxyOrder.run"] = (
    "kswiftk_lean_parser_jvm_annotation_proxy_order",
    "kswiftk_lean_jvm_annotation_proxy_order_compute",
)


def lean_fixed_variable_operation(function, inputs, outputs, key, decode_enums, encode_enums):
    """Single-row word operation with fixed inputs and a trailing Array UInt64
    output. Layout: words 1..in_words are the fixed inputs; the output is the
    fixed output fields followed by the array elements, returning the total
    written count."""
    in_words = sum(field_word_width(typ) for _, typ in inputs)
    array_out = [typ == "Array UInt64" for _, typ in outputs]
    if sum(array_out) != 1 or not array_out[-1]:
        raise ValueError(f"Array UInt64 output must be the only array output and come last in {function}")
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            f"  if size.toNat != 1 + {in_words} then return 0xffffffffffffffff"]
    prelude, field_assigns = lean_decode_inputs(
        inputs, lambda offset: f"(readWord ctx (1 + {offset}).toUInt64)", decode_enums, "  "
    )
    lean.extend(prelude)
    return lean + lean_single_row_result(function, outputs, field_assigns, encode_enums, True)


def lean_operation(function, inputs, outputs, key, decode_enums, encode_enums):
    if any(typ == "List Nat" for _, typ in outputs):
        raise ValueError(f"List Nat is only supported as an input field in {function}")
    if any(isinstance(typ, str) and typ in SCAN_INPUT_TYPES for _, typ in inputs):
        variable = [typ for _, typ in inputs if isinstance(typ, str) and typ in SCAN_INPUT_TYPES]
        if not has_trailing_word_array(inputs) and (
            not (isinstance(inputs[0][1], str) and inputs[0][1] in SCAN_INPUT_TYPES) or len(variable) != 1
        ):
            raise ValueError(f"variable-length input must be the only such field and come first in {function}")
        return lean_scan_operation(function, inputs, outputs, key, decode_enums, encode_enums)
    if any(typ == "Array UInt64" for _, typ in outputs):
        return lean_fixed_variable_operation(function, inputs, outputs, key, decode_enums, encode_enums)
    ni = sum(field_word_width(typ) for _, typ in inputs)
    no = sum(field_word_width(typ) for _, typ in outputs)
    lean = [f"@[export kswiftk_typed_op_{key}]",
            f"def op_{key} (ctx : USize) (size : UInt64) : IO UInt64 := do",
            f"  if (size.toNat - 1) % {ni} != 0 then return 0xffffffffffffffff",
            f"  let count := (size.toNat - 1) / {ni}", "  for i in [0:count] do"]
    prelude, field_assigns = lean_decode_inputs(
        inputs, lambda offset: f"(readWord ctx (1 + i * {ni} + {offset}).toUInt64)", decode_enums, "    "
    )
    lean.extend(prelude)
    lean.append(f"    let result := {function} {{")
    lean.extend(f"      {assign}" for assign in field_assigns)
    lean.append("    }")
    encoded, _ = lean_encode_outputs(
        outputs, lambda offset: f"(i * {no} + {offset}).toUInt64", encode_enums, "    "
    )
    lean.extend(encoded)
    lean.append(f"  return (count * {no}).toUInt64")

    return lean


# This older ABI shipped without the parser_ prefix; retain that exact name.
LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.ArrayClassLiteralFFI.run"] = (
    "kswiftk_lean_array_class_literal",
    "kswiftk_lean_array_class_literal_compute",
)


LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.AndroidSDKPlatformFFI.run": (
        "kswiftk_lean_parser_android_sdk_platform",
        "kswiftk_lean_android_sdk_platform_compute",
    ),
    "ParserProofs.Runtime.AndroidXMLAttributeOrderFFI.run": (
        "kswiftk_lean_parser_android_xml_attribute_order",
        "kswiftk_lean_android_xml_attribute_order_compute",
    ),
})


def swift_word_encode_scalar(typ, expr):
    if typ == "Bool":
        return f"{expr} ? 1 : 0"
    if is_enum(typ):
        return f"UInt64({expr}.rawValue)"
    return f"UInt64({expr})"


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.RuntimeObjectDiscoveryFFI.run"] = (
    "kswiftk_lean_parser_runtime_object_discovery",
    "kswiftk_lean_runtime_object_discovery_compute",
)


def swift_encode_field(field, typ, write):
    swift_f = swift_ident(field)
    if is_option(typ):
        inner = typ["inner"]
        return [
            f"        if let value = self.{swift_f} {{",
            "            " + write(0, "1"),
            "            " + write(1, swift_word_encode_scalar(inner, "value")),
            "        } else {",
            "            " + write(0, "0"),
            "            " + write(1, "0"),
            "        }",
        ]
    return ["        " + write(0, swift_word_encode_scalar(typ, f"self.{swift_f}"))]


def swift_append_encode_field(field, typ):
    return swift_encode_field(field, typ, lambda _, value: f"words.append({value})")


LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.NativeJvmName.run": (
        "kswiftk_lean_parser_native_jvm_name",
        "kswiftk_lean_native_jvm_name_compute",
    ),
    "ParserProofs.Runtime.NativeCFunctionSymbol.run": (
        "kswiftk_lean_parser_native_c_function_symbol",
        "kswiftk_lean_native_c_function_symbol_compute",
    ),
})


def swift_buffer_encode_field(field, typ, offset):
    return swift_encode_field(
        field, typ, lambda index, value: f"words[start + {offset + index}] = {value}"
    )


def swift_decode_word_fields(outputs, fixed_out_words):
    lines = []
    args = []
    offset = 0
    for idx, (field, typ) in enumerate(outputs):
        var = f"decoded_{idx}"
        if typ == "Array UInt64":
            lines.append(
                f"        let {var} = (0 ..< max(0, written - {fixed_out_words})).map {{ words[start + {fixed_out_words} + $0] }}"
            )
            args.append(f"{field}: {var}")
            continue
        if typ == "Bool":
            lines.append(f"        let {var} = words[start + {offset}] == 1")
        elif typ in ("UInt64", "Nat"):
            lines.append(f"        let {var} = words[start + {offset}]")
        elif isinstance(typ, str):
            lines.append(f"        guard let {var} = {typ}(exactly: words[start + {offset}]) else {{ return nil }}")
        elif is_enum(typ):
            raw_type = enum_raw_type(len(typ["cases"]))
            enum_type = swift_enum_type(typ["name"])
            lines.append(
                f"        guard let raw_{idx} = {raw_type}(exactly: words[start + {offset}]),"
                f" let {var} = {enum_type}(rawValue: raw_{idx}) else {{ return nil }}"
            )
        elif is_option(typ):
            inner = typ["inner"]
            inner_swift = swift_type_name(inner)
            lines += [
                f"        let {var}: {inner_swift}?",
                f"        switch words[start + {offset}] {{",
                "        case 0:",
                f"            guard words[start + {offset + 1}] == 0 else {{ return nil }}",
                f"            {var} = nil",
                "        case 1:",
            ]
            if inner == "Bool":
                lines += [
                    f"            switch words[start + {offset + 1}] {{",
                    f"            case 0: {var} = false",
                    f"            case 1: {var} = true",
                    "            default: return nil",
                    "            }",
                ]
            elif inner in ("UInt64", "Nat"):
                lines.append(f"            {var} = words[start + {offset + 1}]")
            elif isinstance(inner, str):
                lines.append(
                    f"            guard let value = {inner}(exactly: words[start + {offset + 1}]) else {{ return nil }}"
                )
                lines.append(f"            {var} = value")
            elif is_enum(inner):
                raw_type = enum_raw_type(len(inner["cases"]))
                enum_type = swift_enum_type(inner["name"])
                lines.append(
                    f"            guard let raw = {raw_type}(exactly: words[start + {offset + 1}]),"
                    f" let value = {enum_type}(rawValue: raw) else {{ return nil }}"
                )
                lines.append(f"            {var} = value")
            else:
                raise ValueError(f"unsupported Option inner type: {inner}")
            lines += [
                "        default:",
                "            return nil",
                "        }",
            ]
        else:
            raise ValueError(f"unsupported output field type: {typ}")
        args.append(f"{field}: {var}")
        offset += field_word_width(typ)
    return lines, args


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.CallsInPlacePromotionFFI.run"] = (
    "kswiftk_lean_parser_calls_in_place_promotion",
    "kswiftk_lean_calls_in_place_promotion_compute",
)


def swift_records(name, inputs, outputs):
    swift = []
    for suffix, fields in (("Input", inputs), ("Result", outputs)):
        swift.append(f"struct {name}{suffix}: Equatable {{")
        swift.extend(f"    let {swift_ident(field)}: {swift_type_name(typ)}" for field, typ in fields)
        swift.append("}")
    return swift


def swift_single_row_operation(name, inputs, outputs, key, fixed, encode, has_array):
    fixed_out = outputs[:-1] if has_array else outputs
    fixed_out_words = sum(field_word_width(typ) for _, typ in fixed_out)
    output_width = fixed_out_words + (1 if has_array else 0)
    swift = swift_records(name, inputs, outputs)
    swift += [f"extension {name}Input: LeanScanRequest {{",
              f"    static let key: UInt64 = {key}",
              f"    static let outputWidth = {output_width}",
              "    func encodeInvocationWords() -> [UInt64] {"] + encode
    for field, typ in fixed:
        swift.extend(swift_append_encode_field(field, typ))
    decode_lines, args = swift_decode_word_fields(outputs, fixed_out_words)
    swift += ["        return words", "    }",
              f"    static var fixedOutputWidth: Int {{ {fixed_out_words} }}",
              f"    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int, written: Int) -> {name}Result? {{"]
    swift.extend(decode_lines)
    swift += [f"        return {name}Result(" + ", ".join(args) + ")", "    }", "}"]
    return swift


def swift_scan_operation(name, inputs, outputs, key):
    fixed = inputs[1:]
    fixed_in_words = sum(field_word_width(typ) for _, typ in fixed)
    has_array = any(typ == "Array UInt64" for _, typ in outputs)
    wordlist = inputs[0][1] != "ByteArray"
    first_field = swift_ident(inputs[0][0])
    if has_trailing_word_array(inputs):
        tail = swift_ident(inputs[1][0])
        encode = [f"        var words = Self.encodeByteInvocationWords(self.{first_field}, fixedWordCount: self.{tail}.count)",
                  f"        words.append(contentsOf: self.{tail})"]
        return swift_single_row_operation(name, inputs, outputs, key, [], encode, has_array)
    if wordlist:
        encode = ["        var words: [UInt64] = []",
                  f"        words.reserveCapacity(self.{first_field}.count + {2 + fixed_in_words})",
                  "        words.append(Self.key)",
                  f"        words.append(UInt64(self.{first_field}.count))",
                  f"        words.append(contentsOf: self.{first_field})"]
    elif name in {"SourceLineStarts", "CompactMetadataStrings"}:
        # These operations transport whole source files or metadata tables.
        # Leave other (often short Sema) request encoders unchanged.
        binding = "var" if fixed else "let"
        encode = [f"        {binding} words = Self.encodeByteInvocationWords(self.{first_field}, fixedWordCount: {fixed_in_words})"]
    else:
        encode = [f"        var words: [UInt64] = [Self.key, UInt64(self.{first_field}.count)]",
                  "        var index = 0",
                  f"        while index < self.{first_field}.count {{",
                  "            var word: UInt64 = 0",
                  "            var shift: UInt64 = 0",
                  f"            while index < self.{first_field}.count, shift < 64 {{",
                  f"                word |= UInt64(self.{first_field}[index]) << shift",
                  "                index += 1",
                  "                shift += 8",
                  "            }",
                  "            words.append(word)",
                  "        }"]
    return swift_single_row_operation(name, inputs, outputs, key, fixed, encode, has_array)


def swift_fixed_variable_operation(name, inputs, outputs, key):
    return swift_single_row_operation(
        name, inputs, outputs, key, inputs, ["        var words: [UInt64] = [Self.key]"], True
    )


# Preserve the shipped raw manifest-resolution word-plan export.
LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.ManifestResolutionFFI.run"] = (
    "kswiftk_lean_parser_manifest_resolution",
    "kswiftk_lean_manifest_resolution_compute",
)


LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI.run"] = (
    "kswiftk_lean_parser_reified_type_token_capture",
    "kswiftk_lean_reified_type_token_capture_compute",
)


def swift_operation(name, inputs, outputs, key):
    if key is None:
        return swift_records(name, inputs, outputs)
    if inputs and isinstance(inputs[0][1], str) and inputs[0][1] in SCAN_INPUT_TYPES:
        return swift_scan_operation(name, inputs, outputs, key)
    if any(typ == "Array UInt64" for _, typ in outputs):
        return swift_fixed_variable_operation(name, inputs, outputs, key)
    ni = sum(field_word_width(typ) for _, typ in inputs)
    no = sum(field_word_width(typ) for _, typ in outputs)
    swift = swift_records(name, inputs, outputs)
    swift += [f"extension {name}Input: LeanWordRequest {{",
              f"    static let key: UInt64 = {key}",
              f"    static let inputWidth = {ni}",
              f"    static let outputWidth = {no}",
              "    func encode(into words: UnsafeMutableBufferPointer<UInt64>, at start: Int) {"]
    offset = 0
    for field, typ in inputs:
        swift.extend(swift_buffer_encode_field(field, typ, offset))
        offset += field_word_width(typ)
    decode_lines, args = swift_decode_word_fields(outputs, no)
    swift += ["    }", f"    static func decode(_ words: UnsafeBufferPointer<UInt64>, at start: Int) -> {name}Result? {{"]
    swift.extend(decode_lines)
    swift += [f"        return {name}Result(" + ", ".join(args) + ")", "    }", "}"]
    return swift


# Keep both shipped raw KLIB compatibility exports, including the variable
# length success/failure wire conventions of the old manifest-version parser.
LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.KlibCompatibility.run": (
        "kswiftk_lean_parser_klib_compatibility",
        "kswiftk_lean_klib_compatibility_compute",
    ),
    "ParserProofs.Runtime.KlibManifestVersion.run": (
        "kswiftk_lean_parser_klib_manifest_version",
        "kswiftk_lean_klib_manifest_version_compute",
    ),
})

# The old table export has no input buffer. Preserve its exact two-argument
# prototype while new Swift callers use a typed length/distance request.
LEGACY_NULLARY_WORD_PLAN_EXPORTS = {
    "ParserProofs.Runtime.DeflateBackReferenceFFI.run": (
        "kswiftk_lean_parser_deflate_back_reference_tables",
        "kswiftk_lean_deflate_back_reference_tables_compute",
    ),
}

# A shipped array/scalar entry borrows a native Int buffer, whose length is
# the UInt8 count field plus one. Preserve that exact direct ABI on the hot
# path instead of allocating a framed word request on every Huffman symbol.
LEGACY_NAT_ARRAY_SCALAR_EXPORTS = {
    "ParserProofs.Runtime.DeflateHuffmanDecodeFFI.run": (
        "kswiftk_lean_parser_deflate_huffman_decode",
        "kswiftk_lean_deflate_huffman_decode_compute",
        "maxLength",
        (("counts", "List Nat"), ("word", "UInt64"), ("available", "UInt8"), ("maxLength", "UInt8")),
        (("encoded", "UInt64"),),
    ),
}


def legacy_nat_array_scalar_export(function, inputs, outputs):
    entry, compute, length_field, original_inputs, original_outputs = LEGACY_NAT_ARRAY_SCALAR_EXPORTS[function]
    if (tuple(map(tuple, inputs)) != original_inputs or tuple(map(tuple, outputs)) != original_outputs):
        raise ValueError(f"legacy native-int array/scalar export shape changed: {function}")
    array_field = inputs[0][0]
    scalar_fields = inputs[1:]
    c_params = [f"const intptr_t *{array_field}"] + [f"uint{typ[4:]}_t {field}" for field, typ in scalar_fields]
    c_args = ", ".join(field for field, _ in scalar_fields)
    c = [
        "",
        f"uint64_t {entry}({', '.join(c_params)}) {{",
        "    if (!kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;",
        f"    size_t count = (size_t){length_field} + 1;",
        "    lean_object *values = lean_alloc_array(count, count);",
        "    for (size_t i = 0; i < count; ++i) {",
        f"        lean_array_set_core(values, i, lean_usize_to_nat((size_t){array_field}[i]));",
        "    }",
        f"    return {compute}(values, {c_args});",
        "}",
    ]
    name = function.split(".")[-2]
    output = swift_ident(outputs[0][0])
    swift_fields = [f"{swift_ident(array_field)}: [Int]"] + [f"{swift_ident(field)}: {typ}" for field, typ in scalar_fields]
    swift_types = ["UnsafePointer<Int>"] + [typ for _, typ in scalar_fields]
    swift_args = ", ".join(swift_ident(field) for field, _ in scalar_fields)
    swift = [
        f"struct {name}Direct: Sendable {{",
        f"    private typealias Entry = @convention(c) ({', '.join(swift_types)}) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        f"    func call({', '.join(swift_fields)}) -> {name}Result? {{",
        f"        guard {swift_ident(array_field)}.count > Int({swift_ident(length_field)}) else {{ return nil }}",
        f"        let raw = {swift_ident(array_field)}.withUnsafeBufferPointer {{ entry($0.baseAddress!, {swift_args}) }}",
        "        guard raw != .max else { return nil }",
        f"        return {name}Result({output}: raw)",
        "    }",
        "}",
    ]
    return c, swift


# This narrow ABI preserves shipped synchronous borrowed-token
# transports. It does not materialize token arrays or pack them into words.
# The legacy symbol names are not derived from the Lean namespace name.
BORROWED_TOKEN_SCAN_EXPORTS = {
    "ParserProofs.Runtime.AnonymousFunctionStartFFI.contextParameterFunctionOffsetFrom": (
        "AnonymousFunctionStartFFIBorrowedTokenScan",
        "kswiftk_lean_parser_context_parameter_function_offset",
        "kswiftk_lean_context_parameter_function_offset",
    ),
    "ParserProofs.Runtime.CompoundAssignmentFFI.scanFFI": (
        "CompoundAssignmentFFIBorrowedTokenScan",
        "kswiftk_lean_parser_scan_compound_assignment",
        "kswiftk_lean_compound_assignment_scan",
    ),
}


# The start scanners have the same C/Swift function-pointer shape and can
# share one generated typed handle. Keep the initialization-failure sentinel
# per legacy export; IO failure still uses bridge_unpack_uint64 for all.
BORROWED_TOKEN_START_SCAN_EXPORTS = {
    "TypeArguments.FFI.annotationTypeArgumentEndFrom": (
        "annotationTypeArgumentEnd", "kswiftk_lean_parser_annotation_type_argument_end",
        "kswiftk_lean_annotation_type_argument_end", "UINT64_MAX",
    ),
    "TypeArguments.FFI.delegateSemicolonSpanFFI": (
        "delegateSemicolonSpan", "kswiftk_lean_parser_delegate_semicolon_span",
        "kswiftk_lean_delegate_semicolon_span", "0",
    ),
    "TypeArguments.FFI.constructorArgumentEndFFI": (
        "constructorArgumentEnd", "kswiftk_lean_parser_supertype_constructor_argument_end",
        "kswiftk_lean_supertype_constructor_argument_end", "0",
    ),
    "TypeArguments.FFI.scanSupertypeConstructorTailFFI": (
        "supertypeConstructorTail", "kswiftk_lean_parser_supertype_constructor_tail",
        "kswiftk_lean_supertype_constructor_tail", "0",
    ),
    "TypeArguments.FFI.topLevelSemicolonSpanFFI": (
        "topLevelSemicolonSpan", "kswiftk_lean_parser_top_level_semicolon_span",
        "kswiftk_lean_top_level_semicolon_span", "0",
    ),
}


def borrowed_token_start_handle():
    return [
        "struct BorrowedTokenStartScan: Sendable {",
        "    typealias Reader = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32",
        "    private typealias Entry = @convention(c) (UnsafeMutableRawPointer, Reader, Int, Int) -> UInt64",
        "    private let entry: Entry",
        "    fileprivate init?(resolve: (String) -> UnsafeMutableRawPointer?, symbol: String) {",
        "        guard let address = resolve(symbol) else { return nil }",
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ state: UnsafeMutableRawPointer, _ readToken: Reader, _ count: Int, _ start: Int) -> UInt64 {",
        "        entry(state, readToken, count, start)",
        "    }",
        "}",
    ]


# The remaining simple borrowed-token wrappers use the same state/read callback
# with extra machine-width parameters or the one pure UInt64 Lean result.
# Keep the existing parameter order, raw symbol names and result conventions.
BORROWED_TOKEN_EXTRA_SCAN_EXPORTS = {
    "TypeArguments.FFI.scanBalancedDelimiterFrom": (
        "BalancedDelimiterBorrowedTokenScan", "kswiftk_lean_parser_scan_balanced_delimiter",
        "kswiftk_lean_balanced_delimiter",
        (("start", "USize"), ("opening", "UInt8"), ("closing", "UInt8")),
        "IO UInt64", "UINT64_MAX",
    ),
    "TypeArguments.FFI.braceBodyFFI": (
        "BraceBodyBorrowedTokenScan", "kswiftk_lean_parser_brace_body",
        "kswiftk_lean_brace_body", (("start", "USize"), ("rewind", "USize")),
        "IO UInt64", "0",
    ),
    "TypeArguments.FFI.supertypeHeaderScanFFI": (
        "SupertypeHeaderBorrowedTokenScan", "kswiftk_lean_parser_scan_supertype_header",
        "kswiftk_lean_supertype_header",
        (("start", "USize"), ("limit", "USize"), ("mode", "UInt8"), ("operation", "UInt8")),
        "IO UInt64", "UINT64_MAX",
    ),
    "ParserProofs.Runtime.LocalNominalHeaderFFI.scan": (
        "LocalNominalHeaderBorrowedTokenScan", "kswiftk_lean_parser_local_nominal_header",
        "kswiftk_lean_local_nominal_header", (("start", "USize"),),
        "UInt64", "UINT64_MAX",
    ),
}


def borrowed_token_scan(op):
    function = op["function"]
    is_start = function in BORROWED_TOKEN_START_SCAN_EXPORTS
    result = "IO UInt64"
    if is_start:
        name, entry, compute, init_failure = BORROWED_TOKEN_START_SCAN_EXPORTS[function]
        extra = (("start", "USize"),)
    elif function in BORROWED_TOKEN_EXTRA_SCAN_EXPORTS:
        name, entry, compute, extra, result, init_failure = BORROWED_TOKEN_EXTRA_SCAN_EXPORTS[function]
    elif function in BORROWED_TOKEN_SCAN_EXPORTS:
        name, entry, compute = BORROWED_TOKEN_SCAN_EXPORTS[function]
        extra = ()
        init_failure = "UINT64_MAX"
    else:
        raise ValueError(f"unsupported borrowedTokenScan signature: {function}")
    if (set(op) != {"abi", "function", "parameters", "result"}
            or op.get("parameters") != ["USize", "USize"] + [kind for _, kind in extra]
            or op.get("result") != result):
        raise ValueError(f"unsupported borrowedTokenScan signature: {function}")
    c_types = {"USize": "size_t", "UInt8": "uint8_t"}
    swift_types = {"USize": "Int", "UInt8": "UInt8"}
    extra_parameter = "".join(f", {c_types[kind]} {field}" for field, kind in extra)
    extra_argument = "".join(f", {field}" for field, _ in extra)
    c = [
        "",
        f"uint64_t {entry}(void *state, read_token_fn read_token, size_t count{extra_parameter}) {{",
        "    if (!kswiftk_lean_bridge_prepare_thread()) {",
        f"        return {init_failure};",
        "    }",
        "    parser_callbacks callbacks = {.state = state, .read_token = read_token};",
    ]
    if result == "IO UInt64":
        c.extend([
            "    return kswiftk_lean_bridge_unpack_uint64(",
            f"        {compute}((size_t)&callbacks, count{extra_argument}));",
        ])
    else:
        c.append(f"    return {compute}((size_t)&callbacks, count{extra_argument});")
    c.append("}")
    if is_start:
        return c, [
            "extension BorrowedTokenStartScan {",
            f"    static func {name}(resolve: (String) -> UnsafeMutableRawPointer?) -> Self? {{",
            f'        Self(resolve: resolve, symbol: "{entry}")',
            "    }",
            "}",
        ]
    swift_parameter_types = "".join(f", {swift_types[kind]}" for _, kind in extra)
    swift_parameters = "".join(f", _ {field}: {swift_types[kind]}" for field, kind in extra)
    swift = [
        f"struct {name}: Sendable {{",
        "    typealias Reader = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32",
        f"    private typealias Entry = @convention(c) (UnsafeMutableRawPointer, Reader, Int{swift_parameter_types}) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        f"    func call(_ state: UnsafeMutableRawPointer, _ readToken: Reader, _ count: Int{swift_parameters}) -> UInt64 {{",
        f"        entry(state, readToken, count{extra_argument})",
        "    }",
        "}",
    ]
    return c, swift


# Explicit borrowed Unicode scalar transport. Preserve the existing public
# entry/callback names, context layout and thread/failure convention.
BORROWED_SCALAR_SCAN_EXPORTS = {
    "ParserProofs.Runtime.TemplateIdentifierScan.run": (
        "TemplateIdentifierBorrowedScalarScan", "kswiftk_lean_parser_template_identifier",
        "kswiftk_lean_template_identifier_run", "kswiftk_lean_template_scalar_at",
    ),
}


def borrowed_scalar_support():
    return [
        "",
        "typedef uint32_t (*kswiftk_classify_scalar_fn)(const uint8_t *, size_t);",
        "typedef struct {",
        "    const uint8_t *bytes;",
        "    size_t count;",
        "    kswiftk_classify_scalar_fn classify;",
        "} kswiftk_borrowed_scalar_input;",
        "static uint32_t kswiftk_borrowed_scalar_at(const kswiftk_borrowed_scalar_input *input, size_t index) {",
        "    if (index >= input->count) return 0;",
        "    uint8_t byte = input->bytes[index];",
        "    if (byte < 0x80) return byte;",
        "    return input->classify ? input->classify(input->bytes + index, input->count - index) : 0;",
        "}",
    ]


def borrowed_scalar_scan(op):
    function = op["function"]
    if (function not in BORROWED_SCALAR_SCAN_EXPORTS
            or set(op) != {"abi", "function", "parameters", "result"}
            or op.get("parameters") != ["USize", "USize", "UInt8"]
            or op.get("result") != "USize"):
        raise ValueError(f"unsupported borrowedScalarScan signature: {function}")
    name, entry, compute, callback = BORROWED_SCALAR_SCAN_EXPORTS[function]
    c = [
        "",
        f"uint32_t {callback}(size_t context, size_t index) {{",
        "    return kswiftk_borrowed_scalar_at((const kswiftk_borrowed_scalar_input *)context, index);",
        "}",
        f"size_t {entry}(const uint8_t *bytes, size_t count, uint8_t mode, kswiftk_classify_scalar_fn classify) {{",
        "    if (count == 0) return 0;",
        "    if (!bytes || !kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;",
        "    kswiftk_borrowed_scalar_input input = {.bytes = bytes, .count = count, .classify = classify};",
        f"    return {compute}((size_t)&input, count, mode);",
        "}",
    ]
    swift = [
        f"struct {name}: Sendable {{",
        "    typealias Classifier = @convention(c) (UnsafePointer<UInt8>, Int) -> UInt32",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt8>, Int, UInt8, Classifier) -> UInt",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ bytes: UnsafePointer<UInt8>, _ count: Int, _ mode: UInt8, _ classify: Classifier) -> UInt {",
        "        entry(bytes, count, mode, classify)",
        "    }",
        "}",
    ]
    return c, swift


def borrowed_event_callback(symbol, context, arguments, state_field, emit_field):
    declarations = ", ".join(f"{ctype} {name}" for ctype, name in arguments)
    values = ", ".join(name for _, name in arguments)
    return [
        f"lean_object *{symbol}(size_t context, {declarations}) {{",
        f"    const {context} *io = (const {context} *)context;",
        f"    io->{emit_field}(io->{state_field}, {values});",
        "    return lean_io_result_mk_ok(lean_box(0));",
        "}",
    ]


# Event scans share the same borrowed byte/scalar transport, adding only a
# caller-owned output context and bounded event callback. Existing ABI stays
# synchronous: the Lean IO result is consumed exactly once in the C entry.
BORROWED_SCALAR_EVENT_SCAN_EXPORTS = {
    "ParserProofs.Runtime.StringBodyScanFFI.compute": (
        "StringBodyBorrowedScalarEventScan", "kswiftk_lean_parser_string_body_scan",
        "kswiftk_lean_string_body_scan_compute", "kswiftk_lean_string_body_scan_byte_at",
        "kswiftk_lean_string_body_scan_scalar_at", "kswiftk_lean_string_body_scan_write",
    ),
}


def borrowed_scalar_event_scan(op):
    function = op["function"]
    if (function not in BORROWED_SCALAR_EVENT_SCAN_EXPORTS
            or set(op) != {"abi", "function", "parameters", "result"}
            or op.get("parameters") != ["USize", "USize"]
            or op.get("result") != "IO Unit"):
        raise ValueError(f"unsupported borrowedScalarEventScan signature: {function}")
    name, entry, compute, byte_at, scalar_at, write = BORROWED_SCALAR_EVENT_SCAN_EXPORTS[function]
    # The original context had bytes/count/classifier followed by output and
    # emit. A first-member scalar input retains exactly that layout.
    c = [
        "",
        "typedef void (*kswiftk_emit_scalar_event_fn)(void *, size_t, size_t, size_t);",
        "typedef struct {",
        "    kswiftk_borrowed_scalar_input input;",
        "    void *output;",
        "    kswiftk_emit_scalar_event_fn emit;",
        "} kswiftk_scalar_event_input;",
        f"uint8_t {byte_at}(size_t context, size_t index) {{",
        "    const kswiftk_scalar_event_input *io = (const kswiftk_scalar_event_input *)context;",
        "    return kswiftk_borrowed_byte_at(io->input.bytes, io->input.count, index, NULL);",
        "}",
        f"uint32_t {scalar_at}(size_t context, size_t index) {{",
        "    const kswiftk_scalar_event_input *io = (const kswiftk_scalar_event_input *)context;",
        "    return kswiftk_borrowed_scalar_at(&io->input, index);",
        "}",
        *borrowed_event_callback(write, "kswiftk_scalar_event_input",
                                 [("size_t", key) for key in ("kind", "start", "end")], "output", "emit"),
        f"int32_t {entry}(const uint8_t *bytes, size_t count, kswiftk_classify_scalar_fn classify, void *output, kswiftk_emit_scalar_event_fn emit) {{",
        "    if ((count != 0 && !bytes) || !emit || !kswiftk_lean_bridge_prepare_thread()) return 0;",
        "    kswiftk_scalar_event_input io = {.input = {.bytes = bytes, .count = count, .classify = classify},",
        "                                     .output = output, .emit = emit};",
        f"    lean_object *result = {compute}((size_t)&io, count);",
        "    bool success = lean_io_result_is_ok(result);",
        "    lean_dec_ref(result);",
        "    return success;",
        "}",
    ]
    swift = [
        f"struct {name}: Sendable {{",
        "    typealias Classifier = @convention(c) (UnsafePointer<UInt8>, Int) -> UInt32",
        "    typealias Emitter = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int) -> Void",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt8>?, Int, Classifier, UnsafeMutableRawPointer, Emitter) -> Int32",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ bytes: UnsafePointer<UInt8>?, _ count: Int, _ classify: Classifier, _ output: UnsafeMutableRawPointer, _ emit: Emitter) -> Int32 {",
        "        entry(bytes, count, classify, output, emit)",
        "    }",
        "}",
    ]
    return c, swift


# Synchronous borrowed host query. The entry owns neither caller state nor
# query; only the returned Lean IO result is owned by the entry.
BORROWED_QUERY_SCAN_EXPORTS = {
    "ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI.firstDiagnosticFrom": (
        "ConstructorInferenceScan", "kswiftk_lean_parser_constructor_inference_first_diagnostic",
        "kswiftk_lean_constructor_inference_first_diagnostic",
        "ParserProofs.Runtime.ConstructorInferenceDiagnosticFFI.read", "kswiftk_lean_constructor_inference_read",
        "constructorInference",
    ),
    "ParserProofs.Runtime.ListViewCheckContinuation.compute": (
        "ListViewCheckContinuationScan", "kswiftk_lean_parser_list_view_check_continuation",
        "kswiftk_lean_list_view_check_continuation_compute",
        "ParserProofs.Runtime.ListViewCheckContinuation.readWord", "kswiftk_lean_list_view_instruction_word",
        "listView",
    ),
    "ParserProofs.Runtime.NormalCompletionFFI.decideFFI": (
        "NormalCompletionScan", "kswiftk_lean_parser_normal_completion", "kswiftk_lean_normal_completion_decide",
        "ParserProofs.Runtime.NormalCompletionFFI.ask", "kswiftk_lean_normal_completion_ask", "completion",
    ),
    "ParserProofs.Runtime.CallableInvocationScopeFFI.compute": (
        "CallableInvocationScopeScan", "kswiftk_lean_parser_callable_invocation_scope",
        "kswiftk_lean_callable_invocation_scope_compute",
        "ParserProofs.Runtime.CallableInvocationScopeFFI.query", "kswiftk_lean_callable_invocation_scope_query",
        "invocationScope",
    ),
    "ParserProofs.Runtime.ImplicitPropertyReceiverFFI.selectReceiver": (
        "ImplicitPropertyReceiverScan", "kswiftk_lean_parser_select_implicit_property_receiver",
        "kswiftk_lean_implicit_property_receiver_select",
        "ParserProofs.Runtime.ImplicitPropertyReceiverFFI.probe", "kswiftk_lean_probe_implicit_property_receiver", "receiver",
    ),
    "ParserProofs.Runtime.WasmFunctionNameFFI.compute": (
        "WasmFunctionNameScan", "kswiftk_lean_parser_wasm_function_name", "kswiftk_lean_wasm_function_name_end",
        "ParserProofs.Runtime.WasmFunctionNameFFI.query", "kswiftk_lean_wasm_function_name_query", "wasmName",
    ),
    "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.selectTier": (
        "NominalInvokeBorrowedQueryScan", "kswiftk_lean_parser_nominal_invoke_select_tier",
        "kswiftk_lean_nominal_invoke_select_tier",
        "ParserProofs.Runtime.NominalInvokeApplicabilityFFI.readTier",
        "kswiftk_lean_nominal_invoke_read_tier", "uint64",
    ),
    "ParserProofs.Runtime.AbstractActualMemberFlagsFFI.run": (
        "AbstractActualMemberBorrowedQueryScan", "kswiftk_lean_parser_inherit_abstract_actual_member_flags",
        "kswiftk_lean_inherit_abstract_actual_member_flags",
        "ParserProofs.Runtime.AbstractActualMemberFlagsFFI.query",
        "kswiftk_lean_query_abstract_actual_member_flags", "status",
    ),
    "ParserProofs.Runtime.LateinitIsInitializedFFI.compute": (
        "LateinitBorrowedQueryScan", "kswiftk_lean_parser_lateinit_is_initialized",
        "kswiftk_lean_lateinit_is_initialized_compute",
        "ParserProofs.Runtime.LateinitIsInitializedFFI.readFact",
        "kswiftk_lean_lateinit_is_initialized_query", "decision",
    ),
    "ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.run": (
        "ExpectActualSignatureBorrowedQueryScan", "kswiftk_lean_parser_match_expect_actual_function_signature",
        "kswiftk_lean_match_expect_actual_function_signature",
        "ParserProofs.Runtime.ExpectActualFunctionSignatureFFI.query",
        "kswiftk_lean_query_expect_actual_function_signature", "match",
    ),
    "ParserProofs.Runtime.JVMContextResolutionFFI.compute": (
        "JVMContextBorrowedQueryScan", "kswiftk_lean_parser_jvm_context_resolution",
        "kswiftk_lean_jvm_context_resolution_compute",
        "ParserProofs.Runtime.JVMContextResolutionFFI.probe",
        "kswiftk_lean_jvm_context_probe", "context",
    ),
    "ParserProofs.Runtime.IndexedOperatorExtensionFFI.compute": (
        "IndexedOperatorExtensionBorrowedQueryScan", "kswiftk_lean_parser_indexed_operator_extension",
        "kswiftk_lean_indexed_operator_extension_compute", "ParserProofs.Runtime.IndexedOperatorExtensionFFI.query",
        "kswiftk_lean_indexed_operator_extension_query", "indexed",
    ),
    "ParserProofs.Runtime.CatchTypeResolutionFFI.compute": (
        "CatchTypeBorrowedQueryScan", "kswiftk_lean_parser_catch_type_resolution",
        "kswiftk_lean_catch_type_resolution_compute",
        "ParserProofs.Runtime.CatchTypeResolutionFFI.query",
        "kswiftk_lean_catch_type_lookup", "catchType",
    ),
    "ParserProofs.Runtime.AnnotationSymbolResolutionFFI.resolveAt": (
        "AnnotationSymbolBorrowedQueryScan", "kswiftk_lean_parser_resolve_annotation_symbol",
        "kswiftk_lean_annotation_symbol_resolve", "ParserProofs.Runtime.AnnotationSymbolResolutionFFI.query",
        "kswiftk_lean_annotation_symbol_query", "annotationSymbol",
    ),
    "ParserProofs.Runtime.MethodIdentity.compute": (
        "MethodIdentityBorrowedQueryScan", "kswiftk_lean_method_identity",
        "kswiftk_lean_method_identity_compute", "ParserProofs.Runtime.MethodIdentity.readField",
        "kswiftk_lean_method_identity_read", "identity",
    ),
    "ParserProofs.Runtime.ClassifierLookupFFI.compute": (
        "ClassifierLookupBorrowedQueryScan", "kswiftk_lean_parser_classifier_lookup",
        "kswiftk_lean_classifier_lookup_compute", "ParserProofs.Runtime.ClassifierLookupFFI.query",
        "kswiftk_lean_classifier_lookup_query", "classifier",
    ),
    "ParserProofs.Runtime.ActualTypeAlias.target": (
        "ActualTypeAliasTargetBorrowedQueryScan", "kswiftk_lean_parser_actual_typealias_target",
        "kswiftk_lean_actual_typealias_target", "ParserProofs.Runtime.ActualTypeAlias.readFact",
        "kswiftk_lean_actual_typealias_lookup", "aliasTarget",
    ),
    "ParserProofs.Runtime.ActualTypeAlias.member": (
        "ActualTypeAliasMemberBorrowedQueryScan", "kswiftk_lean_parser_actual_typealias_member",
        "kswiftk_lean_actual_typealias_member", "ParserProofs.Runtime.ActualTypeAlias.readFact",
        "kswiftk_lean_actual_typealias_lookup", "aliasMember",
    ),
}


QUERY_C_TYPES = {"USize": "size_t", "UInt8": "uint8_t", "UInt16": "uint16_t", "UInt32": "uint32_t", "UInt64": "uint64_t", "Bool": "uint8_t"}
QUERY_SWIFT_TYPES = {"USize": "Int", "UInt8": "UInt8", "UInt16": "UInt16", "UInt32": "UInt32", "UInt64": "UInt64", "Bool": "UInt8"}
QUERY_RESULTS = {
    "USize": ("size_t", "UInt", None),
    "IO (Option String)": ("void", "Void", None),
    "IO ByteArray": ("const uint8_t *", "UnsafeRawPointer?", None),
    "IO UInt8": ("uint8_t", "UInt8", "lean_box"),
    "IO Bool": ("uint8_t", "UInt8", "lean_box"),
    "IO Unit": ("void", "Void", "lean_box"),
    "IO USize": ("size_t", "UInt", "lean_box_usize"),
    "IO UInt64": ("uint64_t", "UInt64", "lean_box_uint64"),
    "IO UInt32": ("uint32_t", "UInt32", "lean_box_uint32"),
    "UInt64": ("uint64_t", "UInt64", None),
    "UInt32": ("uint32_t", "UInt32", None),
    "UInt8": ("uint8_t", "UInt8", None),
    "Bool": ("uint8_t", "UInt8", None),
    "BaseIO UInt8": ("uint8_t", "UInt8", None),
}


# Fixed, audited Lean products. The tuple lists logical leaves in constructor
# order; the C callback returns one leaf and writes the other leaves to typed
# out pointers (initialized by the bridge).
QUERY_PRODUCT_RESULTS = {
    "IO (UInt8 × UInt64 × UInt64)": (("UInt8", "UInt64", "UInt64"), 0, (1, 2)),
    "IO (UInt64 × UInt64 × Bool)": (("UInt64", "UInt64", "Bool"), 2, (0, 1)),
    "IO (USize × USize)": (("USize", "USize"), 0, (1,)),
}

BORROWED_QUERY_PAIR_HELPER = [
    "static lean_object *kswiftk_borrowed_query_pair(lean_object *first, lean_object *second) {",
    "    lean_object *pair = lean_alloc_ctor(0, 2, 0);",
    "    lean_ctor_set(pair, 0, first);",
    "    lean_ctor_set(pair, 1, second);",
    "    return pair;",
    "}",
]


def borrowed_product_callback(context, symbol, field, args, result):
    leaves, returned, outputs = QUERY_PRODUCT_RESULTS[result]
    declarations = "".join(f", {QUERY_C_TYPES[ty]} {arg}" for ty, arg in args)
    values = "".join(f", {arg}" for _, arg in args)
    setup = [f"    {QUERY_C_TYPES[leaves[i]]} leaf{i} = 0;" for i in outputs]
    arguments = "".join(f", &leaf{i}" for i in outputs)
    setup.append(f"    {QUERY_C_TYPES[leaves[returned]]} leaf{returned} = callbacks->{field}(callbacks->state{values}{arguments});")
    boxed = [f"{QUERY_RESULTS['IO ' + ty][2]}(leaf{i})" for i, ty in enumerate(leaves)]
    product = boxed[-1]
    for value in reversed(boxed[:-1]):
        product = f"kswiftk_borrowed_query_pair({value}, {product})"
    return [
        f"lean_object *{symbol}(size_t context{declarations}) {{",
        f"    const {context} *callbacks = (const {context} *)context;",
        *setup,
        f"    return lean_io_result_mk_ok({product});",
        "}",
    ]


def borrowed_query_callback(context, symbol, field, args, result, transform=None, guards=(), lazy=False, internal=False):
    if result == "IO (Option String)":
        if transform or guards:
            raise ValueError("text callback cannot also use transform or bounds")
        declarations = "".join(f", {QUERY_C_TYPES[ty]} {arg}" for ty, arg in args)
        values = "".join(f", {arg}" for _, arg in args)
        return [
            f"lean_object *{symbol}(size_t context{declarations}) {{",
            f"    const {context} *callbacks = (const {context} *)context;",
            "    kswiftk_borrowed_text_slot slot = {NULL, true};",
            f"    callbacks->{field}(callbacks->state{values}, &slot, kswiftk_borrowed_set_text);",
            "    if (!slot.valid) {",
            "        if (slot.text) lean_dec(slot.text);",
            '        return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Invalid borrowed text output")));',
            "    }",
            "    if (!slot.text) return lean_io_result_mk_ok(lean_box(0));",
            "    lean_object *some = lean_alloc_ctor(1, 1, 0);",
            "    lean_ctor_set(some, 0, slot.text);",
            "    return lean_io_result_mk_ok(some);",
            "}",
        ]
    if result == "IO ByteArray":
        if transform or guards:
            raise ValueError("byte callback cannot also use transform or bounds")
        declarations = "".join(f", {QUERY_C_TYPES[ty]} {arg}" for ty, arg in args)
        values = "".join(f", {arg}" for _, arg in args)
        return [
            f"lean_object *{symbol}(size_t context{declarations}) {{",
            f"    const {context} *callbacks = (const {context} *)context;",
            f'    if (!callbacks->{field}) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Missing borrowed byte callback")));',
            "    size_t count = 0;",
            f"    const uint8_t *bytes = callbacks->{field}(callbacks->state{values}, &count);",
            "    lean_object *result = kswiftk_lean_bridge_copy_bytes(bytes, count);",
            '    if (!result) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Invalid imported method signature byte buffer")));',
            "    return lean_io_result_mk_ok(result);",
            "}",
        ]
    if result in QUERY_PRODUCT_RESULTS:
        if transform or guards:
            raise ValueError("product callback cannot also use a transform")
        return borrowed_product_callback(context, symbol, field, args, result)
    c_result, _, box = QUERY_RESULTS[result]
    values = "".join(f", {arg}" for _, arg in args)
    declarations = "".join(f", {QUERY_C_TYPES[ty]} {arg}" for ty, arg in args)
    query_call = f"callbacks->{field}(callbacks->state{values})"
    setup = []
    if result == "IO Unit":
        setup.append(f"    {query_call};")
        query_call = "0"
    if transform:
        setup.extend(["    uint64_t first = 0;", "    uint64_t second = 0;",
                      f"    uint8_t tag = callbacks->{field}(callbacks->state{values}, &first, &second);"])
        query_call = f"{transform}(tag, first, second)"
    query_return = f"lean_io_result_mk_ok({box}({query_call}))" if box else query_call
    callback_c_type = "lean_object *" if box else c_result + " "
    if internal:
        callback_c_type = "KSWIFTK_LEAN_INTERNAL " + callback_c_type
    guard_setup = []
    if guards:
        guard_return = "lean_io_result_mk_ok(lean_box(0))" if result == "IO Unit" else "0"
        guard_setup = [f"    if ({' || '.join(guards)}) {{ callbacks->words.valid = false; return {guard_return}; }}"]
    if lazy:
        if not box:
            raise ValueError("lazy callback requires an IO result")
        guard_setup.append(f'    if (!callbacks->{field}) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Missing borrowed query callback")));')
    const = "" if guards else "const "
    return [
        f"{callback_c_type}{symbol}(size_t context{declarations}) {{",
        f"    {const}{context} *callbacks = ({const}{context} *)context;",
        *guard_setup,
        *setup,
        f"    return {query_return};",
        "}",
    ]


def indexed_query_call(entry_signature, declarations, signature, flags, answer_type, answer, result, *,
                       index_first=False):
    """Scope the callback separately for each invocation, including recursive queries."""
    inputs = "index, tag" if index_first else "tag, index"
    callback = f"""{{ state, {inputs} in
                    guard let kind = Kind(rawValue: tag) else {{
                        preconditionFailure("Invalid Lean indexed query tag")
                    }}
                    let ask = state.assumingMemoryBound(to: ((Kind, Int) -> {answer_type}).self).pointee
                    return {answer}
                }}"""
    arguments = entry_signature("pointer", callback, flags)
    return f"""{declarations}

    func call{signature} {{
        let result = withoutActuallyEscaping(query) {{ scoped in
            withUnsafePointer(to: scoped) {{ pointer in
                entry({arguments})
            }}
        }}
        return {result}
    }}
""".splitlines()


def borrowed_query_scan(op, shared_context=None, emit_adapter=True):
    function = op["function"]
    if (function not in BORROWED_QUERY_SCAN_EXPORTS
            or set(op) != {"abi", "function", "parameters", "result", "callback"}):
        raise ValueError(f"unsupported borrowedQueryScan signature: {function}")
    name, entry, compute, callback, query, shape = BORROWED_QUERY_SCAN_EXPORTS[function]
    entry_parameters, result_type, query_parameters, query_result = {
        "constructorInference": (["USize", "USize"], "UInt64", ["USize", "USize", "UInt8"], "UInt8"),
        "listView": (["USize", "USize", "UInt32"], "USize", ["USize", "USize", "UInt8"], "UInt64"),
        "completion": (["USize", "UInt8", "Bool", "USize"], "IO UInt64", ["USize", "UInt8", "USize"], "IO Bool"),
        "invocationScope": (["USize", "UInt8"], "UInt8", ["USize", "UInt8", "USize"], "USize"),
        "receiver": (["USize"], "IO UInt64", ["USize", "UInt8"], "IO Bool"),
        "wasmName": (["USize", "UInt64"], "UInt64", ["USize", "UInt8", "UInt64"], "UInt64"),
        "uint64": (["USize"], "IO UInt64", ["USize", "UInt8"], "IO UInt8"),
        "status": (["USize"] + ["UInt8"] * 4, "IO Unit", ["USize", "UInt8", "USize", "USize"], "IO USize"),
        "decision": (["USize", "UInt8", "UInt64", "UInt64", "USize"], "IO UInt8",
                     ["USize", "UInt8", "UInt64"], "IO UInt64"),
        "match": (["USize", "USize", "USize", "UInt8"], "IO UInt8", ["USize", "UInt8", "USize"], "IO UInt8"),
        "context": (["USize", "UInt8", "USize", "USize"], "IO UInt64", ["USize", "UInt8", "USize"], "IO UInt8"),
        "indexed": (["UInt8", "USize", "USize"], "UInt8", ["USize", "USize"], "UInt8"),
        "catchType": (["USize", "USize", "UInt8", "UInt8"], "IO UInt64", ["USize", "UInt8", "USize"], "IO UInt8"),
        "annotationSymbol": (["USize", "USize", "USize", "USize", "Bool", "Bool"], "IO UInt64",
                             ["USize", "UInt8", "USize", "USize"], "IO UInt64"),
        "identity": (["USize", "Bool", "UInt32", "UInt32"], "Bool", ["USize", "UInt8", "UInt32", "UInt32", "USize"], "UInt64"),
        "classifier": (["USize"], "IO UInt64", ["USize", "UInt8"], "BaseIO UInt8"),
        "aliasTarget": (["USize", "UInt32", "UInt8"], "IO UInt64", ["USize", "UInt8", "UInt32"], "IO UInt64"),
        "aliasMember": (["USize", "UInt32", "UInt8", "UInt32", "UInt8"], "IO UInt64", ["USize", "UInt8", "UInt32"], "IO UInt64"),
    }[shape]
    if op.get("parameters") != entry_parameters or op.get("result") != result_type:
        raise ValueError(f"unsupported borrowedQueryScan signature: {function}")
    if op["callback"] != {"function": callback, "parameters": query_parameters, "result": query_result}:
        raise ValueError(f"unsupported borrowedQueryScan callback signature: {function}")
    context = shared_context or f"kswiftk_{name}_context"
    mutable = shape in ("status", "match", "context", "annotationSymbol", "identity", "aliasTarget", "aliasMember")
    context_slot = len(entry_parameters) - 1 if shape == "indexed" else 0
    # Normal completion keeps its shipped void * C ABI. Swift borrows the
    # callback through an immutable pointer even when a query re-enters Lean.
    state_type = "void *" if mutable or shape == "completion" else "const void *"
    swift_state = "UnsafeMutableRawPointer" if mutable else "UnsafeRawPointer"
    c_types = QUERY_C_TYPES
    swift_types = {**QUERY_SWIFT_TYPES, "USize": "UInt"} if shape == "invocationScope" else QUERY_SWIFT_TYPES
    query_c_result, query_swift_result, _ = QUERY_RESULTS[query_result]
    c_result, swift_result, failure = {
        "constructorInference": ("uint64_t", "UInt64", "UINT64_MAX"),
        "listView": ("size_t", "UInt", "SIZE_MAX"),
        "completion": ("uint64_t", "UInt64", "UINT64_MAX"),
        "invocationScope": ("uint8_t", "UInt8", "UINT8_MAX"),
        "receiver": ("uint64_t", "UInt64", "UINT64_MAX"),
        "wasmName": ("uint64_t", "UInt64", "UINT64_MAX"),
        "uint64": ("uint64_t", "UInt64", "UINT64_MAX"),
        "status": ("uint8_t", "UInt8", "0"),
        "decision": ("int32_t", "Int32", "-1"),
        "match": ("uint8_t", "UInt8", "UINT8_MAX"),
        "context": ("uint64_t", "UInt64", "UINT64_MAX"),
        "indexed": ("uint8_t", "UInt8", "UINT8_MAX"),
        "catchType": ("uint64_t", "UInt64", "UINT64_MAX"),
        "annotationSymbol": ("uint64_t", "UInt64", "UINT64_MAX"),
        "identity": ("uint8_t", "UInt8", "UINT8_MAX"),
        "classifier": ("uint64_t", "UInt64", "UINT64_MAX"),
        "aliasTarget": ("uint64_t", "UInt64", "UINT64_MAX"),
        "aliasMember": ("uint64_t", "UInt64", "UINT64_MAX"),
    }[shape]
    query_args = [(ty, f"input{i}") for i, ty in enumerate(query_parameters[1:])]
    # The shipped pure identity entry places wildcards after lhs/rhs; Lean
    # takes it first. This explicit permutation is part of the legacy ABI map.
    operand_types = entry_parameters[:context_slot] + entry_parameters[context_slot + 1:]
    compute_args = [(ty, f"flag{i}") for i, ty in enumerate(operand_types)]
    entry_order = [1, 2, 0] if shape == "identity" else list(range(len(compute_args)))
    entry_args = [compute_args[i] for i in entry_order]
    query_arg_types = ", ".join(c_types[ty] for ty, _ in query_args)
    query_decl = f"{query_c_result} (*query)({state_type}, {query_arg_types})"
    def host_parameters(state, callback, operands):
        if shape in ("indexed", "invocationScope", "constructorInference"):
            return ", ".join([*operands, state, callback])
        if shape == "decision":
            return ", ".join([state, *operands, callback])
        return ", ".join([state, callback, *operands])

    c_parameters = host_parameters(f"{state_type}state", query_decl, [f"{c_types[ty]} {arg}" for ty, arg in entry_args])
    c = [
        "",
        f"typedef struct {{ {state_type}state; {query_decl}; }} {context};",
        *borrowed_query_callback(context, query, "query", query_args, query_result, internal=shape == "wasmName"),
    ] if emit_adapter else []
    c.extend([
        f"{c_result} {entry}({c_parameters}) {{",
        *(["    if (flag0 == 0) return 0;"] if shape == "constructorInference" else []),
        f"    if (!query || !kswiftk_lean_bridge_prepare_thread()) return {failure};",
        f"    {context} callbacks = {{.state = state, .query = query}};",
    ])
    compute_arg_names = [arg for _, arg in compute_args]
    compute_arg_names.insert(context_slot, "(size_t)&callbacks")
    compute_call = f"{compute}({', '.join(compute_arg_names)})"
    if shape == "status":
        c.extend([f"    lean_object *result = {compute_call};", "    uint8_t succeeded = lean_io_result_is_ok(result);",
                  "    lean_dec(result);", "    return succeeded;"])
    elif shape == "decision":
        c.extend([f"    lean_object *result = {compute_call};",
                  "    int32_t decision = lean_io_result_is_ok(result) ? (int32_t)lean_unbox(lean_io_result_get_value(result)) : -1;",
                  "    lean_dec_ref(result);", "    return decision;"])
    elif shape == "match":
        c.extend([f"    lean_object *result = {compute_call};",
                  "    uint8_t matched = lean_io_result_is_ok(result) ? lean_unbox(lean_io_result_get_value(result)) : UINT8_MAX;",
                  "    lean_dec(result);", "    return matched;"])
    elif shape in ("identity", "indexed", "wasmName", "invocationScope", "listView", "constructorInference"):
        c.append(f"    return {compute_call};")
    else:
        c.append(f"    return kswiftk_lean_bridge_unpack_uint64({compute_call});")
    c.append("}")
    swift_query_args = "".join(f", {swift_types[ty]}" for ty, _ in query_args)
    swift_entry_types = host_parameters(swift_state, "Query", [swift_types[ty] for ty, _ in entry_args])
    swift_call_decls = host_parameters(f"_ state: {swift_state}", "_ query: Query", [
        f"_ {arg}: {swift_types[ty]}" for ty, arg in entry_args
    ])
    swift_call_args = host_parameters("state", "query", [arg for _, arg in entry_args])
    call = [
        f"    func call({swift_call_decls}) -> {swift_result} {{",
        f"        entry({swift_call_args})",
        "    }",
    ]
    if shape == "invocationScope":
        call = indexed_query_call(
            host_parameters,
            """    enum Kind: UInt8 {
        case hasNominalOwner = 0
        case isMemberExtension = 1
        case importCount = 2
        case namedImport = 3
        case isSamePackage = 4
        case hasWildcardImport = 5
    }""",
            "(isLocal: Bool, query: (Kind, Int) -> UInt) -> Int?",
            ["isLocal ? 1 : 0"], "UInt", "ask(kind, Int(index))", "result <= 5 ? Int(result) : nil",
        )
    elif shape == "completion":
        call = indexed_query_call(
            host_parameters,
            """    enum Shape: UInt8 {
        case leaf = 0
        case returnExpr = 1
        case primary = 2
        case pair = 3
        case ifExpr = 4
        case whenExpr = 5
        case tryExpr = 6
        case block = 7
        case indexed = 8
        case call = 9
    }

    enum Kind: UInt8 {
        case isNothing = 0
        case returnsThroughLambda = 1
        case hasLambdaReturnTarget = 2
        case primary = 3
        case secondary = 4
        case tail = 5
        case alternative = 6
        case isExhaustive = 7
        case finallyBody = 8
        case directBlockReturn = 9
        case containsBlockReturn = 10
        case guardedReceiver = 11
        case hasInlineSignature = 12
        case inlineBodyCompletes = 13
    }""",
            "(_ shape: Shape, inlined: Bool, count: Int, query: (Kind, Int) -> Bool) -> UInt64",
            ["shape.rawValue", "inlined ? 1 : 0", "count"], "Bool", "ask(kind, index) ? 1 : 0", "result",
        )
    elif shape == "constructorInference":
        call = indexed_query_call(
            host_parameters,
            """    enum Kind: UInt8 {
        case facts = 0
        case evidence = 1
    }

    enum Selection: Equatable {
        case none
        case parameter(Int)
        case unavailable

        init(encoded: UInt64, count: Int) {
            if encoded == 0 {
                self = .none
            } else if let index = Int(exactly: encoded - 1), index < count {
                self = .parameter(index)
            } else {
                self = .unavailable
            }
        }
    }""",
            "(count: Int, query: (Kind, Int) -> UInt8) -> Selection",
            ["max(0, count)"], "UInt8", "ask(kind, index)",
            "Selection(encoded: result, count: count)", index_first=True,
        )
    elif shape == "listView":
        call = indexed_query_call(
            host_parameters,
            """    enum Kind: UInt8 {
        case primary = 0
        case copyDestination = 1
    }""",
            "(count: Int, thrown: UInt32, query: (Kind, Int) -> UInt64) -> Int?",
            ["count", "thrown"], "UInt64", "ask(kind, index)",
            "result <= UInt(count) ? Int(result) : nil", index_first=True,
        )
    elif shape == "receiver":
        call = """    enum Candidate: UInt8 {
        case backingFieldOwner = 0
        case extensionReceiver = 1
        case nominalOwner = 2
        case capturedOwner = 3
        case capturedSubtype = 4
        case objectLiteralCapture = 5
        case inheritedCompanion = 6
        case activeReceiver = 7
    }

    func call(_ probe: (Candidate) -> Bool) -> Bool? {
        let status = withoutActuallyEscaping(probe) { scoped in
            withUnsafePointer(to: scoped) { pointer in
                entry(pointer) { state, tag in
                    guard let candidate = Candidate(rawValue: tag) else {
                        preconditionFailure("Invalid Lean implicit property receiver candidate")
                    }
                    let ask = state.assumingMemoryBound(to: ((Candidate) -> Bool).self)
                    return ask.pointee(candidate) ? 1 : 0
                }
            }
        }
        return status <= 1 ? status == 1 : nil
    }
""".splitlines()
    elif shape == "wasmName":
        call = """    enum Kind: UInt8 {
        case namespaceSeparator = 0
        case syntheticIDSuffix = 1
        case numberSuffix = 2
        case syntheticPrefix = 3
    }

    func call(endOffset: UInt64, query: (Kind, UInt64) -> UInt64?) -> UInt64 {
        withoutActuallyEscaping(query) { scoped in
            withUnsafePointer(to: scoped) { pointer in
                entry(pointer, { state, tag, offset in
                    guard let kind = Kind(rawValue: tag) else {
                        preconditionFailure("Lean requested an unknown Wasm function name query")
                    }
                    let ask = state.assumingMemoryBound(to: ((Kind, UInt64) -> UInt64?).self)
                    return ask.pointee(kind, offset) ?? .max
                }, endOffset)
            }
        }
    }
""".splitlines()
    swift = [
        f"struct {name}: Sendable {{",
        f"    typealias Query = @convention(c) ({swift_state}{swift_query_args}) -> {query_swift_result}",
        f"    private typealias Entry = @convention(c) ({swift_entry_types}) -> {swift_result}",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        *call,
        "}",
    ]
    return c, swift


# Shared callback exports must have one context and one adapter. The actual
# typealias two-entry group is admitted only as the exact, complete pair.
# Owned Lean arrays are traversed only while the IO result is alive.
# Keep the host callbacks synchronous and retain exact status widths.
BORROWED_ARRAY_QUERY_EXPORTS = {
    "ParserProofs.Runtime.InlineSnapshotSchedulingFFI.scheduleSnapshots": (
        "InlineSnapshotBorrowedArrayQuery", "kswiftk_lean_parser_inline_snapshot_schedule",
        "kswiftk_lean_inline_snapshot_schedule", "ParserProofs.Runtime.InlineSnapshotSchedulingFFI.readDependencies",
        "kswiftk_lean_inline_snapshot_read_dependencies", "appendPair", "uint8_t", "UInt8",
    ),
    "ParserProofs.Runtime.NearestOverrideCandidatesFFI.compute": (
        "NearestOverrideCandidatesBorrowedArrayQuery", "kswiftk_lean_parser_nearest_override_candidates",
        "kswiftk_lean_nearest_override_compute", "ParserProofs.Runtime.NearestOverrideCandidatesFFI.readMembers",
        "kswiftk_lean_nearest_override_read_members", "counted", "int32_t", "Int32",
    ),
}

def borrowed_array_emit_loop(word_type, array, count, state, emit):
    if word_type not in ("UInt32", "UInt64"):
        raise ValueError(f"unsupported borrowed array element: {word_type}")
    return f"for (size_t i = 0; i < {count}; ++i) {emit}({state}, lean_unbox_{word_type.lower()}(lean_array_get_core({array}, i)));"


BORROWED_ARRAY_EMIT_HELPER = [
    "static bool kswiftk_borrowed_emit_u32_array(lean_object *result, void *state, void (*emit)(void *, uint32_t)) {",
    "    bool ok = lean_io_result_is_ok(result);",
    "    if (ok) {",
    "        lean_object *array = lean_io_result_get_value(result);",
    "        size_t count = lean_array_size(array);",
    "        if (count != 0 && !emit) ok = false;",
    "        else " + borrowed_array_emit_loop("UInt32", "array", "count", "state", "emit"),
    "    }",
    "    lean_dec_ref(result);",
    "    return ok;",
    "}",
]


def borrowed_array_query(op):
    function = op["function"]
    name, entry, compute, callback, query, shape, c_result, swift_result = BORROWED_ARRAY_QUERY_EXPORTS[function]
    parameters, query_parameters, query_result = {
        "counted": (["USize", "UInt32"], ["USize", "UInt32", "Bool"], "IO (Array UInt32)"),
        "appendPair": (["USize", "Array UInt32"], ["USize", "UInt32"], "IO (Array (UInt32 × Bool))"),
    }[shape]
    if (set(op) != {"abi", "function", "parameters", "result", "callback"}
            or op["parameters"] != parameters or op["result"] != "IO (Array UInt32)"
            or op["callback"] != {"function": callback, "parameters": query_parameters, "result": query_result}):
        raise ValueError(f"unsupported borrowed array query shape: {function}")
    context = f"kswiftk_{name}_context"
    if shape == "counted":
        c = [
            "",
            f"typedef struct {{ void *state; size_t (*load)(void *, uint32_t, uint8_t); uint32_t (*read)(void *, size_t); }} {context};",
            f"lean_object *{query}(size_t context, uint32_t owner, uint8_t matches) {{",
            f"    const {context} *callbacks = (const {context} *)context;",
            '    if (!callbacks->load) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Missing array loader")));',
            "    size_t count = callbacks->load(callbacks->state, owner, matches);",
            '    if (count != 0 && !callbacks->read) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Missing array reader")));',
            "    lean_object *array = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));",
            "    for (size_t i = 0; i < count; ++i) array = lean_array_push(array, lean_box_uint32(callbacks->read(callbacks->state, i)));",
            "    return lean_io_result_mk_ok(array);",
            "}",
            f"{c_result} {entry}(uint32_t owner, void *state, size_t (*load)(void *, uint32_t, uint8_t), uint32_t (*read)(void *, size_t), void (*emit)(void *, uint32_t)) {{",
            "    if (!kswiftk_lean_bridge_prepare_thread()) return 0;",
            f"    {context} callbacks = {{state, load, read}};",
            f"    return kswiftk_borrowed_emit_u32_array({compute}((size_t)&callbacks, owner), state, emit);",
            "}",
        ]
        aliases = [
            "    typealias Load = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Int",
            "    typealias Read = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32",
            "    typealias Emit = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void",
        ]
        types = {"owner": "UInt32", "state": "UnsafeMutableRawPointer", "load": "Load", "read": "Read", "emit": "Emit"}
    else:
        c = [
            "",
            f"typedef struct {{ void *state; void (*scan)(void *, uint32_t, void *, void (*)(void *, uint32_t, uint8_t)); }} {context};",
            f"static void {context}_append(void *output, uint32_t symbol, uint8_t flag) {{",
            "    lean_object **array = output;",
            "    *array = lean_array_push(*array, kswiftk_borrowed_query_pair(lean_box_uint32(symbol), lean_box(flag != 0)));",
            "}",
            f"lean_object *{query}(size_t context, uint32_t symbol) {{",
            f"    const {context} *callbacks = (const {context} *)context;",
            "    lean_object *array = lean_mk_empty_array();",
            f"    callbacks->scan(callbacks->state, symbol, &array, {context}_append);",
            "    return lean_io_result_mk_ok(array);",
            "}",
            f"{c_result} {entry}(const uint32_t *roots, size_t count, void *state, void (*scan)(void *, uint32_t, void *, void (*)(void *, uint32_t, uint8_t)), void (*emit)(void *, uint32_t)) {{",
            "    if ((count != 0 && !roots) || !scan || !emit || !kswiftk_lean_bridge_prepare_thread()) return 0;",
            "    lean_object *input = lean_mk_empty_array_with_capacity(lean_usize_to_nat(count));",
            "    for (size_t i = 0; i < count; ++i) input = lean_array_push(input, lean_box_uint32(roots[i]));",
            f"    {context} callbacks = {{state, scan}};",
            f"    return kswiftk_borrowed_emit_u32_array({compute}((size_t)&callbacks, input), state, emit);",
            "}",
        ]
        aliases = [
            "    typealias Append = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt8) -> Void",
            "    typealias Scan = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer, Append) -> Void",
            "    typealias Emit = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void",
        ]
        types = {"roots": "UnsafePointer<UInt32>?", "count": "Int", "state": "UnsafeMutableRawPointer", "scan": "Scan", "emit": "Emit"}
    return c, borrowed_entry_swift(name, entry, aliases, list(types), types,
                                   {key: f"_ {key}: {ty}" for key, ty in types.items()}, swift_result)


# Two physical entry points share one bounded byte reader. The only admitted
# returns are an optional consumed-count/event pair or a direct constant word.
BORROWED_BYTE_QUERY_EXPORTS = {
    "ParserProofs.Runtime.JVMAnnotationValue.compute": (
        "JVMAnnotationValueBorrowedByteQuery", "kswiftk_lean_parser_jvm_annotation_value",
        "kswiftk_lean_jvm_annotation_value_compute", "Option (Nat × Array UInt64)",
    ),
    "ParserProofs.Runtime.JVMAnnotationValue.constantBits": (
        "JVMAnnotationConstantBorrowedByteQuery", "kswiftk_lean_parser_jvm_annotation_constant",
        "kswiftk_lean_jvm_annotation_constant_compute", "UInt64",
    ),
}


def borrowed_byte_query(op, emit_adapter):
    function = op["function"]
    name, entry, compute, result = BORROWED_BYTE_QUERY_EXPORTS[function]
    if (set(op) != {"abi", "function", "parameters", "result", "callback"}
            or op["parameters"] != ["USize", "USize", "Bool"] or op["result"] != result
            or op["callback"] != {"function": "ParserProofs.Runtime.JVMAnnotationValue.byteAt",
                                   "parameters": ["USize", "USize"], "result": "UInt8"}):
        raise ValueError(f"unsupported borrowed byte query shape: {function}")
    context = "kswiftk_borrowed_byte_query_context"
    c = [
        f"typedef struct {{ const uint8_t *bytes; size_t count; bool invalid; }} {context};",
        "uint8_t kswiftk_lean_jvm_annotation_byte_at(size_t context, size_t index) {",
        f"    {context} *input = ({context} *)context;",
        "    return kswiftk_borrowed_byte_at(input->bytes, input->count, index, &input->invalid);",
        "}",
    ] if emit_adapter else []
    aliases = []
    types = {"bytes": "UnsafePointer<UInt8>?", "count": "Int", "flag": "UInt8"}
    if result == "UInt64":
        types["output"] = "UnsafeMutablePointer<UInt64>"
        swift_result = "UInt8"
        c.extend([
            f"uint8_t {entry}(const uint8_t *bytes, size_t count, uint8_t flag, uint64_t *output) {{",
            "    if (count != (flag ? 8 : 4) || !bytes || !output || !kswiftk_lean_bridge_prepare_thread()) return 0;",
            f"    {context} input = {{bytes, count, false}};",
            f"    uint64_t value = {compute}((size_t)&input, count, flag);",
            "    if (input.invalid) return 0;",
            "    *output = value;",
            "    return 1;",
            "}",
        ])
    else:
        types.update({"state": "UnsafeMutableRawPointer", "emit": "Emit"})
        aliases.append("    typealias Emit = @convention(c) (UnsafeMutableRawPointer, UInt64) -> Void")
        swift_result = "UInt"
        c.extend([
            f"size_t {entry}(const uint8_t *bytes, size_t count, uint8_t flag, void *state, void (*emit)(void *, uint64_t)) {{",
            "    if ((count != 0 && !bytes) || !state || !emit || !kswiftk_lean_bridge_prepare_thread()) return SIZE_MAX;",
            f"    {context} input = {{bytes, count, false}};",
            f"    lean_object *result = {compute}((size_t)&input, count, flag);",
            "    if (input.invalid || lean_is_scalar(result)) { lean_dec(result); return input.invalid ? SIZE_MAX : 0; }",
            "    lean_object *pair = lean_ctor_get(result, 0);",
            "    size_t consumed = lean_usize_of_nat(lean_ctor_get(pair, 0));",
            "    lean_object *array = lean_ctor_get(pair, 1);",
            "    size_t entry_count = lean_array_size(array);",
            "    " + borrowed_array_emit_loop("UInt64", "array", "entry_count", "state", "emit"),
            "    lean_dec(result);",
            "    return consumed;",
            "}",
        ])
    return c, borrowed_entry_swift(name, entry, aliases, list(types), types,
                                   {key: f"_ {key}: {ty}" for key, ty in types.items()}, swift_result)


class TokenCallback(NamedTuple):
    name: str
    entry: str
    compute: str
    extra: tuple
    callback: str
    symbol: str
    fields: tuple
    callback_result: str = "IO Unit"
    decode: Optional[Callable] = None
    check_start: bool = False


def secondary_constructor_result():
    return [
        "    enum Kind: Sendable { case this, super_ }",
        "    enum Result: Equatable, Sendable {",
        "        case absent, unavailable",
        "        case found(Kind, keywordIndex: Int, arguments: Range<Int>?)",
        "    }",
    ], "Result", [
        "        if status == 0 { return .absent }",
        "        guard status == 1 || status == 2, let span, span.keyword > start,",
        "              span.keyword >= 0, span.keyword < count else { return .unavailable }",
        "        let arguments: Range<Int>?",
        "        if span.start == 0 && span.end == 0 {",
        "            arguments = nil",
        "        } else {",
        "            guard span.keyword + 1 < count, span.start == span.keyword + 2,",
        "                  span.start <= span.end, span.end <= count else { return .unavailable }",
        "            arguments = span.start ..< span.end",
        "        }",
        "        return .found(status == 1 ? .this : .super_, keywordIndex: span.keyword, arguments: arguments)",
    ]


def local_function_header_result():
    return [], "(returnTypeEnd: Int, bodyStart: Int)?", [
        "        guard let span, let bodyStart = Int(exactly: status),",
        "              start <= span.returnTypeEnd, span.returnTypeEnd <= bodyStart, bodyStart <= count",
        "        else { return nil }",
        "        return (span.returnTypeEnd, bodyStart)",
    ]


def local_declaration_result():
    return [
        "    struct Result: Sendable {",
        "        let annotation: (tokens: Range<Int>, diagnosticIndex: Int)?",
        "        let initializerMarker: Int?",
        "        let isDelegated: Bool",
        "    }",
    ], "Result?", [
        "        guard status <= 1, let span, span.marker >= 0, span.marker <= count,",
        "              span.marker < count || status == 0 else { return nil }",
        "        let annotation: (Range<Int>, Int)?",
        "        if span.diagnostic == count {",
        "            guard span.start == count, span.end == count else { return nil }",
        "            annotation = nil",
        "        } else {",
        "            guard span.start >= 1, span.start <= span.end, span.end <= count,",
        "                  span.diagnostic >= 0, span.diagnostic < count else { return nil }",
        "            annotation = (span.start ..< span.end, span.diagnostic)",
        "        }",
        "        return Result(annotation: annotation, initializerMarker: span.marker == count ? nil : span.marker,",
        "                      isDelegated: status == 1)",
    ]


BORROWED_TOKEN_CALLBACKS = {
    "TypeArguments.FFI.scanLocalDeclarationTailFrom": TokenCallback(
        "LocalDeclarationTailBorrowedScan", "kswiftk_lean_parser_scan_local_declaration_tail",
        "kswiftk_lean_local_declaration_tail", (),
        "TypeArguments.FFI.writeLocalDeclarationTail", "kswiftk_lean_write_local_declaration_tail",
        (("USize", "start"), ("USize", "end"), ("USize", "diagnostic"), ("USize", "marker")),
        decode=local_declaration_result,
    ),
    "TypeArguments.FFI.localFunctionHeaderTailFrom": TokenCallback(
        "LocalFunctionHeaderTailBorrowedScan", "kswiftk_lean_parser_scan_local_function_header_tail",
        "kswiftk_lean_local_function_header_tail", (("USize", "start"), ("UInt8", "allowsWhereClause")),
        "TypeArguments.FFI.writeLocalFunctionReturnTypeEnd", "kswiftk_lean_write_local_function_return_type_end",
        (("USize", "returnTypeEnd"),), decode=local_function_header_result, check_start=True,
    ),
    "TypeArguments.FFI.scanBracketLiteralFrom": TokenCallback(
        "BracketLiteralBorrowedScan", "kswiftk_lean_parser_scan_bracket_literal", "kswiftk_lean_scan_bracket_literal",
        (("USize", "start"),), "TypeArguments.FFI.parseBracketElement", "kswiftk_lean_parse_bracket_element",
        (("USize", "index"),), callback_result="IO UInt64",
    ),
    "ParserProofs.Runtime.AnnotationHead.scanFrom": TokenCallback(
        "AnnotationHeadBorrowedScan", "kswiftk_lean_parser_annotation_head", "kswiftk_lean_annotation_head",
        (("USize", "start"), ("UInt8", "allowUseSiteTarget")),
        "ParserProofs.Runtime.AnnotationHead.emitHead", "kswiftk_lean_emit_annotation_head",
        (("USize", "name_start"), ("USize", "name_end"), ("USize", "target"), ("USize", "invalid_target")),
    ),
    "ParserProofs.Runtime.PrimaryConstructorHeaderFFI.scanFrom": TokenCallback(
        "PrimaryConstructorHeaderBorrowedScan", "kswiftk_lean_parser_primary_constructor_header",
        "kswiftk_lean_primary_constructor_header", (("USize", "start"),),
        "ParserProofs.Runtime.PrimaryConstructorHeaderFFI.emitItem", "kswiftk_lean_emit_primary_constructor_header_item",
        (("UInt8", "is_annotation"), ("USize", "start"), ("USize", "name_start"), ("USize", "name_end"),
         ("USize", "arguments_start"), ("USize", "end")),
    ),
    "ParserProofs.Runtime.SecondaryConstructorDelegation.scanFrom": TokenCallback(
        "SecondaryConstructorDelegationBorrowedScan", "kswiftk_lean_parser_secondary_constructor_delegation_scan",
        "kswiftk_lean_secondary_constructor_delegation", (("USize", "start"),),
        "ParserProofs.Runtime.SecondaryConstructorDelegation.emitScan", "kswiftk_lean_emit_secondary_constructor_delegation",
        (("USize", "keyword"), ("USize", "start"), ("USize", "end")), decode=secondary_constructor_result,
    ),
}


def borrowed_token_result_swift(spec, reader, callback):
    declarations, result, decode = spec.decode()
    fields = [field for _, field in spec.fields]
    params = ["state", "reader", "count"] + [name for _, name in spec.extra]
    types = ["UnsafeMutableRawPointer", "Reader", "Int"] + [QUERY_SWIFT_TYPES[ty] for ty, _ in spec.extra]
    args = ", ".join(f"_ {field}: {ty}" for field, ty in zip(params, types))
    values = [f"value{i}" for i in range(len(fields))]
    init = ", ".join(f"{field}: {value}" for field, value in zip(fields, values))
    return [
        f"struct {spec.name}: Sendable {{",
        *declarations,
        f"    private struct Span {{ let {', '.join(fields)}: Int }}",
        reader,
        f"    private typealias Emit = {callback}",
        f"    private typealias Entry = @convention(c) ({', '.join(types)}, UnsafeMutableRawPointer, Emit) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{spec.entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        f"    func call({args}) -> {result} {{",
        "        var span: Span?",
        "        let status = withUnsafeMutablePointer(to: &span) { output in",
        f"            entry({', '.join(params)}, output) {{ raw, {', '.join(values)} in",
        f"                raw.assumingMemoryBound(to: Span?.self).pointee = Span({init})",
        "            }",
        "        }",
        *decode,
        "    }",
        "}",
    ]


def deflate_bit_reader(op):
    namespace = "ParserProofs.Runtime.DeflateBitReaderFFI."
    callback = {"function": namespace + "finish", "parameters": ["USize"] * 3 + ["UInt64"] * 2,
                "result": "BaseIO UInt64"}
    if op != {"abi": "borrowedQueryScan", "function": namespace + "scan",
              "parameters": ["USize", "UInt32", "UInt8", "USize", "USize", "UInt64", "UInt8", "USize"],
              "result": "BaseIO UInt64", "callback": callback}:
        raise ValueError("unsupported deflate bit reader signature")
    c = """
uint64_t kswiftk_lean_deflate_bit_reader_finish(
    size_t output, size_t index, size_t bit_count, uint64_t buffer, uint64_t value
) {
    uint64_t *state = (uint64_t *)output;
    state[0] = index;
    state[1] = bit_count;
    state[2] = buffer;
    return value;
}

uint64_t kswiftk_lean_parser_deflate_bit_reader(
    const uint8_t *input, size_t input_count, uint64_t *output, size_t index, size_t bit_count,
    uint64_t buffer, uint8_t operation, size_t argument
) {
    const uint64_t unavailable = UINT64_MAX - 1;
    if (!output || !kswiftk_lean_bridge_prepare_thread()) return unavailable;
    uint32_t window = 0;
    uint8_t available = 0;
    if (operation != 2 && operation != 3 && bit_count < argument && index < input_count) {
        if (!input) return unavailable;
        size_t remaining = input_count - index;
        available = remaining < 4 ? (uint8_t)remaining : 4;
        for (unsigned i = 0; i < available; ++i)
            window |= (uint32_t)input[index + i] << (8 * i);
    }
    return kswiftk_lean_deflate_bit_reader_scan(
        (size_t)output, window, available, index, bit_count, buffer, operation, argument);
}
""".splitlines()
    swift = """
struct DeflateBitReaderScan: Sendable {
    enum Operation: UInt8 { case peek, read, consume, seek }

    struct State: Equatable {
        var index = 0
        var count = 0
        var buffer: UInt64 = 0
    }

    struct Result {
        let state: State
        let value: Int?
    }

    private typealias Entry = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt64>, Int, Int, UInt64, UInt8, Int
    ) -> UInt64
    private let entry: Entry

    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_lean_parser_deflate_bit_reader") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }

    // nil means the bridge is unavailable. EOF still carries a partially refilled state.
    func call(_ bytes: UnsafeBufferPointer<UInt8>, state: State,
              operation: Operation, argument: Int) -> Result? {
        withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 3) { output in
            let value = entry(bytes.baseAddress, bytes.count, output.baseAddress!, state.index, state.count,
                              state.buffer, operation.rawValue, argument)
            guard value != UInt64.max - 1,
                  let index = Int(exactly: output[0]), let count = Int(exactly: output[1]),
                  value == UInt64.max || value <= UInt64(UInt32.max)
            else { return nil }
            return Result(state: State(index: index, count: count, buffer: output[2]),
                          value: value == UInt64.max ? nil : Int(value))
        }
    }
}
""".splitlines()
    return c, swift


def borrowed_token_callback_scan(op):
    function = op["function"]
    spec = BORROWED_TOKEN_CALLBACKS[function]
    inputs = ["USize", "USize"] + [ty for ty, _ in spec.extra]
    fields = [ty for ty, _ in spec.fields]
    if (set(op) != {"abi", "function", "parameters", "result", "callback"}
            or op["parameters"] != inputs or op["result"] != "IO UInt64"):
        raise ValueError(f"unsupported borrowedQueryScan signature: {function}")
    if op["callback"] != {
        "function": spec.callback, "parameters": ["USize"] + fields, "result": spec.callback_result,
    }:
        raise ValueError(f"unsupported borrowedQueryScan callback signature: {function}")
    if spec.decode and (spec.callback_result != "IO Unit" or any(ty != "USize" for ty in fields)):
        raise ValueError(f"expected a fixed index result: {function}")
    context = f"kswiftk_{spec.name}_context"
    c_result, swift_result, _ = QUERY_RESULTS[spec.callback_result]
    callback_types = "".join(f", {QUERY_C_TYPES[ty]}" for ty in fields)
    callback = f"{c_result} (*callback)(void *{callback_types})"
    inputs_c = ["size_t count"] + [f"{QUERY_C_TYPES[ty]} {name}" for ty, name in spec.extra]
    args = ", ".join(["count"] + [name for _, name in spec.extra])
    tail = inputs_c + ["void *output", callback] if spec.decode else [callback] + inputs_c
    guard = "start > count || " if spec.check_start else ""
    # The token reader receives the initial parser_callbacks member. Fixed
    # results have a separate borrowed destination for this invocation only.
    c = [
        "",
        "typedef struct {",
        "    parser_callbacks tokens;",
        "    void *state;",
        f"    {callback};",
        f"}} {context};",
        *borrowed_query_callback(context, spec.symbol, "callback", spec.fields, spec.callback_result),
        f"uint64_t {spec.entry}(void *state, read_token_fn read_token, {', '.join(tail)}) {{",
        f"    if ({guard}!kswiftk_lean_bridge_prepare_thread()) {{ return UINT64_MAX; }}",
        f"    {context} io = {{",
        "        .tokens = {.state = state, .read_token = read_token},",
        f"        .state = {'output' if spec.decode else 'state'}, .callback = callback,",
        "    };",
        "    return kswiftk_lean_bridge_unpack_uint64(",
        f"        {spec.compute}((size_t)&io, {args}));",
        "}",
    ]
    reader = "    typealias Reader = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32"
    swift_fields = "".join(f", {QUERY_SWIFT_TYPES[ty]}" for ty in fields)
    signature = f"@convention(c) (UnsafeMutableRawPointer{swift_fields}) -> {swift_result}"
    if spec.decode:
        return c, borrowed_token_result_swift(spec, reader, signature)
    aliases = [reader, f"    typealias Callback = {signature}"]
    types = {"state": "UnsafeMutableRawPointer", "reader": "Reader", "callback": "Callback", "count": "Int"}
    types.update({name: QUERY_SWIFT_TYPES[ty] for ty, name in spec.extra})
    return c, borrowed_entry_swift(spec.name, spec.entry, aliases, list(types), types,
                                   {key: f"_ {key}: {ty}" for key, ty in types.items()}, "UInt64")


SOURCE_WINDOW_QUERY = "ParserProofs.Runtime.SourcePositionsFFI.computeWindow"


def borrowed_source_window(op):
    if (set(op) != {"abi", "function", "parameters", "result", "callback"}
            or op["function"] != SOURCE_WINDOW_QUERY
            or op["parameters"] != ["USize", "USize", "USize", "Int", "Int", "Bool"]
            or op["result"] != "ParserProofs.SourcePositions.Window"
            or op["callback"] != {"function": "ParserProofs.Runtime.SourcePositionsFFI.readLineStart",
                                   "parameters": ["USize", "USize"], "result": "USize"}):
        raise ValueError("unsupported borrowedQueryScan source window signature")
    c = [
        "",
        "typedef struct {",
        "    const size_t *starts;",
        "    size_t count;",
        "} kswiftk_source_line_index;",
        "",
        "size_t kswiftk_lean_source_read_line_start(size_t context, size_t index) {",
        "    const kswiftk_source_line_index *input = (const kswiftk_source_line_index *)context;",
        "    return index < input->count ? input->starts[index] : 0;",
        "}",
        "",
        "int32_t kswiftk_lean_source_window(const size_t *starts, size_t count, size_t file_size,",
        "                                  intptr_t coordinate, intptr_t character, uint8_t by_line,",
        "                                  size_t *line, size_t *start, size_t *stop) {",
        "    if (line == NULL || start == NULL || stop == NULL || (count != 0 && starts == NULL)) return 0;",
        "    if (!kswiftk_lean_bridge_prepare_thread()) return 0;",
        "    kswiftk_source_line_index index = {.starts = starts, .count = count};",
        "    lean_object *position = lean_int64_to_int(coordinate);",
        "    lean_object *window = kswiftk_lean_source_compute_window((size_t)&index, count, file_size, position,",
        "                                                            lean_int64_to_int(character), by_line);",
        "    *line = lean_usize_of_nat(lean_ctor_get(window, 0));",
        "    *start = lean_usize_of_nat(lean_ctor_get(window, 1));",
        "    *stop = lean_usize_of_nat(lean_ctor_get(window, 2));",
        "    lean_dec(window);",
        "    return 1;",
        "}",
    ]
    swift = [
        "struct SourceWindowQuery: Sendable {",
        "    private typealias Entry = @convention(c) (",
        "        UnsafePointer<Int>?, Int, Int, Int, Int, UInt8,",
        "        UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int>",
        "    ) -> Int32",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        '        guard let address = resolve("kswiftk_lean_source_window") else { return nil }',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ starts: UnsafeBufferPointer<Int>, fileSize: Int, coordinate: Int,",
        "              utf16Character: Int?) -> (line: Int, bytes: Range<Int>)? {",
        "        var line = 0",
        "        var start = 0",
        "        var stop = 0",
        "        guard entry(starts.baseAddress, starts.count, fileSize, coordinate, utf16Character ?? 0,",
        "                    utf16Character == nil ? 0 : 1, &line, &start, &stop) == 1 else { return nil }",
        "        return (line, start ..< stop)",
        "    }",
        "}",
    ]
    return c, swift


def borrowed_query_scans(operations):
    alias_names = {"ParserProofs.Runtime.ActualTypeAlias.member", "ParserProofs.Runtime.ActualTypeAlias.target"}
    aliases = [op for op in operations if op["function"] in alias_names]
    if aliases and (len(aliases) != 2 or {op["function"] for op in aliases} != alias_names):
        raise ValueError("actual typealias borrowed query must describe both target and member")
    byte_queries = [op for op in operations if op["function"] in BORROWED_BYTE_QUERY_EXPORTS]
    if byte_queries and (len(byte_queries) != len(BORROWED_BYTE_QUERY_EXPORTS)
                         or {op["function"] for op in byte_queries} != set(BORROWED_BYTE_QUERY_EXPORTS)):
        raise ValueError("annotation byte query requires both shared reader entries")
    emitted = {}
    for op in operations:
        if op["function"] == SOURCE_WINDOW_QUERY:
            emitted[op["function"]] = borrowed_source_window(op)
        elif op["function"] in alias_names:
            emitted[op["function"]] = borrowed_query_scan(
                op, shared_context="kswiftk_ActualTypeAliasBorrowedQuery_context",
                emit_adapter=op["function"] == min(alias_names))
        elif op["function"] == "ParserProofs.Runtime.DeflateBitReaderFFI.scan":
            emitted[op["function"]] = deflate_bit_reader(op)
        elif op["function"] in BORROWED_BYTE_QUERY_EXPORTS:
            emitted[op["function"]] = borrowed_byte_query(op, emit_adapter=op["function"] == min(BORROWED_BYTE_QUERY_EXPORTS))
        elif op["function"] in BORROWED_TOKEN_CALLBACKS:
            emitted[op["function"]] = borrowed_token_callback_scan(op)
        elif op["function"] in BORROWED_ARRAY_QUERY_EXPORTS:
            emitted[op["function"]] = borrowed_array_query(op)
        else:
            emitted[op["function"]] = borrowed_query_scan(op)
    return emitted


# Explicit ordered operation and callback ABI. The shared query callback
# renderer handles each result representation, including parameterless loaders.
MULTI_QUERY_EXPORTS = {
    "ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute": (
        "InlineUnboxedArgumentScan", "kswiftk_lean_parser_inline_argument_already_unboxed",
        "kswiftk_lean_inline_unboxed_argument_compute", ["UInt64", "UInt32", "UInt64"], "IO UInt64",
        [
            ("ParserProofs.Runtime.InlineUnboxedArgumentFFI.readCallee", "kswiftk_lean_inline_argument_read_callee", ["UInt64"], "UInt32"),
            ("ParserProofs.Runtime.InlineUnboxedArgumentFFI.readDefinitionWord", "kswiftk_lean_inline_argument_read_definition", ["UInt64", "UInt32"], "UInt64"),
        ],
        ["state", "arg0", "arg1", "query1", "words", "arg2"], "UnsafeRawPointer?", "const void *",
    ),
    "ParserProofs.Runtime.KlibCallableSignatureFFI.compute": (
        "KlibCallableSignatureBorrowedMultiQueryScan", "kswiftk_lean_klib_callable_signature",
        "kswiftk_lean_klib_callable_compute", ["UInt8", "USize", "USize"], "IO (Option String)",
        [
            ("ParserProofs.Runtime.KlibCallableSignatureFFI.readInput", "kswiftk_lean_klib_callable_input", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.KlibCallableSignatureFFI.resolveType", "kswiftk_lean_klib_callable_resolve", ["UInt64"], "IO (Option String)"),
        ],
        ["words", "count", "arg0", "arg1", "state", "query1", "emit"], "UnsafeMutableRawPointer?", "void *",
    ),
    "ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve": (
        "ImportedMethodBorrowedMultiQueryScan", "kswiftk_lean_parser_resolve_imported_method",
        "kswiftk_lean_imported_method_resolve", ["USize", "UInt64", "UInt8"], "IO UInt64",
        [
            ("ParserProofs.Runtime.ImportedMethodResolutionFFI.readWord", "kswiftk_lean_imported_method_read_word", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.ImportedMethodResolutionFFI.readSignature", "kswiftk_lean_imported_method_read_signature", ["UInt8", "USize"], "IO ByteArray"),
            ("ParserProofs.Runtime.ImportedMethodResolutionFFI.loadShape", "kswiftk_lean_imported_method_load_shape", ["USize"], "IO UInt64"),
        ],
        ["words", "arg0", "arg1", "arg2", "state", "query1", "query2"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.ConflictingClassUpperBounds.run": (
        "ConflictingClassUpperBoundsBorrowedMultiQueryScan", "kswiftk_lean_parser_conflicting_class_upper_bounds_pair_v1",
        "kswiftk_lean_conflicting_class_upper_bounds", ["USize"], "IO Unit",
        [
            ("ParserProofs.Runtime.ConflictingClassUpperBounds.boundKind", "kswiftk_lean_class_upper_bound_kind", ["USize"], "IO UInt8"),
            ("ParserProofs.Runtime.ConflictingClassUpperBounds.isSubtype", "kswiftk_lean_class_upper_bound_is_subtype", ["USize", "USize"], "IO Bool"),
            ("ParserProofs.Runtime.ConflictingClassUpperBounds.emitConflict", "kswiftk_lean_emit_conflicting_class_upper_bounds", ["USize", "USize"], "IO Unit"),
        ],
        ["state", "arg0", "query0", "query1", "out0", "out1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.FunctionValueSAMFFI.plan": (
        "FunctionValueSAMBorrowedMultiQueryScan", "kswiftk_lean_parser_function_value_sam_plan_v1",
        "kswiftk_lean_function_value_sam_plan", ["UInt8", "UInt64"], "IO UInt64",
        [
            ("ParserProofs.Runtime.FunctionValueSAMFFI.query", "kswiftk_lean_function_value_sam_query", ["UInt8", "UInt64", "UInt64"], "IO UInt64"),
            ("ParserProofs.Runtime.FunctionValueSAMFFI.writeBinding", "kswiftk_lean_function_value_sam_write_binding", ["UInt64", "UInt64"], "IO Unit"),
        ],
        ["arg0", "arg1", "state", "query0", "out0", "out1"], "UnsafeRawPointer", "void *",
    ),
    "ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute": (
        "ConstraintSolutionBorrowedMultiQueryScan", "kswiftk_lean_parser_select_constraint_solutions",
        "kswiftk_lean_constraint_solution_compute", ["USize", "UInt32"], "IO Bool",
        [
            ("ParserProofs.Runtime.ConstraintSolutionSelectionFFI.readInput", "kswiftk_lean_constraint_solution_read", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.ConstraintSolutionSelectionFFI.lowerCandidate", "kswiftk_lean_constraint_solution_lower", ["USize"], "UInt32"),
            ("ParserProofs.Runtime.ConstraintSolutionSelectionFFI.upperCandidate", "kswiftk_lean_constraint_solution_upper", ["USize"], "UInt32"),
            ("ParserProofs.Runtime.ConstraintSolutionSelectionFFI.isSubtype", "kswiftk_lean_constraint_solution_is_subtype", ["UInt32", "UInt32"], "Bool"),
            ("ParserProofs.Runtime.ConstraintSolutionSelectionFFI.emitDecision", "kswiftk_lean_constraint_solution_emit", ["UInt8", "USize", "UInt32", "UInt32"], "IO Unit"),
        ],
        ["words", "count", "arg0", "arg1", "state", "query1", "query2", "query3", "query4"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.ComponentOperatorExtensionFFI.compute": (
        "ComponentExtensionBorrowedMultiQueryScan", "kswiftk_lean_parser_select_component_extension",
        "kswiftk_lean_component_extension_compute", ["USize"], "IO UInt64",
        [
            ("ParserProofs.Runtime.ComponentOperatorExtensionFFI.loadFallback", "kswiftk_lean_component_extension_load_fallback", [], "IO USize"),
            ("ParserProofs.Runtime.ComponentOperatorExtensionFFI.readWord", "kswiftk_lean_component_extension_read", ["USize"], "IO UInt64"),
        ],
        ["state", "arg0", "query0", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.KlibExternalConstructorFFI.select": (
        "KlibConstructorBorrowedMultiQueryScan", "kswiftk_lean_parser_klib_external_constructor_select",
        "kswiftk_lean_klib_external_constructor_select", ["UInt64", "UInt64"], "UInt64",
        [
            ("ParserProofs.Runtime.KlibExternalConstructorFFI.readArity", "kswiftk_lean_klib_external_constructor_read_arity", ["UInt64"], "UInt64"),
            ("ParserProofs.Runtime.KlibExternalConstructorFFI.readCompatibility", "kswiftk_lean_klib_external_constructor_read_compatibility", ["UInt64", "UInt64"], "UInt8"),
        ],
        ["arg0", "arg1", "state", "query0", "query1"], "UnsafeRawPointer", "void *",
    ),
    "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift": (
        "FunctionCallableShapeBorrowedMultiQueryScan", "kswiftk_lean_parser_function_callable_shape_accepts",
        "kswiftk_lean_function_callable_shape_accepts", ["UInt8"] + ["Bool"] * 5 + ["UInt64"] * 3, "IO UInt64",
        [
            ("ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.dispatchMatches", "kswiftk_lean_function_callable_shape_dispatch_matches", [], "IO Bool"),
            ("ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.probeArgument", "kswiftk_lean_function_callable_shape_probe_argument", ["UInt64", "Bool"], "IO Bool"),
        ],
        ["state", "query0", "query1"] + [f"arg{i}" for i in range(9)], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.compute": (
        "TypeAnnotationScopeBorrowedMultiQueryScan", "kswiftk_lean_parser_type_annotation_parameter_scope",
        "kswiftk_lean_type_annotation_scope_compute", ["UInt32"], "IO UInt64",
        [
            ("ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.query", "kswiftk_lean_type_annotation_scope_query",
             ["UInt8", "UInt64"], "IO UInt64"),
            ("ParserProofs.Runtime.TypeAnnotationParameterScopeFFI.emit", "kswiftk_lean_type_annotation_scope_emit",
             ["UInt32", "UInt32"], "IO Unit"),
        ],
        ["state", "query0", "query1", "arg0"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.RuntimeArrayComponentFFI.compute": (
        "RuntimeArrayComponentBorrowedMultiQueryScan", "kswiftk_lean_parser_array_component_plan",
        "kswiftk_lean_array_component_plan", ["UInt32", "UInt32", "Bool"], "IO Unit",
        [
            ("ParserProofs.Runtime.RuntimeArrayComponentFFI.query", "kswiftk_lean_array_component_query", ["UInt8", "UInt32"], "IO UInt64"),
            ("ParserProofs.Runtime.RuntimeArrayComponentFFI.emit", "kswiftk_lean_array_component_emit", ["Bool", "UInt32"], "IO Unit"),
        ],
        ["state", "arg0", "arg1", "arg2", "query0", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.compute": (
        "ObjectLiteralOuterReceiversBorrowedMultiQueryScan", "kswiftk_lean_parser_object_literal_outer_receivers",
        "kswiftk_lean_object_outer_compute", ["UInt64", "UInt64"], "IO Unit",
        [
            ("ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.read", "kswiftk_lean_object_outer_read", ["UInt8", "UInt32"], "IO UInt64"),
            ("ParserProofs.Runtime.ObjectLiteralOuterReceiversFFI.emit", "kswiftk_lean_object_outer_emit", ["UInt8", "UInt32"], "IO Unit"),
        ],
        ["arg0", "arg1", "state", "query0", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.NestedCallTypeContainmentFFI.compute": (
        "NestedCallTypeContainsBorrowedMultiQueryScan", "kswiftk_lean_parser_nested_call_type_contains",
        "kswiftk_lean_nested_call_type_contains_compute", ["UInt32", "UInt8", "UInt64"], "UInt8",
        [
            ("ParserProofs.Runtime.NestedCallTypeContainmentFFI.readNodeWord", "kswiftk_lean_nested_call_type_read_node", ["UInt32"], "UInt64"),
            ("ParserProofs.Runtime.NestedCallTypeContainmentFFI.readChildWord", "kswiftk_lean_nested_call_type_read_child", ["UInt32", "USize"], "UInt64"),
        ],
        ["state", "arg0", "arg1", "arg2", "query0", "query1"], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.TypeVariableSearchFFI.search": (
        "TypeVariableSearchBorrowedMultiQueryScan", "kswiftk_lean_parser_contains_type_variable",
        "kswiftk_lean_type_variable_search", ["UInt32"], "IO Bool",
        [
            ("ParserProofs.Runtime.TypeVariableSearchFFI.loadNode", "kswiftk_lean_type_variable_load_node", ["UInt32"], "IO UInt64"),
            ("ParserProofs.Runtime.TypeVariableSearchFFI.readChild", "kswiftk_lean_type_variable_read_child", ["USize"], "IO UInt32"),
        ],
        ["arg0", "state", "query0", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute": (
        "NestedCallExpectedTypeBorrowedMultiQueryScan", "kswiftk_lean_parser_nested_call_expected_type",
        "kswiftk_lean_nested_call_expected_compute", ["UInt8", "UInt32", "UInt32"], "IO UInt64",
        [
            ("ParserProofs.Runtime.NestedCallExpectedTypeFFI.readShape", "kswiftk_lean_nested_call_expected_shape", ["UInt32"], "IO UInt64"),
            ("ParserProofs.Runtime.NestedCallExpectedTypeFFI.readArgument", "kswiftk_lean_nested_call_expected_argument", ["UInt32", "USize"], "IO UInt64"),
            ("ParserProofs.Runtime.NestedCallExpectedTypeFFI.isLinkedHashMap", "kswiftk_lean_nested_call_expected_is_linked_hash_map", [], "IO Bool"),
            ("ParserProofs.Runtime.NestedCallExpectedTypeFFI.emitInvariantArgument", "kswiftk_lean_nested_call_expected_emit_invariant_argument", ["UInt32"], "IO Unit"),
        ],
        ["arg0", "arg1", "arg2", "state", "query0", "query1", "query2", "query3"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.AnnotationConstantFFI.compute": (
        "AnnotationConstantBorrowedMultiQueryScan", "kswiftk_lean_parser_annotation_constant",
        "kswiftk_lean_annotation_constant_compute", ["UInt32"], "IO UInt64",
        [
            ("ParserProofs.Runtime.AnnotationConstantFFI.readNode", "kswiftk_lean_annotation_constant_read_node", ["UInt32"], "IO UInt64"),
            ("ParserProofs.Runtime.AnnotationConstantFFI.readArgument", "kswiftk_lean_annotation_constant_read_argument", ["UInt32", "USize"], "IO UInt32"),
        ],
        ["arg0", "state", "query0", "query1"], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift": (
        "JVMMetadataIndexedTypesBorrowedMultiQueryScan", "kswiftk_lean_parser_expand_jvm_metadata_type",
        "kswiftk_lean_jvm_metadata_type_expand", ["UInt64", "USize", "USize"], "IO Bool",
        [
            ("ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.loadNode", "kswiftk_lean_jvm_metadata_type_load", ["UInt64"], "IO UInt64"),
            ("ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.readChild", "kswiftk_lean_jvm_metadata_type_child", ["USize"], "IO UInt64"),
            ("ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.finishNode", "kswiftk_lean_jvm_metadata_type_finish", ["UInt64", "Bool"], "IO Bool"),
        ],
        ["arg0", "arg1", "arg2", "state", "query0", "query1", "query2"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.MavenDependencyTraversalFFI.compute": (
        "MavenDependencyTraversalBorrowedMultiQueryScan", "kswiftk_lean_parser_maven_dependency_traversal",
        "kswiftk_lean_maven_traversal_compute", ["USize", "USize"], "IO Unit",
        [
            ("ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded", "kswiftk_lean_maven_traversal_read_excluded", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge", "kswiftk_lean_maven_traversal_read_edge", ["USize"], "IO (UInt64 × UInt64 × Bool)"),
            ("ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor", "kswiftk_lean_maven_traversal_load_descriptor", ["UInt64"], "IO (USize × USize)"),
            ("ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest", "kswiftk_lean_maven_traversal_emit_request", ["UInt64", "Bool"], "IO Unit"),
            ("ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule", "kswiftk_lean_maven_traversal_finish_module", ["UInt64"], "IO Unit"),
        ],
        ["state", "arg0", "words", "arg1", "query1", "query2", "query3", "query4"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.KlibPublicSignatureFFI.run": (
        "KlibPublicSignatureBorrowedMultiQueryScan", "kswiftk_lean_parser_klib_public_signature",
        "kswiftk_lean_klib_public_signature_resolve", ["UInt64"], "IO UInt64",
        [
            ("ParserProofs.Runtime.KlibPublicSignatureFFI.readNode", "kswiftk_lean_klib_public_signature_read", ["UInt64", "UInt64"], "IO (UInt8 × UInt64 × UInt64)"),
            ("ParserProofs.Runtime.KlibPublicSignatureFFI.assembleNode", "kswiftk_lean_klib_public_signature_assemble", ["UInt64"], "IO Bool"),
        ],
        ["state", "query0", "query1", "arg0"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.TestSuiteHooksFFI.compute": (
        "TestSuiteHooksBorrowedMultiQueryScan", "kswiftk_lean_parser_test_suite_hooks",
        "kswiftk_lean_test_suite_hooks_compute", ["USize", "Bool"], "IO UInt64",
        [
            ("ParserProofs.Runtime.TestSuiteHooksFFI.readFlags", "kswiftk_lean_test_suite_hook_flags", ["USize"], "UInt8"),
            ("ParserProofs.Runtime.TestSuiteHooksFFI.nameLT", "kswiftk_lean_test_suite_hook_name_lt", ["USize", "USize"], "Bool"),
            ("ParserProofs.Runtime.TestSuiteHooksFFI.write", "kswiftk_lean_test_suite_hook_write", ["UInt64"], "IO Unit"),
        ],
        ["words", "arg0", "arg1", "state", "query1", "output", "capacity"], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.LocalOperatorExtensionFFI.compute": (
        "LocalOperatorExtensionBorrowedMultiQueryScan", "kswiftk_lean_parser_local_operator_extension",
        "kswiftk_lean_local_operator_extension_compute", ["USize", "UInt8", "UInt8"], "IO UInt64",
        [
            ("ParserProofs.Runtime.LocalOperatorExtensionFFI.query", "kswiftk_lean_local_operator_extension_query", ["USize", "USize"], "UInt8"),
            ("ParserProofs.Runtime.LocalOperatorExtensionFFI.writeWord", "kswiftk_lean_local_operator_extension_write", ["UInt64"], "IO Unit"),
        ],
        ["arg1", "arg2", "arg0", "state", "query0", "output", "capacity"], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.CallableReferenceTargetFFI.compute": (
        "CallableReferenceTargetBorrowedMultiQueryScan", "kswiftk_lean_parser_choose_callable_reference_target",
        "kswiftk_lean_callable_reference_target_compute", ["USize"], "IO UInt64",
        [
            ("ParserProofs.Runtime.CallableReferenceTargetFFI.readCandidate", "kswiftk_lean_callable_reference_read_candidate", ["USize"], "UInt32"),
            ("ParserProofs.Runtime.CallableReferenceTargetFFI.expectedContextCode", "kswiftk_lean_callable_reference_expected_context", [], "IO UInt8"),
            ("ParserProofs.Runtime.CallableReferenceTargetFFI.bindingCode", "kswiftk_lean_callable_reference_probe_binding", ["UInt8", "UInt32"], "IO UInt8"),
            ("ParserProofs.Runtime.CallableReferenceTargetFFI.allowsUnmatched", "kswiftk_lean_callable_reference_allows_unmatched", ["UInt32"], "IO Bool"),
        ],
        ["words", "arg0", "state", "query1", "query2", "query3"], "UnsafeRawPointer", "const void *",
    ),
    "ParserProofs.Runtime.NominalLayoutOrderFFI.compute": (
        "NominalLayoutOrderBorrowedMultiQueryScan", "kswiftk_lean_parser_nominal_layout_order",
        "kswiftk_lean_nominal_layout_compute", ["USize", "UInt64", "UInt64"], "IO Unit",
        [
            ("ParserProofs.Runtime.NominalLayoutOrderFFI.readRoot", "kswiftk_lean_nominal_layout_read_root", ["USize"], "UInt32"),
            ("ParserProofs.Runtime.NominalLayoutOrderFFI.loadParents", "kswiftk_lean_nominal_layout_load_parents", ["UInt32"], "IO USize"),
            ("ParserProofs.Runtime.NominalLayoutOrderFFI.readParent", "kswiftk_lean_nominal_layout_read_parent", ["USize"], "IO UInt32"),
            ("ParserProofs.Runtime.NominalLayoutOrderFFI.emit", "kswiftk_lean_nominal_layout_emit", ["UInt8", "UInt32"], "IO Unit"),
        ],
        ["words", "arg0", "arg1", "arg2", "state", "query1", "query2", "query3"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute": (
        "InlineMetadataDependenciesBorrowedMultiQueryScan", "kswiftk_lean_inline_metadata_dependencies",
        "kswiftk_lean_inline_metadata_dependencies_compute", ["USize"], "IO Unit",
        [
            ("ParserProofs.Runtime.InlineMetadataDependenciesFFI.readRoot", "kswiftk_lean_inline_metadata_root", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.InlineMetadataDependenciesFFI.loadRow", "kswiftk_lean_inline_metadata_load_row", ["UInt64"], "IO USize"),
            ("ParserProofs.Runtime.InlineMetadataDependenciesFFI.readEdge", "kswiftk_lean_inline_metadata_read_edge", ["USize"], "IO UInt64"),
            ("ParserProofs.Runtime.InlineMetadataDependenciesFFI.emitSymbol", "kswiftk_lean_inline_metadata_emit_symbol", ["UInt32"], "IO Unit"),
        ],
        ["words", "arg0", "state", "query1", "query2", "query3"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve": (
        "ImportedObjectDispatchBorrowedMultiQueryScan", "kswiftk_lean_parser_imported_object_dispatch_receivers",
        "kswiftk_lean_imported_object_dispatch_resolve", ["UInt64", "USize", "USize"], "IO UInt64",
        [
            ("ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.readWord", "kswiftk_lean_imported_object_dispatch_read_word", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.query", "kswiftk_lean_imported_object_dispatch_query", ["UInt8", "UInt64", "UInt64"], "IO UInt64"),
        ],
        ["words", "arg0", "arg1", "arg2", "state", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.EffectiveSAMFFI.compute": (
        "EffectiveSAMBorrowedMultiQueryScan", "kswiftk_lean_parser_effective_sam",
        "kswiftk_lean_sam_compute", ["USize", "USize"], "IO UInt64",
        [
            ("ParserProofs.Runtime.EffectiveSAMFFI.readConcreteKey", "kswiftk_lean_sam_read_concrete_key", ["USize"], "UInt64"),
            ("ParserProofs.Runtime.EffectiveSAMFFI.query", "kswiftk_lean_sam_query", ["UInt8", "UInt64", "UInt64"], "IO UInt64"),
        ],
        ["words", "arg0", "arg1", "state", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
    "ParserProofs.Runtime.JavaCheckedListFFI.compute": (
        "JavaCheckedListBorrowedMultiQueryScan", "kswiftk_lean_parser_java_checked_list",
        "kswiftk_lean_java_checked_list_compute", ["UInt64"], "UInt64",
        [
            ("ParserProofs.Runtime.JavaCheckedListFFI.readWord", "kswiftk_lean_java_checked_list_read", ["UInt64"], "UInt64"),
            ("ParserProofs.Runtime.JavaCheckedListFFI.liftedArity", "kswiftk_lean_java_checked_list_arity", ["USize"], "UInt64"),
        ],
        ["words", "arg0", "state", "query1"], "UnsafeMutableRawPointer", "void *",
    ),
}


# A transformed probe returns a raw tag and two initialized output words;
# the audited pure Lean function alone interprets that evidence.
MULTI_QUERY_TRANSFORMS = {
    "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsFromSwift": (
        "ParserProofs.Runtime.FunctionCallableArgumentShapeFFI.acceptsProbedArgument",
        "kswiftk_lean_function_callable_shape_argument_accepts", 1,
    ),
}


# Preserve the original Swift read-only view while keeping the writable
# context for the emit callback. C uses void* for each callback.
MULTI_QUERY_SWIFT_CONST_CALLBACKS = {
    "ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute": (1,),
    "ParserProofs.Runtime.NestedCallExpectedTypeFFI.compute": (0, 1, 2),
}


# Some IO Bool entries are boolean success/failure instead of tri-state.
MULTI_QUERY_BOOL_STATUS = {
    "ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute",
    "ParserProofs.Runtime.JVMMetadataIndexedTypesFFI.expandFromSwift",
}


# The first declared read is backed by the caller's borrowed word buffer,
# not a host callback. The registry preserves the physical count ABI even
# when Lean accepts UInt64 instead of USize.
BORROWED_WORD_QUERY_INPUTS = {
    "ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute": ("arg2", "size_t", "Int", "UnsafePointer<UInt32>?", "UInt32"),
    "ParserProofs.Runtime.KlibCallableSignatureFFI.compute": ("count", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve": ("arg0", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute": ("count", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.JavaCheckedListFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt64>", "UInt64"),
    "ParserProofs.Runtime.InlineMetadataDependenciesFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt64>", "UInt64"),
    "ParserProofs.Runtime.EffectiveSAMFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.MavenDependencyTraversalFFI.compute": ("arg1", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve": ("arg1", "size_t", "Int", "UnsafePointer<UInt64>?", "UInt64"),
    "ParserProofs.Runtime.NominalLayoutOrderFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt32>", "UInt32"),
    "ParserProofs.Runtime.CallableReferenceTargetFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt32>?", "UInt32"),
    "ParserProofs.Runtime.TestSuiteHooksFFI.compute": ("arg0", "size_t", "Int", "UnsafePointer<UInt8>", "UInt8"),
}

# A buffer may have fixed-width rows followed by a second counted region.
# Describe its physical extent, with checked size_t arithmetic, not copies.
BORROWED_WORD_QUERY_ROW_TAILS = {
    "ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve": (5, None),
    "ParserProofs.Runtime.ImportedObjectDispatchReceiversFFI.resolve": (3, "arg2"),
}

# Independently provided physical word count must agree with fixed-width rows.
BORROWED_WORD_QUERY_FIXED_ROWS = {
    "ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute": ("arg0", 4),
}

# Ordered callback arguments with checked indices/tags. Values name a captured
# count or a maximum tag; invalid callbacks never reach the host.
BORROWED_WORD_QUERY_CALLBACK_BOUNDS = {
    "ParserProofs.Runtime.ConstraintSolutionSelectionFFI.compute": {
        1: ((0, "arg0"),), 2: ((0, "arg0"),), 4: ((0, 2), (1, "arg0")),
    },
}

# Fixed header, prefix context words, then counted pairs; physical total
# determines the final Lean count argument, never a caller-asserted count.
BORROWED_WORD_QUERY_DERIVED_ROWS = {
    "ParserProofs.Runtime.KlibCallableSignatureFFI.compute": ("arg0", 7, "arg1", "arg2", 2, 2),
}

# Caller-supplied UTF-8 bytes are copied into one owned Lean String. Repeated
# writes keep the last value and release the previous object.
BORROWED_TEXT_SLOT_HELPER = [
    "typedef struct { lean_object *text; bool valid; } kswiftk_borrowed_text_slot;",
    "static void kswiftk_borrowed_set_text(void *output, const uint8_t *bytes, size_t count) {",
    "    if (!output) return;",
    "    kswiftk_borrowed_text_slot *slot = output;",
    "    if ((count != 0 && !bytes) || count > SIZE_MAX - sizeof(lean_string_object) - 1) { slot->valid = false; return; }",
    "    lean_object *text = lean_mk_string_from_bytes_unchecked(count == 0 ? \"\" : (const char *)bytes, count);",
    "    if (slot->text) lean_dec(slot->text);",
    "    slot->text = text;",
    "}",
]


def borrowed_word_query_names(word_type):
    if word_type not in ("UInt8", "UInt32", "UInt64"):
        raise ValueError(f"unsupported borrowed word type: {word_type}")
    suffix = {"UInt8": "_u8", "UInt32": "_u32", "UInt64": ""}[word_type]
    return QUERY_C_TYPES[word_type], "kswiftk_borrowed_query_words" + suffix, "kswiftk_borrowed_query_read_word" + suffix


def borrowed_word_query_helper(word_type):
    c_type, context, reader = borrowed_word_query_names(word_type)
    return [
        f"typedef struct {{ const {c_type} *words; size_t count; bool valid; }} {context};",
        f"static {c_type} {reader}({context} *words, uint64_t index) {{",
        "    if (index >= words->count) { words->valid = false; return 0; }",
        "    return words->words[(size_t)index];",
        "}",
    ]


# Some operations write a bounded word result directly into the caller's
# buffer. The final Lean count must agree with the number actually written.
BORROWED_WORD_QUERY_OUTPUTS = {
    "ParserProofs.Runtime.LocalOperatorExtensionFFI.compute": (1, "UnsafeMutablePointer<UInt64>?"),
    "ParserProofs.Runtime.TestSuiteHooksFFI.compute": (2, "UnsafeMutablePointer<UInt64>"),
}

BORROWED_WORD_OUTPUT_HELPER = [
    "typedef struct { uint64_t *words; size_t capacity; size_t written; bool valid; } kswiftk_borrowed_query_output;",
    "static void kswiftk_borrowed_query_write_word(kswiftk_borrowed_query_output *output, uint64_t value) {",
    "    if (output->written >= output->capacity) { output->valid = false; return; }",
    "    output->words[output->written++] = value;",
    "}",
]


# Some legacy ABIs expose individual result destinations. Validate them only
# when Lean writes; operations that do not produce a binding leave them intact.
# A legacy preparation-first entry may never invoke a host callback. Keep
# unused nil callbacks legal, guard invoked callbacks in the adapter.
MULTI_QUERY_LAZY_PREPARATION = {
    "ParserProofs.Runtime.ImportedMethodResolutionFFI.resolve",
}

MULTI_QUERY_DIRECT_OUTPUTS = {
    "ParserProofs.Runtime.ConflictingClassUpperBounds.run": (2, ("USize", "USize")),
    "ParserProofs.Runtime.FunctionValueSAMFFI.plan": (1, ("UInt64", "UInt64")),
}


def borrowed_entry_swift(name, entry, aliases, order, swift_types, swift_decls, swift_result):
    swift = [
        f"struct {name}: Sendable {{",
        *aliases,
        f"    private typealias Entry = @convention(c) ({', '.join(swift_types[key] for key in order)}) -> {swift_result}",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        f"    func call({', '.join(swift_decls[key] for key in order)}) -> {swift_result} {{",
        f"        entry({', '.join(order)})",
        "    }",
        "}",
    ]
    return swift


def gc_root_liveness_scan(op):
    # Mutating the two block-major bit matrices in place is part of this ABI.
    # The bounded C kernel owns the scratch matrix and borrows the output.
    namespace = "ParserProofs.Runtime.GCRootLivenessFFI."
    callbacks = [
        {"function": namespace + "input", "parameters": ["USize", "USize"], "result": "UInt64"},
        {"function": namespace + "getWord", "parameters": ["USize", "Bool", "USize"], "result": "IO UInt64"},
        {"function": namespace + "setWord", "parameters": ["USize", "Bool", "USize", "UInt64"], "result": "IO Unit"},
    ]
    if op != {"abi": "borrowedMultiQueryScan", "function": namespace + "compute",
              "parameters": ["USize", "USize"], "result": "IO UInt64", "callbacks": callbacks}:
        raise ValueError("unsupported GC root liveness buffer signature")
    entry = "kswiftk_lean_parser_gc_root_liveness"
    c = [
        f"uint64_t {entry}(const uint64_t *input, size_t count, uint64_t *output, size_t capacity) {{",
        "    return kswiftk_lean_bridge_run_gc_root_liveness(input, count, output, capacity,",
        "        kswiftk_lean_gc_root_liveness_compute);",
        "}",
    ]
    swift = [
        "struct GCRootLivenessScan: Sendable {",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt64>?, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ input: [UInt64], output: inout [UInt64]) -> Bool {",
        "        input.withUnsafeBufferPointer { words in",
        "            output.withUnsafeMutableBufferPointer { rows in",
        "                entry(words.baseAddress, words.count, rows.baseAddress, rows.count) == UInt64(rows.count)",
        "            }",
        "        }",
        "    }",
        "}",
    ]
    return c, swift


def lambda_arrow_scan(op):
    namespace = "ParserProofs.Runtime.LambdaArrowSelectionFFI."
    parameters = ["USize", "USize"]
    callbacks = [
        {"function": "TypeArguments.FFI.readToken", "parameters": parameters, "result": "UInt32"},
        {"function": namespace + "prefixValid", "parameters": parameters, "result": "UInt8"},
    ]
    if op != {"abi": "borrowedMultiQueryScan", "function": namespace + "lambdaArrowSelectionFrom",
              "parameters": parameters, "result": "UInt64", "callbacks": callbacks}:
        raise ValueError("unsupported lambda arrow callback signature")
    # The shared readToken adapter in Bridge.c requires parser_callbacks.
    c = """
typedef uint8_t (*kswiftk_prefix_valid_fn)(void *, size_t);

uint8_t kswiftk_lean_lambda_arrow_prefix_valid(size_t context, size_t index) {
    parser_callbacks *callbacks = (parser_callbacks *)context;
    kswiftk_prefix_valid_fn *validate = callbacks->feature;
    return (*validate)(callbacks->state, index);
}

uint64_t kswiftk_lean_parser_lambda_arrow_selection(
    void *state, read_token_fn read_token, kswiftk_prefix_valid_fn prefix_valid, size_t count
) {
    if (!read_token || !prefix_valid || !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    parser_callbacks callbacks = {.state = state, .read_token = read_token, .feature = &prefix_valid};
    return kswiftk_lean_lambda_arrow_selection((size_t)&callbacks, count);
}
""".splitlines()
    swift = """
struct LambdaArrowScan: Sendable {
    private typealias Reader = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt32
    private typealias Prefix = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt8
    private typealias Entry = @convention(c) (UnsafeMutableRawPointer, Reader, Prefix, Int) -> UInt64
    private typealias Queries = (token: (Int) -> UInt32, prefix: (Int) -> Bool)
    private let entry: Entry

    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_lean_parser_lambda_arrow_selection") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }

    func call(count: Int, readToken: (Int) -> UInt32, prefixValid: (Int) -> Bool) -> UInt64 {
        guard count >= 0 else { return .max }
        return withoutActuallyEscaping(readToken) { token in
            withoutActuallyEscaping(prefixValid) { prefix in
                var queries: Queries = (token, prefix)
                return withUnsafeMutablePointer(to: &queries) { state in
                    entry(state, { raw, index in
                        raw.assumingMemoryBound(to: Queries.self).pointee.token(index)
                    }, { raw, end in
                        raw.assumingMemoryBound(to: Queries.self).pointee.prefix(end) ? 1 : 0
                    }, count)
                }
            }
        }
    }
}
""".splitlines()
    return c, swift


def borrowed_multi_query_scan(op):
    function = op["function"]
    if function == "ParserProofs.Runtime.LambdaArrowSelectionFFI.lambdaArrowSelectionFrom":
        return lambda_arrow_scan(op)
    if function == "ParserProofs.Runtime.GCRootLivenessFFI.compute":
        return gc_root_liveness_scan(op)
    transform = MULTI_QUERY_TRANSFORMS.get(function)
    keys = {"abi", "function", "parameters", "result", "callbacks"}
    if transform:
        keys.add("transform")
    if function not in MULTI_QUERY_EXPORTS or set(op) != keys:
        raise ValueError(f"unsupported borrowedMultiQueryScan signature: {function}")
    name, entry, compute, inputs, result, callbacks, order, swift_state, state_type = MULTI_QUERY_EXPORTS[function]
    expected = [{"function": callback, "parameters": ["USize"] + params, "result": output}
                for callback, _, params, output in callbacks]
    if op["parameters"] != ["USize"] + inputs or op["result"] != result or op["callbacks"] != expected:
        raise ValueError(f"unsupported borrowedMultiQueryScan shape: {function}")
    if transform:
        transform_name, transform_symbol, transform_index = transform
        if op["transform"] != {"function": transform_name,
                               "parameters": ["UInt8", "UInt64", "UInt64"], "result": "Bool"}:
            raise ValueError(f"unsupported borrowedMultiQueryScan transform: {function}")
    context = f"kswiftk_{name}_context"
    c_decls = {"state": f"{state_type}state"}
    swift_decls = {"state": f"_ state: {swift_state}"}
    swift_types = {"state": swift_state}
    fields = []
    adapters = []
    aliases = []
    initializers = [".state = state"]
    args = [f"arg{i}" for i in range(len(inputs))]
    # Lean indexes instructions with UInt64. The borrowed buffer ABI uses
    # size_t for its count and callback index, including on 32-bit hosts.
    inline_argument = function == "ParserProofs.Runtime.InlineUnboxedArgumentFFI.compute"
    for arg, ty in zip(args, inputs):
        if inline_argument and arg == "arg0":
            ty = "USize"
        c_decls[arg] = f"{QUERY_C_TYPES[ty]} {arg}"
        swift_decls[arg] = f"_ {arg}: {QUERY_SWIFT_TYPES[ty]}"
        swift_types[arg] = QUERY_SWIFT_TYPES[ty]
    word_input = BORROWED_WORD_QUERY_INPUTS.get(function)
    extent_checks = []
    fixed_rows = BORROWED_WORD_QUERY_FIXED_ROWS.get(function)
    bounds = BORROWED_WORD_QUERY_CALLBACK_BOUNDS.get(function, {})
    if word_input:
        count_arg, count_type, swift_count, swift_pointer, word_type = word_input
        word_c_type, word_context, word_reader = borrowed_word_query_names(word_type)
        c_decls["words"] = f"const {word_c_type} *words"
        swift_decls["words"] = f"_ words: {swift_pointer}"
        swift_types["words"] = swift_pointer
        c_decls[count_arg] = f"{count_type} {count_arg}"
        swift_decls[count_arg] = f"_ {count_arg}: {swift_count}"
        swift_types[count_arg] = swift_count
        fields.append(f"{word_context} words;")
        extent = count_arg
        if function in BORROWED_WORD_QUERY_ROW_TAILS:
            stride, tail = BORROWED_WORD_QUERY_ROW_TAILS[function]
            if stride < 1 or count_type != "size_t" or (tail is not None and (tail == count_arg or inputs[args.index(tail)] != "USize")):
                raise ValueError(f"unsupported borrowed word extent: {function}")
            extent = "word_count"
            limit = "SIZE_MAX" if tail is None else f"(SIZE_MAX - {tail})"
            trailing = "" if tail is None else f" + {tail}"
            extent_checks = [
                f"    if ({count_arg} > {limit} / {stride}) return UINT64_MAX;",
                f"    size_t {extent} = {stride} * {count_arg}{trailing};",
            ]
        if fixed_rows:
            row_arg, stride = fixed_rows
            if stride < 1 or count_arg in args or inputs[args.index(row_arg)] != "USize" or count_type != "size_t":
                raise ValueError(f"unsupported fixed row extent: {function}")
            extent_checks = [f"    if ({row_arg} > SIZE_MAX / {stride} || {count_arg} != {row_arg} * {stride}) return 0;"]
        if function in BORROWED_WORD_QUERY_DERIVED_ROWS:
            flag, max_flag, prefix, derived, header, stride = BORROWED_WORD_QUERY_DERIVED_ROWS[function]
            if (count_arg in args or inputs[args.index(flag)] != "UInt8" or inputs[args.index(prefix)] != "USize"
                    or inputs[args.index(derived)] != "USize" or header < 1 or stride < 1 or not 0 <= max_flag <= 255):
                raise ValueError(f"unsupported derived row extent: {function}")
            extent_checks = [
                f"    if (!words || {count_arg} < {header} || {prefix} > {count_arg} - {header} || ({count_arg} - {header} - {prefix}) % {stride} != 0 || {flag} > {max_flag}) return -1;",
                f"    size_t {derived} = ({count_arg} - {header} - {prefix}) / {stride};",
            ]
        initializers.append(f".words = {{words, {extent}, true}}")
        captured = sorted({bound for pairs in bounds.values() for _, bound in pairs if isinstance(bound, str)})
        for arg in captured:
            if inputs[args.index(arg)] != "USize":
                raise ValueError(f"unsupported callback count: {function}")
            fields.append(f"size_t {arg};")
            initializers.append(f".{arg} = {arg}")
    direct_output = MULTI_QUERY_DIRECT_OUTPUTS.get(function)
    if direct_output:
        direct_index, types = direct_output
        for j, ty in enumerate(types):
            key = f"out{j}"
            c_decls[key] = f"{QUERY_C_TYPES[ty]} *{key}"
            swift_types[key] = f"UnsafeMutablePointer<{QUERY_RESULTS['IO ' + ty][1]}>"
            swift_decls[key] = f"_ {key}: {swift_types[key]}"
            fields.append(c_decls[key] + ";")
            initializers.append(f".{key} = {key}")
    word_output = BORROWED_WORD_QUERY_OUTPUTS.get(function)
    if word_output:
        writer_index, swift_output = word_output
        if result != "IO UInt64":
            raise ValueError(f"borrowed output requires an IO word count: {function}")
        c_decls["output"], c_decls["capacity"] = "uint64_t *output", "size_t capacity"
        swift_decls["output"], swift_decls["capacity"] = f"_ output: {swift_output}", "_ capacity: Int"
        swift_types["output"], swift_types["capacity"] = swift_output, "Int"
        fields.append("kswiftk_borrowed_query_output output;")
        initializers.append(".output = {output, capacity, 0, true}")
    if result == "IO (Option String)":
        aliases.append("    typealias WriteText = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<UInt8>?, Int) -> Void")
        c_decls["emit"] = "void (*emit)(void *, const uint8_t *, size_t)"
        swift_decls["emit"] = "_ emit: WriteText"
        swift_types["emit"] = "WriteText"
    for i, (_, query, params, output) in enumerate(callbacks):
        if direct_output and i == direct_index:
            if tuple(params) != types or output != "IO Unit":
                raise ValueError(f"unsupported direct output shape: {function}")
            decls = "".join(f", {QUERY_C_TYPES[ty]} value{j}" for j, ty in enumerate(types))
            missing = " || ".join(f"!callbacks->out{j}" for j in range(len(types)))
            adapters.extend([
                f"lean_object *{query}(size_t context{decls}) {{",
                f"    const {context} *callbacks = (const {context} *)context;",
                f'    if ({missing}) return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string("Missing borrowed query output")));',
                *[f"    *callbacks->out{j} = value{j};" for j in range(len(types))],
                "    return lean_io_result_mk_ok(lean_box(0));",
                "}",
            ])
            continue
        if word_output and i == writer_index:
            if params != ["UInt64"] or output != "IO Unit":
                raise ValueError(f"unsupported borrowed word writer shape: {function}")
            adapters.extend([
                f"lean_object *{query}(size_t context, uint64_t value) {{",
                f"    {context} *callbacks = ({context} *)context;",
                "    kswiftk_borrowed_query_write_word(&callbacks->output, value);",
                "    return lean_io_result_mk_ok(lean_box(0));",
                "}",
            ])
            continue
        if word_input and i == 0:
            if len(params) != 1 or params[0] not in ("USize", "UInt64") or output != word_type:
                raise ValueError(f"unsupported borrowed word reader shape: {function}")
            adapters.extend([
                f"{word_c_type} {query}(size_t context, {QUERY_C_TYPES[params[0]]} index) {{",
                f"    {context} *callbacks = ({context} *)context;",
                f"    return {word_reader}(&callbacks->words, index);",
                "}",
            ])
            continue
        field = f"query{i}"
        product = QUERY_PRODUCT_RESULTS.get(output)
        physical_result = "IO " + product[0][product[1]] if product else output
        c_result, swift_result, _ = QUERY_RESULTS[physical_result]
        if output == "IO USize":
            swift_result = "Int"
        host_params = ["USize", "UInt32"] if inline_argument else params
        c_types = "".join(f", {QUERY_C_TYPES[ty]}" for ty in host_params)
        swift_args = "".join(f", {QUERY_SWIFT_TYPES[ty]}" for ty in host_params)
        if output == "IO ByteArray":
            c_types += ", size_t *"
            swift_args += ", UnsafeMutablePointer<Int>"
        if output == "IO (Option String)":
            c_types += ", void *, void (*)(void *, const uint8_t *, size_t)"
            swift_args += ", UnsafeMutableRawPointer?, WriteText"
        if product:
            leaves, _, outputs = product
            c_types += "".join(f", {QUERY_C_TYPES[leaves[i]]} *" for i in outputs)
            swift_args += "".join(f", UnsafeMutablePointer<{QUERY_RESULTS['IO ' + leaves[i]][1]}>" for i in outputs)
        query_transform = transform_symbol if transform and i == transform_index else None
        if query_transform:
            c_types += ", uint64_t *, uint64_t *"
            swift_args += ", UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>"
        c_decl = f"{c_result} (*{field})({state_type}{c_types})"
        c_decls[field] = c_decl
        fields.append(c_decl + ";")
        initializers.append(f".{field} = {field}")
        guards = []
        for index, bound in bounds.get(i, ()):
            if not word_input or output not in ("UInt32", "IO Unit"):
                raise ValueError(f"unsupported bounded callback shape: {function}")
            if isinstance(bound, str) and params[index] == "USize":
                guards.append(f"input{index} >= callbacks->{bound}")
            elif isinstance(bound, int) and params[index] == "UInt8" and 0 <= bound <= 255:
                guards.append(f"input{index} > {bound}")
            else:
                raise ValueError(f"unsupported callback bound: {function}")
        adapters.extend(borrowed_query_callback(context, query, field,
                          [(ty, f"input{j}") for j,ty in enumerate(params)], output, query_transform, guards, lazy=bool(direct_output) or function in MULTI_QUERY_LAZY_PREPARATION))
        alias = f"Query{i}"
        callback_state = "UnsafeRawPointer" if i in MULTI_QUERY_SWIFT_CONST_CALLBACKS.get(function, ()) else swift_state
        aliases.append(f"    typealias {alias} = @convention(c) ({callback_state}{swift_args}) -> {swift_result}")
        swift_decls[field] = f"_ {field}: {alias}"
        swift_types[field] = alias
    compute_call = f"{compute}((size_t)&callbacks, {', '.join(args)})"
    c_result, swift_result, failure = {
        "IO Unit": ("int32_t", "Int32", "0"),
        "IO Bool": ("int32_t", "Int32", "-1"),
        "IO (Option String)": ("int32_t", "Int32", "-1"),
        "UInt8": ("uint8_t", "UInt8", "UINT8_MAX"),
        "UInt64": ("uint64_t", "UInt64", "UINT64_MAX"),
        "IO UInt64": ("uint64_t", "UInt64", "UINT64_MAX"),
    }[result]
    if function in MULTI_QUERY_BOOL_STATUS:
        failure = "0"
    if result == "IO Unit":
        completion = [f"    lean_object *result = {compute_call};",
                      "    bool ok = lean_io_result_is_ok(result);",
                      "    lean_dec_ref(result);",
                      "    return callbacks.words.valid && ok;" if word_input else "    return ok;"]
    elif result == "IO Bool":
        expression = (
            "lean_io_result_is_ok(result) && lean_unbox(lean_io_result_get_value(result))"
            if function in MULTI_QUERY_BOOL_STATUS else
            "lean_io_result_is_ok(result) ? (int32_t)lean_unbox(lean_io_result_get_value(result)) : -1"
        )
        completion = [f"    lean_object *result = {compute_call};",
                      f"    int32_t matches = {expression};",
                      "    lean_dec_ref(result);",
                      f"    return callbacks.words.valid ? matches : {failure};" if word_input else "    return matches;"]
    elif result == "IO (Option String)":
        completion = [
            f"    lean_object *result = {compute_call};",
            "    if (!callbacks.words.valid || !lean_io_result_is_ok(result)) { lean_dec_ref(result); return -1; }",
            "    lean_object *option = lean_io_result_get_value(result);",
            "    int32_t status = 0;",
            "    if (!lean_is_scalar(option)) {",
            "        lean_object *text = lean_ctor_get(option, 0);",
            "        emit(state, (const uint8_t *)lean_string_cstr(text), lean_string_size(text) - 1);",
            "        status = 1;",
            "    }",
            "    lean_dec_ref(result);",
            "    return status;",
        ]
    else:
        compute_return = f"kswiftk_lean_bridge_unpack_uint64({compute_call})" if result == "IO UInt64" else compute_call
        if word_input or word_output:
            checks = []
            if word_input:
                checks.append("callbacks.words.valid")
            if word_output:
                checks.extend(["callbacks.output.valid", "callbacks.output.written == result"])
            completion = [f"    uint64_t result = {compute_return};",
                          f"    return {' && '.join(checks)} ? result : UINT64_MAX;"]
        else:
            completion = [f"    return {compute_return};"]
    callback_guards = [f"!query{i}" for i in range(len(callbacks))
                       if (not word_input or i != 0) and (not word_output or i != writer_index)]
    if word_input and function not in BORROWED_WORD_QUERY_DERIVED_ROWS:
        callback_guards.insert(0, f"({extent} != 0 && !words)")
    if result == "IO (Option String)":
        callback_guards.append("!emit")
    preparation = []
    if direct_output or function in MULTI_QUERY_LAZY_PREPARATION:
        callback_guards = [f"({extent} != 0 && !words)"] if word_input else []
        preparation = [f"    if (!kswiftk_lean_bridge_prepare_thread()) return {failure};"]
    elif fixed_rows:
        preparation = [f"    if (!kswiftk_lean_bridge_prepare_thread()) return {failure};"]
        callback_guards.insert(0, "!state")
    else:
        callback_guards.append("!kswiftk_lean_bridge_prepare_thread()")
    c = [
        "",
        f"typedef struct {{ {state_type}state; {' '.join(fields)} }} {context};",
        *adapters,
        f"{c_result} {entry}({', '.join(c_decls[key] for key in order)}) {{",
        *preparation,
        *extent_checks,
        *([f"    if ({' || '.join(callback_guards)}) return {failure};"] if callback_guards else []),
        *(["    if (capacity != 0 && !output) return UINT64_MAX;"] if word_output else []),
        f"    {context} callbacks = {{ {', '.join(initializers)} }};",
        *completion,
        "}",
    ]
    swift = borrowed_entry_swift(name, entry, aliases, order, swift_types, swift_decls, swift_result)
    if inline_argument:
        swift.extend("""
extension InlineUnboxedArgumentScan {
    enum Definition {
        case copy(UInt32), call(UInt32)
    }

    // Decode only the slot requested by Lean. Keep the C thunk noncapturing
    // so a long backwards scan never retains a Swift closure on every read.
    static func read<Instruction>(
        _ base: UnsafeRawPointer, at index: Int, as type: Instruction.Type,
        definition: (Instruction) -> Definition?
    ) -> UInt64 {
        switch definition(base.assumingMemoryBound(to: type)[index]) {
        case let .copy(source): (1 << 32) | UInt64(source)
        case let .call(callee): (2 << 32) | UInt64(callee)
        case nil: 0
        }
    }

    func call<Instruction>(
        _ instructions: [Instruction], argument: UInt32, callees: [UInt32], read: Query1
    ) -> Bool? {
        let answer = instructions.withUnsafeBufferPointer { body in
            callees.withUnsafeBufferPointer { ids in
                entry(body.baseAddress.map(UnsafeRawPointer.init), body.count, argument, read, ids.baseAddress, ids.count)
            }
        }
        return switch answer {
        case 0: false
        case 1: true
        default: nil
        }
    }
}
""".splitlines())
    return c, swift


# Shared bounded borrowed byte read used by both scalar events and archive/
# classfile event carriers. A reader with an invalid flag can retain a
# failing read even if a scanner returns an otherwise successful status.
def borrowed_byte_support():
    return [
        "static inline uint8_t kswiftk_borrowed_byte_at(const uint8_t *bytes, size_t count, uint64_t offset, bool *invalid) {",
        "    if (offset < count) return bytes[offset];",
        "    if (invalid) *invalid = true;",
        "    return 0;",
        "}",
    ]


BORROWED_BYTE_DIGESTS = {
    "ParserProofs.Runtime.FileFingerprintSHA256.digest": (
        "FileFingerprintDigest", "kswiftk_lean_file_sha256", 32,
    ),
}


def borrowed_byte_digest(op):
    function = op["function"]
    namespace = function.rsplit(".", 1)[0]
    dimensions = ["USize", "USize"]
    if (function not in BORROWED_BYTE_DIGESTS
            or set(op) != {"abi", "function", "parameters", "result", "callbacks"}
            or op["parameters"] != dimensions or op["result"] != "ByteArray"
            or op["callbacks"] != [
                {"function": namespace + ".readByte", "parameters": dimensions, "result": "UInt8"},
                {"function": namespace + ".readWord", "parameters": dimensions, "result": "UInt32"},
            ]):
        raise ValueError(f"unsupported borrowedByteScan digest signature: {function}")
    name, entry, length = BORROWED_BYTE_DIGESTS[function]
    context = f"{entry}_input"
    c = [
        "",
        f"typedef struct {{ const uint8_t *bytes; size_t count; }} {context};",
        f"uint8_t {entry}_read_byte(size_t context, size_t index) {{",
        f"    const {context} *input = (const {context} *)context;",
        "    return kswiftk_borrowed_byte_at(input->bytes, input->count, index, NULL);",
        "}",
        f"uint32_t {entry}_read_word(size_t context, size_t index) {{",
        f"    const {context} *input = (const {context} *)context;",
        "    if (index > input->count || input->count - index < 4) return 0;",
        "    const uint8_t *bytes = input->bytes + index;",
        "    return ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |",
        "        ((uint32_t)bytes[2] << 8) | (uint32_t)bytes[3];",
        "}",
        f"int32_t {entry}(const uint8_t *bytes, size_t count, uint8_t *output) {{",
        "    if ((!bytes && count) || !output || !kswiftk_lean_bridge_prepare_thread()) return 0;",
        f"    {context} input = {{.bytes = bytes, .count = count}};",
        f"    lean_object *digest = {entry}_digest((size_t)&input, count);",
        f"    bool valid = lean_sarray_size(digest) == {length};",
        f"    if (valid) memcpy(output, lean_sarray_cptr(digest), {length});",
        "    lean_dec(digest);",
        "    return valid;",
        "}",
    ]
    swift = [
        f"struct {name}: Sendable {{",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>) -> Int32",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ bytes: UnsafeRawBufferPointer) -> [UInt8]? {",
        f"        var output = [UInt8](repeating: 0, count: {length})",
        "        guard entry(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, &output) == 1 else { return nil }",
        "        return output",
        "    }",
        "}",
    ]
    return c, swift


BORROWED_BYTE_EVENT_SCAN_EXPORTS = {
    "ParserProofs.Runtime.ZipDirectoryFFI.decodeDirectory": (
        "ZipDirectoryBorrowedByteEventScan", "kswiftk_lean_parser_decode_zip_directory",
        "kswiftk_lean_zip_decode",
        ("ParserProofs.Runtime.ZipDirectoryFFI.readByte", "kswiftk_lean_zip_read_byte"),
        ("ParserProofs.Runtime.ZipDirectoryFFI.emitEntry", "kswiftk_lean_zip_emit_entry"),
        ("ParserProofs.Runtime.ZipDirectoryFFI.setErrorName", "kswiftk_lean_zip_set_error_name"),
    ),
}


def numeric_literal_scan(op):
    namespace = "ParserProofs.Runtime.NumericLiteralScanFFI."
    callbacks = [
        {"function": namespace + "byteAt", "parameters": ["USize", "USize"], "result": "UInt8"},
        {"function": namespace + "emit", "parameters": ["USize", "UInt64"], "result": "BaseIO UInt8"},
    ]
    if op != {"abi": "borrowedByteEventScan", "function": namespace + "scan",
              "parameters": ["USize"] * 4, "result": "BaseIO UInt64", "callbacks": callbacks}:
        raise ValueError("unsupported numeric literal callback signature")
    c = """
typedef struct {
    const uint8_t *bytes;
    size_t count;
    uint64_t *diags;
    size_t capacity, written;
    bool invalid;
} kswiftk_numeric_literal_scan;

uint8_t kswiftk_lean_numeric_literal_byte_at(size_t context, size_t index) {
    kswiftk_numeric_literal_scan *scan = (kswiftk_numeric_literal_scan *)context;
    return kswiftk_borrowed_byte_at(scan->bytes, scan->count, index, &scan->invalid);
}

uint8_t kswiftk_lean_numeric_literal_emit(size_t context, uint64_t word) {
    kswiftk_numeric_literal_scan *scan = (kswiftk_numeric_literal_scan *)context;
    if (scan->written >= scan->capacity || word == UINT64_MAX) return 0;
    scan->diags[scan->written++] = word;
    return 1;
}

uint64_t kswiftk_lean_parser_numeric_literal_scan(
    const uint8_t *bytes, size_t count, size_t start, size_t cursor, uint64_t *diags, size_t capacity
) {
    if (!bytes || start > cursor || cursor >= count || (!diags && capacity) ||
        !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;
    kswiftk_numeric_literal_scan scan = {bytes, count, diags, capacity, 0, false};
    uint64_t header = kswiftk_lean_numeric_literal_scan((size_t)&scan, count, start, cursor);
    return !scan.invalid && (header & 255) == scan.written ? header : UINT64_MAX;
}
""".splitlines()
    swift = """
struct NumericLiteralByteScan: Sendable {
    struct Result {
        var kind: Int
        var endPos: Int
        var diags: [(code: Int, variant: Int, start: Int, end: Int)]
    }

    private typealias Entry = @convention(c) (
        UnsafeRawPointer, Int, Int, Int, UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64
    private let entry: Entry

    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_lean_parser_numeric_literal_scan") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }

    func call(_ bytes: UnsafeRawBufferPointer, start: Int, cursor: Int) -> Result? {
        guard start >= 0, cursor >= start, cursor < bytes.count, let base = bytes.baseAddress else { return nil }
        // The lexer accepts fewer than 64 diagnostics. Borrow scratch space
        // for that bound without allocating a second array of packed words.
        return withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 63) { words in
            let header = entry(base, bytes.count, start, cursor, words.baseAddress, words.count)
            let count = Int(header & 0xFF)
            guard header != .max, count <= words.count,
                  let end = Int(exactly: header >> 12), end >= start, end <= bytes.count else { return nil }
            var result = Result(kind: Int((header >> 8) & 0xF), endPos: end, diags: [])
            result.diags.reserveCapacity(count)
            for index in 0 ..< count {
                let word = words[index]
                guard word != .max else { return nil }
                result.diags.append((
                    code: Int((word >> 56) & 0xF), variant: Int(word >> 60),
                    start: Int((word >> 28) & 0x0FFFFFFF), end: Int(word & 0x0FFFFFFF)
                ))
            }
            return result
        }
    }
}
""".splitlines()
    return c, swift


def declaration_identifier_scan(op):
    namespace = "ParserProofs.Runtime.DeclarationIdentifiersFFI."
    callbacks = [
        {"function": namespace + "byteAt", "parameters": ["USize"] * 2, "result": "UInt8"},
        {"function": namespace + "emit", "parameters": ["USize"] * 3, "result": "BaseIO UInt8"},
    ]
    if op != {"abi": "borrowedByteEventScan", "function": namespace + "identifierSpans",
              "parameters": ["USize", "USize"], "result": "BaseIO UInt8", "callbacks": callbacks}:
        raise ValueError("unsupported declaration identifier callback signature")
    c = """
typedef void (*kswiftk_identifier_span_fn)(const void *, size_t, size_t);
typedef struct {
    const uint8_t *bytes;
    size_t count;
    const void *state;
    kswiftk_identifier_span_fn emit;
    bool invalid;
} kswiftk_identifier_scan;

uint8_t kswiftk_lean_declaration_identifier_byte_at(size_t context, size_t index) {
    kswiftk_identifier_scan *io = (kswiftk_identifier_scan *)context;
    return kswiftk_borrowed_byte_at(io->bytes, io->count, index, &io->invalid);
}

uint8_t kswiftk_lean_declaration_identifier_emit(size_t context, size_t start, size_t stop) {
    const kswiftk_identifier_scan *io = (const kswiftk_identifier_scan *)context;
    if (io->invalid || start > stop || stop > io->count) return 0;
    io->emit(io->state, start, stop);
    return 1;
}

uint8_t kswiftk_lean_parser_declaration_scan_identifiers(
    const uint8_t *bytes, size_t count, const void *state, kswiftk_identifier_span_fn emit
) {
    if ((count && !bytes) || !state || !emit || !kswiftk_lean_bridge_prepare_thread()) return 0;
    kswiftk_identifier_scan io = {bytes, count, state, emit, false};
    return kswiftk_lean_declaration_scan_identifiers((size_t)&io, count) && !io.invalid;
}
""".splitlines()
    swift = """
struct DeclarationIdentifierByteScan: Sendable {
    private typealias Emit = @convention(c) (UnsafeRawPointer, Int, Int) -> Void
    private typealias Entry = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeRawPointer, Emit) -> UInt8
    private typealias Sink = (Range<Int>) -> Void
    private let entry: Entry

    init?(resolve: (String) -> UnsafeMutableRawPointer?) {
        guard let address = resolve("kswiftk_lean_parser_declaration_scan_identifiers") else { return nil }
        entry = unsafeBitCast(address, to: Entry.self)
    }

    func call(_ bytes: UnsafeBufferPointer<UInt8>, emit: (Range<Int>) -> Void) -> Bool {
        withoutActuallyEscaping(emit) { sink in
            withUnsafePointer(to: sink) { state in
                entry(bytes.baseAddress, bytes.count, state) { context, start, stop in
                    context.assumingMemoryBound(to: Sink.self).pointee(start ..< stop)
                } == 1
            }
        }
    }
}
""".splitlines()
    return c, swift


def borrowed_byte_event_scan(op):
    function = op["function"]
    if function == "ParserProofs.Runtime.DeclarationIdentifiersFFI.identifierSpans":
        return declaration_identifier_scan(op)
    if function == "ParserProofs.Runtime.NumericLiteralScanFFI.scan":
        return numeric_literal_scan(op)
    if (function not in BORROWED_BYTE_EVENT_SCAN_EXPORTS
            or set(op) != {"abi", "function", "parameters", "result", "callbacks"}
            or op["parameters"] != ["USize", "UInt64", "UInt64", "UInt64"] or op["result"] != "IO UInt64"):
        raise ValueError(f"unsupported borrowedByteEventScan signature: {function}")
    name, entry, compute, read, emit, write = BORROWED_BYTE_EVENT_SCAN_EXPORTS[function]
    row = ["UInt64"] * 4 + ["UInt16", "UInt32", "UInt32"]
    expected = [
        {"function": read[0], "parameters": ["USize", "UInt64"], "result": "UInt8"},
        {"function": emit[0], "parameters": ["USize"] + row, "result": "IO Unit"},
        {"function": write[0], "parameters": ["USize", "UInt64", "UInt64"], "result": "IO Unit"},
    ]
    if op["callbacks"] != expected:
        raise ValueError(f"unsupported borrowedByteEventScan callbacks: {function}")
    c_types = {"UInt64": "uint64_t", "UInt16": "uint16_t", "UInt32": "uint32_t"}
    swift_row = ", ".join(row)
    row_c_types = ", ".join(c_types[ty] for ty in row)
    row_args = [(c_types[ty], f"item{i}") for i, ty in enumerate(row)]
    context = f"kswiftk_{name}_context"
    emitter = f"void (*emit)(void *, {row_c_types})"
    c = [
        "",
        f"typedef struct {{ const uint8_t *bytes; size_t count; void *state; {emitter}; uint64_t *error_name; }} {context};",
        f"uint8_t {read[1]}(size_t context, uint64_t offset) {{",
        f"    const {context} *io = (const {context} *)context;",
        "    return kswiftk_borrowed_byte_at(io->bytes, io->count, offset, NULL);",
        "}",
        *borrowed_event_callback(emit[1], context, row_args, "state", "emit"),
        f"lean_object *{write[1]}(size_t context, uint64_t start, uint64_t stop) {{",
        f"    const {context} *io = (const {context} *)context;",
        "    io->error_name[0] = start; io->error_name[1] = stop;",
        "    return lean_io_result_mk_ok(lean_box(0));",
        "}",
        f"uint64_t {entry}(const uint8_t *bytes, size_t count, uint64_t entry_limit, uint64_t total_limit, void *state, {emitter}, uint64_t *error_name) {{",
        "    if ((count != 0 && !bytes) || !emit || !error_name || !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;",
        f"    {context} io = {{.bytes = bytes, .count = count, .state = state, .emit = emit, .error_name = error_name}};",
        f"    return kswiftk_lean_bridge_unpack_uint64({compute}((size_t)&io, count, entry_limit, total_limit));",
        "}",
    ]
    swift = [
        f"struct {name}: Sendable {{",
        f"    typealias Emitter = @convention(c) (UnsafeMutableRawPointer, {swift_row}) -> Void",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt8>?, Int, UInt64, UInt64, UnsafeMutableRawPointer, Emitter, UnsafeMutablePointer<UInt64>) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?) {",
        f'        guard let address = resolve("{entry}") else {{ return nil }}',
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ bytes: UnsafePointer<UInt8>?, _ count: Int, _ entryLimit: UInt64, _ totalLimit: UInt64, _ state: UnsafeMutableRawPointer, _ emit: Emitter, _ errorName: UnsafeMutablePointer<UInt64>) -> UInt64 {",
        "        entry(bytes, count, entryLimit, totalLimit, state, emit, errorName)",
        "    }",
        "}",
    ]
    return c, swift


# Both raw JVM operations share the same callback exports. Validate the pair as
# a unit before rendering a single borrowed context and exactly one adapter
# per callback.
JVM_RAW_BYTE_EVENT_EXPORTS = {
    "ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan": (
        "method", "kswiftk_lean_parser_scan_jvm_raw_method", "kswiftk_lean_jvm_raw_method_scan"),
    "ParserProofs.Runtime.JVMRawMethodCodeFFI.codeScan": (
        "code", "kswiftk_lean_parser_scan_jvm_raw_code", "kswiftk_lean_jvm_raw_code_scan"),
}


def borrowed_raw_jvm_byte_events(operations):
    expected_callbacks = [
        {"function": "ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte",
         "parameters": ["USize", "USize"], "result": "UInt8"},
        {"function": "ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName",
         "parameters": ["USize", "UInt16"], "result": "Bool"},
        {"function": "ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord",
         "parameters": ["USize", "USize", "USize"], "result": "IO Unit"},
        {"function": "ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow",
         "parameters": ["USize"] * 5, "result": "IO Unit"},
    ]
    if len(operations) != 2 or {op["function"] for op in operations} != set(JVM_RAW_BYTE_EVENT_EXPORTS):
        raise ValueError("raw JVM byte-event scanners must describe both method and code")
    for op in operations:
        if (set(op) != {"abi", "function", "parameters", "result", "callbacks"}
                or op["parameters"] != ["USize"] * 3 or op["result"] != "IO UInt64"
                or op["callbacks"] != expected_callbacks):
            raise ValueError(f"unsupported raw JVM byte-event scan signature: {op['function']}")
    c = [
        "",
        "typedef uint8_t (*kswiftk_raw_name_match)(void *, uint16_t);",
        "typedef void (*kswiftk_raw_emit_row)(void *, size_t, size_t, size_t, size_t);",
        "typedef lean_object *(*kswiftk_raw_byte_scan)(size_t, size_t, size_t);",
        "typedef struct { const uint8_t *bytes; size_t limit; void *state; kswiftk_raw_name_match matches_name;",
        "    kswiftk_raw_emit_row emit_row; size_t *words; bool invalid; } kswiftk_raw_byte_context;",
        "uint8_t kswiftk_lean_jvm_raw_read_byte(size_t context, size_t index) {",
        "    kswiftk_raw_byte_context *scan = (kswiftk_raw_byte_context *)context;",
        "    return kswiftk_borrowed_byte_at(scan->bytes, scan->limit, index, &scan->invalid);",
        "}",
        "uint8_t kswiftk_lean_jvm_raw_matches_name(size_t context, uint16_t name) {",
        "    const kswiftk_raw_byte_context *scan = (const kswiftk_raw_byte_context *)context;",
        "    return scan->matches_name(scan->state, name);",
        "}",
        "lean_object *kswiftk_lean_jvm_raw_write_word(size_t context, size_t index, size_t value) {",
        "    kswiftk_raw_byte_context *scan = (kswiftk_raw_byte_context *)context;",
        "    if (index >= 6) scan->invalid = true; else scan->words[index] = value;",
        "    return lean_io_result_mk_ok(lean_box(0));",
        "}",
        *borrowed_event_callback("kswiftk_lean_jvm_raw_emit_row", "kswiftk_raw_byte_context",
                                 [("size_t", key) for key in ("a", "b", "c", "d")], "state", "emit_row"),
        "static uint64_t kswiftk_run_raw_byte_scan(kswiftk_raw_byte_scan scanner, const uint8_t *bytes, size_t start, size_t limit,",
        "    void *state, kswiftk_raw_name_match match_name, kswiftk_raw_emit_row emit_row, size_t *words) {",
        "    if ((limit != 0 && !bytes) || !match_name || !emit_row || !words || !kswiftk_lean_bridge_prepare_thread()) return UINT64_MAX;",
        "    kswiftk_raw_byte_context scan = {.bytes = bytes, .limit = limit, .state = state,",
        "        .matches_name = match_name, .emit_row = emit_row, .words = words, .invalid = false};",
        "    uint64_t status = kswiftk_lean_bridge_unpack_uint64(scanner((size_t)&scan, start, limit));",
        "    return scan.invalid ? UINT64_MAX : status;",
        "}",
    ]
    for _, entry, compute in JVM_RAW_BYTE_EVENT_EXPORTS.values():
        c.extend([
            f"uint64_t {entry}(const uint8_t *bytes, size_t start, size_t limit, void *state,",
            "    kswiftk_raw_name_match match_name, kswiftk_raw_emit_row emit_row, size_t *words) {",
            f"    return kswiftk_run_raw_byte_scan({compute}, bytes, start, limit, state, match_name, emit_row, words);",
            "}",
        ])
    swift = [
        "struct JVMRawBorrowedByteEventScan: Sendable {",
        "    enum Kind { case method, code }",
        "    typealias MatchName = @convention(c) (UnsafeMutableRawPointer, UInt16) -> UInt8",
        "    typealias Emitter = @convention(c) (UnsafeMutableRawPointer, Int, Int, Int, Int) -> Void",
        "    private typealias Entry = @convention(c) (UnsafePointer<UInt8>?, Int, Int, UnsafeMutableRawPointer, MatchName, Emitter, UnsafeMutablePointer<Int>) -> UInt64",
        "    private let entry: Entry",
        "    init?(resolve: (String) -> UnsafeMutableRawPointer?, kind: Kind) {",
        "        let name: String",
        "        switch kind {",
    ]
    for kind, entry, _ in JVM_RAW_BYTE_EVENT_EXPORTS.values():
        swift.append(f'        case .{kind}: name = "{entry}"')
    swift.extend([
        "        }",
        "        guard let address = resolve(name) else { return nil }",
        "        entry = unsafeBitCast(address, to: Entry.self)",
        "    }",
        "    func call(_ bytes: UnsafePointer<UInt8>?, _ start: Int, _ limit: Int, _ state: UnsafeMutableRawPointer, _ matchesName: MatchName, _ emitRow: Emitter, _ words: UnsafeMutablePointer<Int>) -> UInt64 {",
        "        entry(bytes, start, limit, state, matchesName, emitRow, words)",
        "    }",
        "}",
    ])
    # The shared definitions are emitted at the first sorted operation only.
    first, second = sorted(JVM_RAW_BYTE_EVENT_EXPORTS)
    return {first: (c, swift), second: ([], [])}


def borrowed_byte_event_scans(operations):
    raw = [op for op in operations if op["function"] in JVM_RAW_BYTE_EVENT_EXPORTS]
    scans = {op["function"]: borrowed_byte_event_scan(op) for op in operations
             if op["function"] not in JVM_RAW_BYTE_EVENT_EXPORTS}
    if raw:
        scans.update(borrowed_raw_jvm_byte_events(raw))
    return scans


DISPATCH_SHARDS = 8


# Preserve the shipped raw stdlib compatibility word-plan export.
LEGACY_WORD_PLAN_EXPORTS["ParserProofs.Runtime.StdlibArtifactCompatibilityFFI.run"] = (
    "kswiftk_lean_parser_stdlib_artifact_compatibility",
    "kswiftk_lean_stdlib_artifact_compatibility_compute",
)


# Preserve the raw stdlib artifact lookup exports.
LEGACY_WORD_PLAN_EXPORTS.update({
    "ParserProofs.Runtime.StdlibArtifactCandidatePaths.run": (
        "kswiftk_lean_parser_stdlib_artifact_candidate_paths",
        "kswiftk_lean_stdlib_artifact_candidate_paths_compute",
    ),
    "ParserProofs.Runtime.StdlibArtifactResolutionAction.run": (
        "kswiftk_lean_parser_stdlib_artifact_resolution",
        "kswiftk_lean_stdlib_artifact_resolution_compute",
    ),
})


def byte_queries_present(queries):
    return any(function in BORROWED_BYTE_QUERY_EXPORTS for function in queries)


def generate(operations, out):
    # File moves must preserve the generated binding order and ABI identifiers.
    operations = sorted(operations, key=lambda operation: operation["signature"]["function"])
    # Validate borrowed operations before rendering any output and keep their
    # machine-word context out of the record/enum wire schema.
    borrowed = {op["signature"]["function"]: borrowed_token_scan(op["signature"])
                for op in operations if op["signature"]["abi"] == "borrowedTokenScan"}
    borrowed_scalar = {op["signature"]["function"]: borrowed_scalar_scan(op["signature"])
                       for op in operations if op["signature"]["abi"] == "borrowedScalarScan"}
    borrowed_events = {op["signature"]["function"]: borrowed_scalar_event_scan(op["signature"])
                       for op in operations if op["signature"]["abi"] == "borrowedScalarEventScan"}
    borrowed_queries = borrowed_query_scans([op["signature"] for op in operations
                                             if op["signature"]["abi"] == "borrowedQueryScan"])
    borrowed_multi_queries = {op["signature"]["function"]: borrowed_multi_query_scan(op["signature"])
                             for op in operations if op["signature"]["abi"] == "borrowedMultiQueryScan"}
    borrowed_byte_events = borrowed_byte_event_scans([op["signature"] for op in operations
                                                       if op["signature"]["abi"] == "borrowedByteEventScan"])
    borrowed_bytes = {op["signature"]["function"]: borrowed_byte_digest(op["signature"])
                      for op in operations if op["signature"]["abi"] == "borrowedByteScan"}
    enums = collect_enums([op for op in operations if op["signature"]["abi"] not in
                           ("borrowedTokenScan", "borrowedScalarScan", "borrowedScalarEventScan", "borrowedQueryScan", "borrowedMultiQueryScan", "borrowedByteEventScan", "borrowedByteScan")])
    generate_scalars([op for op in operations if op["signature"]["abi"] == "scalar"], out)
    shard_imports = [[] for _ in range(DISPATCH_SHARDS)]
    shard_defs = [[] for _ in range(DISPATCH_SHARDS)]
    shard_decode_enums = [{} for _ in range(DISPATCH_SHARDS)]
    shard_encode_enums = [{} for _ in range(DISPATCH_SHARDS)]
    shards_with_bulk_output = set()
    c_decls = ['#include "../BridgeSupport.h"', ""]
    word_types = {BORROWED_WORD_QUERY_INPUTS[function][-1] for function in borrowed_multi_queries
                  if function in BORROWED_WORD_QUERY_INPUTS}
    for word_type in sorted(word_types):
        c_decls.extend(borrowed_word_query_helper(word_type))
    if any(function in BORROWED_WORD_QUERY_OUTPUTS for function in borrowed_multi_queries):
        c_decls.extend(BORROWED_WORD_OUTPUT_HELPER)
    if (any(callback["result"] in QUERY_PRODUCT_RESULTS for operation in operations
            if operation["signature"]["abi"] == "borrowedMultiQueryScan"
            for callback in operation["signature"]["callbacks"])
            or any(BORROWED_ARRAY_QUERY_EXPORTS[function][5] == "appendPair" for function in borrowed_queries
                   if function in BORROWED_ARRAY_QUERY_EXPORTS)):
        c_decls.extend(BORROWED_QUERY_PAIR_HELPER)
    if any(operation["signature"]["result"] == "IO (Option String)" for operation in operations
           if operation["signature"]["abi"] == "borrowedMultiQueryScan"):
        c_decls.extend(BORROWED_TEXT_SLOT_HELPER)
    if any(function in BORROWED_ARRAY_QUERY_EXPORTS for function in borrowed_queries):
        c_decls.extend(BORROWED_ARRAY_EMIT_HELPER)
    c_cases = []
    c_legacy_exports = borrowed_byte_support() if borrowed_events or borrowed_byte_events or borrowed_bytes or byte_queries_present(borrowed_queries) else []
    if borrowed_scalar or borrowed_events:
        c_legacy_exports.extend(borrowed_scalar_support())
    swift = render_swift_enums(enums)
    if any(function in BORROWED_TOKEN_START_SCAN_EXPORTS for function in borrowed):
        swift.extend(borrowed_token_start_handle())
    seen = set()
    for operation in operations:
        op = operation["signature"]
        signature = json.dumps([1, op], sort_keys=True, separators=(",", ":")).encode()
        key = int.from_bytes(hashlib.sha256(signature).digest()[:8], "big")
        if key in seen:
            raise ValueError("operation identifier collision")
        seen.add(key)
        function = op["function"]
        if op["abi"] in ("borrowedTokenScan", "borrowedScalarScan", "borrowedScalarEventScan", "borrowedQueryScan", "borrowedMultiQueryScan", "borrowedByteEventScan", "borrowedByteScan"):
            c_borrowed, swift_borrowed = {
                "borrowedTokenScan": borrowed,
                "borrowedScalarScan": borrowed_scalar,
                "borrowedScalarEventScan": borrowed_events,
                "borrowedQueryScan": borrowed_queries,
                "borrowedMultiQueryScan": borrowed_multi_queries,
                "borrowedByteEventScan": borrowed_byte_events,
                "borrowedByteScan": borrowed_bytes,
            }[op["abi"]][function]
            c_legacy_exports.extend(c_borrowed)
            swift.extend(swift_borrowed)
            continue
        inputs = op["input"]["fields"]
        outputs = op["output"]["fields"]

        if function in LEGACY_NULLARY_WORD_PLAN_EXPORTS:
            if op["abi"] != "word" or inputs != [["distance", "Bool"]] or outputs != [["words", "Array UInt64"]]:
                raise ValueError("legacy nullary word-plan export shape changed")
            entry, compute = LEGACY_NULLARY_WORD_PLAN_EXPORTS[function]
            c_legacy_exports.extend([
                "",
                f"uint64_t {entry}(uint64_t *output, size_t capacity) {{",
                "    return kswiftk_lean_bridge_run_word_plan(NULL, 0, output, capacity,",
                f"                                             {compute});",
                "}",
            ])
        if function in LEGACY_WORD_PLAN_EXPORTS:
            if op["abi"] != "word":
                raise ValueError("legacy word-plan export requires word ABI")
            entry, compute = LEGACY_WORD_PLAN_EXPORTS[function]
            c_legacy_exports.extend([
                "",
                f"uint64_t {entry}(const uint64_t *input, size_t input_count,",
                "                         uint64_t *output, size_t capacity) {",
                "    return kswiftk_lean_bridge_run_word_plan(input, input_count, output, capacity,",
                f"                                             {compute});",
                "}",
            ])
        if op["abi"] == "word":
            shard = key % DISPATCH_SHARDS
            if function in BULK_WORD_SCAN_OUTPUTS:
                shards_with_bulk_output.add(shard)
            mod = operation["module"]
            if mod not in shard_imports[shard]:
                shard_imports[shard].append(mod)
            if function in BULK_BYTE_SCAN_INPUTS and not any(
                line.startswith("opaque readBytes ") for line in shard_defs[shard]
            ):
                shard_defs[shard].extend([
                    '@[extern "kswiftk_lean_word_plan_read_bytes"]',
                    'opaque readBytes (ctx : USize) (index byteCount : UInt64) : ByteArray',
                ])
            shard_defs[shard].extend(lean_operation(
                function, inputs, outputs, key, shard_decode_enums[shard], shard_encode_enums[shard]
            ))
            c_decls.append(f"extern lean_object *kswiftk_typed_op_{key}(size_t, uint64_t);")
            c_cases.append(f"    case {key}ULL: return kswiftk_typed_op_{key};")
        elif op["abi"] == "scalar":
            key = None
        else:
            raise ValueError(f"unknown ABI {op['abi']}")
        swift.extend(swift_operation(function.split(".")[-2], inputs, outputs, key))
        if function in LEGACY_NAT_ARRAY_SCALAR_EXPORTS:
            if op["abi"] != "word":
                raise ValueError("legacy native-int array/scalar export requires word ABI")
            legacy_c, direct_swift = legacy_nat_array_scalar_export(function, inputs, outputs)
            c_legacy_exports.extend(legacy_c)
            swift.extend(direct_swift)

    for shard in range(DISPATCH_SHARDS):
        lean = ["import " + mod for mod in shard_imports[shard]]
        if shard_defs[shard]:
            lean.append("import ParserProofs.Runtime.WordPlan")
        lean += [f"namespace ParserProofs.Runtime.TypedDispatch{shard}"]
        if shard_defs[shard]:
            lean.append("open ParserProofs.Runtime.WordPlan (readWord writeWord)")
            if shard in shards_with_bulk_output:
                lean += ['@[extern "kswiftk_lean_word_plan_write_output_array"]',
                         'opaque writeWords (ctx : USize) (index : UInt64) (values : @& Array UInt64) : IO Unit']
            for enum_name, (helper, cases) in shard_decode_enums[shard].items():
                qname = lean_qualified_name(enum_name)
                lean.append(f"private def {helper} : UInt64 → Option {qname}")
                for idx, case in enumerate(cases):
                    lean.append(f"  | {idx} => some {lean_ctor_name(enum_name, case)}")
                lean.append("  | _ => none")
            for enum_name, (helper, cases) in shard_encode_enums[shard].items():
                qname = lean_qualified_name(enum_name)
                lean.append(f"private def {helper} : {qname} → UInt64")
                for idx, case in enumerate(cases):
                    lean.append(f"  | {lean_ctor_name(enum_name, case)} => {idx}")
            lean.extend(shard_defs[shard])
        lean += [f"end ParserProofs.Runtime.TypedDispatch{shard}"]
        (out / f"TypedDispatch{shard}.lean").write_text("\n".join(lean) + "\n")

    c_lines = c_decls + c_legacy_exports + [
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


def verify_described_operations(operations, directives_path):
    expected = Counter()
    for line in directives_path.read_text(encoding="utf-8").splitlines():
        fields = line.split()
        if len(fields) == 5 and fields[:2] == ["#describe", "borrowedByteEventScan"]:
            expected[tuple(fields[1:])] += 1
            continue
        command, abi, function, *callback = line.split()
        counts = {"borrowedQueryScan": (1,), "borrowedMultiQueryScan": (2, 3, 4, 5),
                  "borrowedByteEventScan": (3, 4), "borrowedByteScan": (2,)}
        if command != "#describe" or len(callback) not in counts.get(abi, (0,)):
            raise ValueError(f"invalid describe directive: {line}")
        expected[(abi, function, *callback)] += 1
    if not expected:
        raise ValueError("no expected Lean describe directives")
    actual = Counter((op["abi"], op["function"], *([op["callback"]["function"]] if op["abi"] == "borrowedQueryScan" else
                    [callback["function"] for callback in op["callbacks"]] + ([op["transform"]["function"]] if "transform" in op else []) if op["abi"] in ("borrowedMultiQueryScan", "borrowedByteEventScan", "borrowedByteScan") else []))
                     for op in (operation["signature"] for operation in operations))
    if actual != expected:
        raise ValueError(f"Lean describe output does not match directives: "
                         f"missing={dict(expected - actual)} unexpected={dict(actual - expected)}")


if __name__ == "__main__":
    if sys.argv[1] == "--enum-codes":
        generate_enum_codes(
            Path(sys.argv[2]), Path(sys.argv[3]), Path(sys.argv[4]), Path(sys.argv[5]),
            Path(sys.argv[6]), Path(sys.argv[7]), Path(sys.argv[8]), Path(sys.argv[9]),
            Path(sys.argv[10]), Path(sys.argv[11]), Path(sys.argv[12])
        )
    else:
        operations = [json.loads(line) for line in sys.stdin if line.strip()]
        if len(sys.argv) == 4 and sys.argv[2] == "--expected-directives":
            verify_described_operations(operations, Path(sys.argv[3]))
        elif len(sys.argv) != 2:
            raise ValueError("expected output directory and optional --expected-directives path")
        generate(operations, Path(sys.argv[1]))
