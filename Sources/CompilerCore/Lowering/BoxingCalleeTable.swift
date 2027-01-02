struct BoxingPlan: Equatable {
    enum ValueClassStorage: Equatable {
        case tagged
        case nominal
        case nonNullLong(isUnsigned: Bool, isStatic: Bool)
    }

    let callee: InternedString
    let valueClassStorage: ValueClassStorage

    init(_ callee: InternedString, valueClassStorage: ValueClassStorage = .tagged) {
        self.callee = callee
        self.valueClassStorage = valueClassStorage
    }
}

struct BoxingCalleeTable {
    private struct InternedPrimitiveCallees {
        let box: InternedString
        let unbox: InternedString
    }

    private static let primitiveCalleeRules: [(primitive: PrimitiveType, box: String, unbox: String)] = [
        (.int, "kk_box_int", "kk_unbox_int"),
        (.byte, "kk_box_byte", "kk_unbox_int"),
        (.short, "kk_box_short", "kk_unbox_int"),
        (.uint, "kk_box_uint", "kk_unbox_int"),
        (.ubyte, "kk_box_ubyte", "kk_unbox_int"),
        (.ushort, "kk_box_ushort", "kk_unbox_int"),
        (.long, "kk_box_long", "kk_unbox_long"),
        (.ulong, "kk_box_ulong", "kk_unbox_ulong"),
        (.boolean, "kk_box_bool", "kk_unbox_bool"),
        (.float, "kk_box_float", "kk_unbox_float"),
        (.double, "kk_box_double", "kk_unbox_double"),
        (.char, "kk_box_char", "kk_unbox_char"),
    ]

    static let primitiveBoxingCalleeNamesByPrimitive: [PrimitiveType: String] = {
        var result: [PrimitiveType: String] = [:]
        for rule in primitiveCalleeRules {
            precondition(result[rule.primitive] == nil, "Duplicate boxing callee rule for \(rule.primitive)")
            result[rule.primitive] = rule.box
        }
        return result
    }()

    static let primitiveUnboxingCalleeNamesByPrimitive: [PrimitiveType: String] = {
        var result: [PrimitiveType: String] = [:]
        for rule in primitiveCalleeRules {
            precondition(result[rule.primitive] == nil, "Duplicate unboxing callee rule for \(rule.primitive)")
            result[rule.primitive] = rule.unbox
        }
        return result
    }()

    /// Box callees used in place of the default one when the source's static
    /// type is provably non-null (TypeKind nullability `.nonNull`).
    ///
    /// Only `.long`/`.ulong`/`.double` need this: `runtimeNullSentinelInt`
    /// (Int64.min) collides bit-for-bit with a legitimate value of those
    /// 64-bit types (Long.MIN_VALUE / ULong 2^63 / Double -0.0), so the
    /// default box callees must keep treating that bit pattern as null for
    /// callers whose source might genuinely be null (e.g. a nullable Long?
    /// argument). When the source is statically known non-null, that
    /// ambiguity can't arise, so the `_nonnull` variant boxes the value
    /// unconditionally instead of misreporting it as null. Every other
    /// primitive's box callee already handles non-null values correctly
    /// (Float's bit pattern occupies only the low 32 bits), so no override
    /// is needed for them.
    private static let nonNullOnlyBoxCalleeOverridesByPrimitive: [PrimitiveType: String] = [
        .long: "kk_box_long_nonnull",
        .ulong: "kk_box_ulong_nonnull",
        .double: "kk_box_double_nonnull",
    ]

    private static let staticPrimitiveBoxCalleeNamesByPrimitive: [PrimitiveType: String] = [
        .int: "__kk_box_int_static",
        .byte: "__kk_box_byte_static",
        .short: "__kk_box_short_static",
        .uint: "__kk_box_uint_static",
        .ubyte: "__kk_box_ubyte_static",
        .ushort: "__kk_box_ushort_static",
        .long: "__kk_box_long_static",
        .ulong: "__kk_box_ulong_static",
        .boolean: "__kk_box_bool_static",
        .float: "__kk_box_float_static",
        .double: "__kk_box_double_static",
        .char: "__kk_box_char_static",
    ]

    private static let staticPrimitiveUnboxCalleeNamesByPrimitive: [PrimitiveType: String] = [
        .int: "__kk_unbox_int_static",
        .byte: "__kk_unbox_int_static",
        .short: "__kk_unbox_int_static",
        .uint: "__kk_unbox_int_static",
        .ubyte: "__kk_unbox_int_static",
        .ushort: "__kk_unbox_int_static",
        .long: "__kk_unbox_long_static",
        .ulong: "__kk_unbox_ulong_static",
        .boolean: "__kk_unbox_bool_static",
        .float: "__kk_unbox_float_static",
        .double: "__kk_unbox_double_static",
        .char: "__kk_unbox_char_static",
    ]

    private static let staticNonNullOnlyBoxCalleeOverridesByPrimitive: [PrimitiveType: String] = [
        .long: "__kk_box_long_nonnull_static",
        .ulong: "__kk_box_ulong_nonnull_static",
        .double: "__kk_box_double_nonnull_static",
    ]

    static let unboxCalleeNamesByBoxCalleeName: [String: Set<String>] = {
        var result: [String: Set<String>] = [:]
        let boxTables = [
            primitiveBoxingCalleeNamesByPrimitive,
            staticPrimitiveBoxCalleeNamesByPrimitive,
            nonNullOnlyBoxCalleeOverridesByPrimitive,
            staticNonNullOnlyBoxCalleeOverridesByPrimitive,
        ]
        for (primitive, boxName) in boxTables.flatMap({ $0 }) {
            var unboxNames = Set([
                primitiveUnboxingCalleeNamesByPrimitive[primitive],
                staticPrimitiveUnboxCalleeNamesByPrimitive[primitive],
            ].compactMap(\.self))
            if primitive == .double {
                unboxNames.formUnion(["kk_unbox_double_nonnull", "__kk_unbox_double_nonnull_static"])
            }
            result[boxName] = unboxNames
        }
        return result
    }()

    private let calleesByPrimitive: [PrimitiveType: InternedPrimitiveCallees]
    private let nonNullOnlyBoxOverridesByPrimitive: [PrimitiveType: InternedString]
    private let staticBoxCalleesByPrimitive: [PrimitiveType: InternedString]
    private let staticUnboxCalleesByPrimitive: [PrimitiveType: InternedString]
    private let staticNonNullOnlyBoxOverridesByPrimitive: [PrimitiveType: InternedString]
    private let stringCallees: InternedPrimitiveCallees
    private let unitCallee: InternedString
    private let staticNonNullDoubleUnboxCallee: InternedString

    init(interner: StringInterner) {
        var internedByName: [String: InternedString] = [:]
        func intern(_ name: String) -> InternedString {
            if let existing = internedByName[name] {
                return existing
            }
            let interned = interner.intern(name)
            internedByName[name] = interned
            return interned
        }

        var callees: [PrimitiveType: InternedPrimitiveCallees] = [:]
        for rule in Self.primitiveCalleeRules {
            let internedCallees = InternedPrimitiveCallees(
                box: intern(rule.box),
                unbox: intern(rule.unbox)
            )
            precondition(callees[rule.primitive] == nil, "Duplicate primitive boxing rule for \(rule.primitive)")
            callees[rule.primitive] = internedCallees
        }
        calleesByPrimitive = callees
        stringCallees = InternedPrimitiveCallees(
            box: intern("kk_string_from_flat"),
            unbox: intern("kk_string_to_flat")
        )
        unitCallee = intern("kk_box_unit")
        staticNonNullDoubleUnboxCallee = intern("__kk_unbox_double_nonnull_static")

        var nonNullOverrides: [PrimitiveType: InternedString] = [:]
        for (primitive, name) in Self.nonNullOnlyBoxCalleeOverridesByPrimitive {
            nonNullOverrides[primitive] = intern(name)
        }
        nonNullOnlyBoxOverridesByPrimitive = nonNullOverrides

        var staticBoxCallees: [PrimitiveType: InternedString] = [:]
        for (primitive, name) in Self.staticPrimitiveBoxCalleeNamesByPrimitive {
            staticBoxCallees[primitive] = intern(name)
        }
        staticBoxCalleesByPrimitive = staticBoxCallees

        var staticUnboxCallees: [PrimitiveType: InternedString] = [:]
        for (primitive, name) in Self.staticPrimitiveUnboxCalleeNamesByPrimitive {
            staticUnboxCallees[primitive] = intern(name)
        }
        staticUnboxCalleesByPrimitive = staticUnboxCallees

        var staticNonNullOverrides: [PrimitiveType: InternedString] = [:]
        for (primitive, name) in Self.staticNonNullOnlyBoxCalleeOverridesByPrimitive {
            staticNonNullOverrides[primitive] = intern(name)
        }
        staticNonNullOnlyBoxOverridesByPrimitive = staticNonNullOverrides
    }

    static func forLowering(interner: StringInterner, arena: KIRArena) -> BoxingCalleeTable {
        // Explicit parallel transforms retain their original construction path
        // rather than mutating shared cache state. Ordinary KIR workers own
        // their interner snapshot and inherit only matching cached IDs.
        if arena.isParallelTransformActive {
            return BoxingCalleeTable(interner: interner)
        }
        return interner.cachedBoxingCallees {
            BoxingCalleeTable(interner: interner)
        }
    }

    static func boxCalleeName(for primitive: PrimitiveType) -> String? {
        primitiveBoxingCalleeNamesByPrimitive[primitive]
    }

    static func unboxCalleeName(for primitive: PrimitiveType) -> String? {
        primitiveUnboxingCalleeNamesByPrimitive[primitive]
    }

    func boxCallee(for primitive: PrimitiveType) -> InternedString? {
        calleesByPrimitive[primitive]?.box
    }

    func unboxCallee(for primitive: PrimitiveType) -> InternedString? {
        calleesByPrimitive[primitive]?.unbox
    }

    func requiredBoxCallee(for primitive: PrimitiveType) -> InternedString {
        guard let callee = boxCallee(for: primitive) else {
            preconditionFailure("No boxing callee registered for \(primitive)")
        }
        return callee
    }

    func requiredUnboxCallee(for primitive: PrimitiveType) -> InternedString {
        guard let callee = unboxCallee(for: primitive) else {
            preconditionFailure("No unboxing callee registered for \(primitive)")
        }
        return callee
    }

    func boxCallee(
        for kind: TypeKind,
        requireNonNull: Bool,
        preferStaticPrimitive: Bool = false
    ) -> InternedString? {
        boxingPlan(
            for: kind, requireNonNull: requireNonNull, preferStaticPrimitive: preferStaticPrimitive
        )?.callee
    }

    func boxingPlan(
        for kind: TypeKind,
        requireNonNull: Bool,
        preferStaticPrimitive: Bool = false
    ) -> BoxingPlan? {
        if kind == .unit || kind == .nullableUnit || kind == .platformUnit {
            return BoxingPlan(unitCallee)
        }
        if requireNonNull, Self.isNonNullableStringStruct(kind) {
            return BoxingPlan(stringCallees.box)
        }
        guard let primitive = Self.primitive(for: kind, requireNonNull: requireNonNull) else {
            return nil
        }
        if Self.isProvablyNonNull(kind) {
            let overrides = preferStaticPrimitive
                ? staticNonNullOnlyBoxOverridesByPrimitive : nonNullOnlyBoxOverridesByPrimitive
            if let override = overrides[primitive] {
                switch primitive {
                case .long, .ulong:
                    return BoxingPlan(override, valueClassStorage: .nonNullLong(
                        isUnsigned: primitive == .ulong, isStatic: preferStaticPrimitive
                    ))
                default:
                    return BoxingPlan(override)
                }
            }
        }
        let callee = preferStaticPrimitive ? staticBoxCalleesByPrimitive[primitive] : boxCallee(for: primitive)
        return callee.map { BoxingPlan($0) }
    }

    func unboxCallee(
        for kind: TypeKind,
        requireNonNull: Bool,
        preferStaticPrimitive: Bool = false
    ) -> InternedString? {
        if requireNonNull, Self.isNonNullableStringStruct(kind) {
            return stringCallees.unbox
        }
        guard let primitive = Self.primitive(for: kind, requireNonNull: requireNonNull) else {
            return nil
        }
        if preferStaticPrimitive {
            if primitive == .double, Self.isProvablyNonNull(kind) {
                return staticNonNullDoubleUnboxCallee
            }
            return staticUnboxCalleesByPrimitive[primitive]
        }
        // The generic Double unbox passes the sentinel through unchanged. Unlike
        // boxing, it needs no separate non-null entry point for negative zero.
        return unboxCallee(for: primitive)
    }

    func boxCallee(
        for type: TypeID,
        types: TypeSystem,
        requireNonNull: Bool,
        preferStaticPrimitive: Bool = false
    ) -> InternedString? {
        boxCallee(
            for: types.kind(of: type),
            requireNonNull: requireNonNull,
            preferStaticPrimitive: preferStaticPrimitive
        )
    }

    func unboxCallee(
        for type: TypeID,
        types: TypeSystem,
        requireNonNull: Bool,
        preferStaticPrimitive: Bool = false
    ) -> InternedString? {
        unboxCallee(
            for: types.kind(of: type),
            requireNonNull: requireNonNull,
            preferStaticPrimitive: preferStaticPrimitive
        )
    }

    private static func isProvablyNonNull(_ kind: TypeKind) -> Bool {
        guard case let .primitive(_, nullability) = kind else {
            return false
        }
        return nullability == .nonNull
    }

    static func isNonNullableStringStruct(_ kind: TypeKind) -> Bool {
        guard case let .stringStruct(nullability) = kind else {
            return false
        }
        return nullability == .nonNull
    }

    private static func primitive(
        for kind: TypeKind,
        requireNonNull: Bool
    ) -> PrimitiveType? {
        guard case let .primitive(primitive, nullability) = kind else {
            return nil
        }
        if requireNonNull, nullability != .nonNull {
            return nil
        }
        guard primitiveBoxingCalleeNamesByPrimitive[primitive] != nil else {
            return nil
        }
        return primitive
    }
}
