"""Shared schema helpers for Lean enum and Option binding generation."""

SWIFT_KEYWORDS = {
    "Any", "Protocol", "Self", "Type", "any", "as", "associatedtype", "break",
    "case", "catch", "class", "continue", "default", "defer", "deinit", "do",
    "else", "enum", "extension", "fallthrough", "false", "fileprivate", "final",
    "for", "func", "guard", "if", "import", "in", "init", "inout", "internal",
    "is", "let", "mutating", "nil", "nonmutating", "open", "operator",
    "override", "package", "precedencegroup", "private", "protocol", "public",
    "repeat", "rethrows", "return", "self", "some", "static", "struct",
    "subscript", "super", "switch", "throw", "throws", "true", "try",
    "typealias", "var", "where", "while",
}


def is_enum(typ):
    return isinstance(typ, dict) and typ.get("kind") == "enum"


def is_option(typ):
    return isinstance(typ, dict) and typ.get("kind") == "option"


def enum_raw_type(count):
    if count <= 256:
        return "UInt8"
    if count <= 65536:
        return "UInt16"
    if count <= 0x100000000:
        return "UInt32"
    return "UInt64"


def swift_enum_case(name):
    return f"`{name}`" if name in SWIFT_KEYWORDS else name


def swift_enum_name(lean_name):
    parts = lean_name.split(".")
    if parts and parts[0] == "ParserProofs":
        parts = parts[1:]
    if parts and parts[0] == "Runtime":
        parts = parts[1:]
    return "Lean" + "".join(parts)


def swift_type_name(typ):
    if typ == "Nat":
        return "UInt64"
    if typ == "ByteArray":
        return "[UInt8]"
    if typ in ("Array UInt64", "List Nat"):
        return "[UInt64]"
    if is_enum(typ):
        return swift_enum_name(typ["name"])
    if is_option(typ):
        return f"{swift_type_name(typ['inner'])}?"
    return typ


def lean_type_name(typ):
    if is_enum(typ):
        return typ["name"]
    if is_option(typ):
        return f"Option {lean_type_name(typ['inner'])}"
    return typ


def word_width(typ):
    if is_option(typ) and typ["inner"] in ("UInt64", "Nat"):
        return 2
    return 1


def collect_enums(operations):
    by_lean_name = {}
    by_swift_name = {}

    def visit(typ):
        if is_enum(typ):
            lean_name = typ["name"]
            cases = list(typ["cases"])
            if not cases:
                raise ValueError(f"empty enum {lean_name}")
            previous = by_lean_name.get(lean_name)
            if previous is not None:
                if previous != cases:
                    raise ValueError(f"conflicting enum cases for {lean_name}")
                return
            swift_name = swift_enum_name(lean_name)
            existing_lean = by_swift_name.get(swift_name)
            if existing_lean is not None and existing_lean != lean_name:
                raise ValueError(f"Swift enum name collision: {existing_lean} vs {lean_name} -> {swift_name}")
            by_lean_name[lean_name] = cases
            by_swift_name[swift_name] = lean_name
        elif is_option(typ):
            visit(typ["inner"])

    for operation in operations:
        op = operation["signature"]
        for _, typ in op["input"]["fields"] + op["output"]["fields"]:
            visit(typ)

    return [(swift_name, by_swift_name[swift_name], by_lean_name[by_swift_name[swift_name]])
            for swift_name in sorted(by_swift_name)]


def render_swift_enums(enums):
    lines = []
    for swift_name, _, cases in enums:
        raw_type = enum_raw_type(len(cases))
        lines.append(f"enum {swift_name}: {raw_type}, Equatable, Hashable, Sendable, CaseIterable {{")
        for index, case in enumerate(cases):
            lines.append(f"    case {swift_enum_case(case)} = {index}")
        lines.append("}")
    return lines
