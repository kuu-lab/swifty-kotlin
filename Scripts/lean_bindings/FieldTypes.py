"""Shared field-type helpers for Lean/C/Swift binding generators."""

LEAN_KEYWORDS = frozenset({
    "abbrev", "as", "at", "attribute", "axiom", "break", "by", "catch", "class",
    "cond", "continue", "def", "deriving", "do", "elab", "else", "end", "exists",
    "export", "extending", "false", "finally", "for", "forall", "from", "fun",
    "have", "hiding", "if", "import", "in", "inductive", "infix", "infixl",
    "infixr", "instance", "let", "local", "macro", "match", "mut", "namespace",
    "nomatch", "noncomputable", "notation", "of", "opaque", "open", "partial",
    "postfix", "prefix", "prelude", "private", "protected", "public", "rec",
    "renaming", "return", "scoped", "section", "set_option", "show", "structure",
    "syntax", "then", "theorem", "true", "try", "universe", "unless", "unsafe",
    "variable", "where", "while", "with",
})

SWIFT_KEYWORDS = frozenset({
    "Any", "Protocol", "Self", "Type", "as", "associatedtype", "await", "break",
    "case", "catch", "class", "continue", "default", "defer", "deinit", "do",
    "else", "enum", "extension", "fallthrough", "false", "fileprivate", "for",
    "func", "guard", "if", "import", "in", "init", "inout", "internal", "is",
    "let", "nil", "open", "operator", "precedencegroup", "private", "protocol",
    "public", "repeat", "rethrows", "return", "self", "static", "struct",
    "subscript", "super", "switch", "throw", "throws", "true", "try",
    "typealias", "var", "where", "while",
})

FIXED_SCALARS = frozenset({"Bool", "Nat", "UInt8", "UInt16", "UInt32", "UInt64"})


def is_enum(typ):
    return isinstance(typ, dict) and typ.get("kind") == "enum"


def is_option(typ):
    return isinstance(typ, dict) and typ.get("kind") == "option"


def lean_ident(segment):
    return f"«{segment}»" if segment in LEAN_KEYWORDS else segment


def lean_qualified_name(name):
    return "_root_." + ".".join(lean_ident(part) for part in name.split("."))


def lean_ctor_name(enum_name, case_name):
    return f"{lean_qualified_name(enum_name)}.{lean_ident(case_name)}"


def swift_ident(name):
    return f"`{name}`" if name in SWIFT_KEYWORDS else name


def swift_enum_path(lean_name):
    parts = lean_name.split(".")
    if len(parts) > 1 and parts[0] == "ParserProofs":
        parts = parts[1:]
    return parts


def swift_enum_type(lean_name):
    return "LeanBindings." + ".".join(swift_ident(part) for part in swift_enum_path(lean_name))


def unsigned_carrier_for_count(count):
    if count <= 0:
        raise ValueError(f"invalid enum cardinality {count}")
    if count <= 256:
        return "UInt8"
    if count <= 65536:
        return "UInt16"
    if count <= (1 << 32):
        return "UInt32"
    return "UInt64"


def register_enum(table, key, prefix, spec):
    entry = table.get(key)
    if entry is None:
        entry = (f"{prefix}_{len(table)}", list(spec["cases"]))
        table[key] = entry
    return entry[0]


def enum_raw_type(case_count):
    return unsigned_carrier_for_count(case_count)


def option_enum_raw_type(case_count):
    return unsigned_carrier_for_count(case_count + 1)


def enum_bit_width(case_count):
    if case_count <= 0:
        raise ValueError(f"empty enum with {case_count} cases")
    return max(1, (case_count - 1).bit_length())


def option_enum_bit_width(case_count):
    if case_count <= 0:
        raise ValueError(f"empty enum with {case_count} cases")
    return max(1, case_count.bit_length())


def field_word_width(typ):
    return 2 if is_option(typ) else 1


def swift_type_name(typ):
    if is_enum(typ):
        return swift_enum_type(typ["name"])
    if is_option(typ):
        return f"{swift_type_name(typ['inner'])}?"
    return {
        "ByteArray": "[UInt8]",
        "Array UInt64": "[UInt64]",
        "List Nat": "[UInt64]",
        "Nat": "UInt64",
    }.get(typ, typ)


def iter_enum_specs(typ):
    if is_enum(typ):
        yield typ
    elif is_option(typ):
        yield from iter_enum_specs(typ["inner"])


def collect_enums(operations):
    enums = {}
    swift_paths = {}
    for operation in operations:
        op = operation["signature"]
        for _, typ in op["input"]["fields"] + op["output"]["fields"]:
            for spec in iter_enum_specs(typ):
                name = spec["name"]
                cases = list(spec["cases"])
                if not cases or len(set(cases)) != len(cases):
                    raise ValueError(f"enum {name} must have unique non-empty cases")
                if "rawValue" in cases or "RawValue" in cases:
                    raise ValueError(f"enum {name} case name collides with RawRepresentable")
                previous = enums.get(name)
                if previous is not None and previous != cases:
                    raise ValueError(f"conflicting case definitions for enum {name}")
                path = tuple(swift_enum_path(name))
                owner = swift_paths.get(path)
                if owner is not None and owner != name:
                    raise ValueError(f"Swift enum path collision between {owner} and {name}")
                enums[name] = cases
                swift_paths[path] = name
    return dict(sorted(enums.items()))


def render_swift_enums(enums):
    if not enums:
        return []
    tree = {"enum": None, "children": {}}
    for lean_name, cases in enums.items():
        node = tree
        for segment in swift_enum_path(lean_name):
            node = node["children"].setdefault(segment, {"enum": None, "children": {}})
        node["enum"] = cases

    def render_node(name, node, indent):
        lines = []
        cases = node["enum"]
        if cases is not None:
            raw_type = enum_raw_type(len(cases))
            protocols = [raw_type]
            if "allCases" not in cases:
                protocols.append("CaseIterable")
            protocols += ["Equatable", "Hashable", "Sendable"]
            lines.append(f"{indent}enum {swift_ident(name)}: {', '.join(protocols)} {{")
            for idx, case_name in enumerate(cases):
                lines.append(f"{indent}    case {swift_ident(case_name)} = {idx}")
        else:
            lines.append(f"{indent}enum {swift_ident(name)} {{")
        for child_name in sorted(node["children"]):
            lines.extend(render_node(child_name, node["children"][child_name], indent + "    "))
        lines.append(f"{indent}}}")
        return lines

    return render_node("LeanBindings", tree, "")
