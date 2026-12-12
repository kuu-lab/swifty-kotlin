import RuntimeABI

enum MemberDispatchReceiverKind: String, Equatable, Hashable {
    case intRange
    case longRange
    case charRange
    case uintRange
    case ulongRange
    case intProgression
    case longProgression
    case charProgression
    case uintProgression
    case ulongProgression
    case iterable
    case list
    case set
    case collection
    case map
    case sequence
    case string
    case charSequence

    var isCharRangeLike: Bool {
        self == .charRange || self == .charProgression
    }

    var isLongRangeLike: Bool {
        self == .longRange || self == .longProgression
    }

    var isUIntRangeLike: Bool {
        self == .uintRange || self == .uintProgression
    }

    var isULongRangeLike: Bool {
        self == .ulongRange || self == .ulongProgression
    }
}

enum MemberDispatchLambdaShape: String, Equatable, Hashable {
    case none
    case hofLambda
}

enum MemberRuntimeArgumentMode: String, Equatable, Hashable {
    case lowered
    case normalized
}

enum MemberRuntimeThrownResultMode: String, Equatable, Hashable {
    case none
    case nullableAny
}

struct MemberRuntimeCallSpec: Equatable, Hashable {
    let runtimeLinkName: String
    let canThrow: Bool
    let argumentMode: MemberRuntimeArgumentMode
    let thrownResultMode: MemberRuntimeThrownResultMode

    init(
        runtimeLinkName: String,
        canThrow: Bool = false,
        argumentMode: MemberRuntimeArgumentMode = .lowered,
        thrownResultMode: MemberRuntimeThrownResultMode = .none
    ) {
        self.runtimeLinkName = runtimeLinkName
        self.canThrow = canThrow
        self.argumentMode = argumentMode
        self.thrownResultMode = thrownResultMode
    }
}

struct MemberDispatchKey: Equatable, Hashable, CustomStringConvertible {
    let receiverKind: MemberDispatchReceiverKind
    let memberName: String
    let arity: Int
    let lambdaShape: MemberDispatchLambdaShape

    init(
        receiverKind: MemberDispatchReceiverKind,
        memberName: String,
        arity: Int,
        lambdaShape: MemberDispatchLambdaShape = .none
    ) {
        self.receiverKind = receiverKind
        self.memberName = memberName
        self.arity = arity
        self.lambdaShape = lambdaShape
    }

    var description: String {
        return "\(receiverKind).\(memberName):\(arity) \(lambdaShape)"
    }
}

enum MemberRuntimeDispatch {
    static func rangeReceiverKind(
        for receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> MemberDispatchReceiverKind? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema) else {
            return nil
        }
        return rangeReceiverKind(forClassSymbol: symbol, interner: interner)
    }

    /// Maps a class symbol to its range/progression receiver kind by nominal
    /// fully qualified name. Every runtime value of these classes is a RuntimeRangeBox, so
    /// members *declared on* them are only ever invoked on boxes.
    static func rangeReceiverKind(
        forClassSymbol symbol: SemanticSymbol,
        interner: StringInterner
    ) -> MemberDispatchReceiverKind? {
        let knownNames = KnownCompilerNames(interner: interner)
        guard symbol.fqName.count == knownNames.kotlinRangesPackageFQName.count + 1,
              symbol.fqName.starts(with: knownNames.kotlinRangesPackageFQName)
        else {
            return nil
        }
        switch interner.resolve(symbol.name) {
        case "IntProgression":
            return .intProgression
        case "LongProgression":
            return .longProgression
        case "CharProgression":
            return .charProgression
        case "UIntProgression":
            return .uintProgression
        case "ULongProgression":
            return .ulongProgression
        case "IntRange":
            return .intRange
        case "LongRange":
            return .longRange
        case "CharRange":
            return .charRange
        case "UIntRange":
            return .uintRange
        case "ULongRange":
            return .ulongRange
        default:
            return nil
        }
    }

    static func rangeReceiverKind(
        receiverExpr: ExprID,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> MemberDispatchReceiverKind? {
        // Floating-point ranges retain a scalar handle type during inference,
        // but their runtime boxes do not support integer progression operations.
        guard !sema.bindings.isFloatingPointRangeExpr(receiverExpr) else {
            return nil
        }
        if let nominalKind = rangeReceiverKind(for: receiverType, sema: sema, interner: interner) {
            return nominalKind
        }
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard sema.bindings.isRangeExpr(receiverExpr) else {
            return nil
        }
        if sema.bindings.isCharRangeExpr(receiverExpr) {
            return .charRange
        }
        if sema.bindings.isULongRangeExpr(receiverExpr) || nonNullReceiverType == sema.types.ulongType {
            return .ulongRange
        }
        if sema.bindings.isUIntRangeExpr(receiverExpr) || nonNullReceiverType == sema.types.uintType {
            return .uintRange
        }
        if nonNullReceiverType == sema.types.longType {
            return .longRange
        }
        if nonNullReceiverType == sema.types.intType {
            return .intRange
        }

        // A generic `T.rangeTo`/`T.rangeUntil` expression returns a heap-backed
        // ComparableRange<T>/ComparableOpenEndRange<T>, not a RuntimeRangeBox.
        // Keep its interface dispatch unless its concrete range element type is
        // one of the primitive kinds represented by RuntimeRangeBox.
        guard case let .classType(classType) = sema.types.kind(of: nonNullReceiverType) else {
            return nil
        }
        let rangeInterfaceNames = ["ClosedRange", "OpenEndRange"]
        for rangeInterfaceName in rangeInterfaceNames {
            guard let rangeInterface = sema.symbols.lookup(fqName: [
                interner.intern("kotlin"),
                interner.intern("ranges"),
                interner.intern(rangeInterfaceName),
            ]),
                  let typeArguments = sema.types.liftedNominalSupertypeArgs(
                      from: classType.classSymbol,
                      childArgs: classType.args,
                      to: rangeInterface
                  ),
                  let typeArgument = typeArguments.first
            else {
                continue
            }
            let elementType: TypeID
            switch typeArgument {
            case let .invariant(type), let .out(type), let .in(type):
                elementType = type
            case .star:
                continue
            }
            if elementType == sema.types.intType { return .intRange }
            if elementType == sema.types.longType { return .longRange }
            if elementType == sema.types.charType { return .charRange }
            if elementType == sema.types.uintType { return .uintRange }
            if elementType == sema.types.ulongType { return .ulongRange }
            return nil
        }
        return nil
    }

    /// `x downTo y` materializes a progression object at runtime. Int `downTo`
    /// already binds the nominal IntProgression type; non-Int operands keep
    /// the scalar range marker, so member-call dispatch must still see the
    /// progression kind for the bound member to live on the class the runtime
    /// object actually instantiates — selecting the range member would emit a
    /// call whose receiver type can never hold the materialized object (a JVM
    /// `invokevirtual` on `IntRange` against an `IntProgression` fails
    /// verification).
    static func memberCallReceiverKind(
        _ kind: MemberDispatchReceiverKind?,
        receiverExpr: ExprID,
        ast: ASTModule
    ) -> MemberDispatchReceiverKind? {
        guard case let .binary(op, _, _, _) = ast.arena.expr(receiverExpr),
              op == .downTo
        else {
            return kind
        }
        switch kind {
        case .intRange:
            return .intProgression
        case .longRange:
            return .longProgression
        case .charRange:
            return .charProgression
        case .uintRange:
            return .uintProgression
        case .ulongRange:
            return .ulongProgression
        default:
            return kind
        }
    }

    static func collectionReceiverKind(
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> MemberDispatchReceiverKind? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullReceiverType, sema: sema) else {
            return nil
        }

        let knownNames = KnownCompilerNames(interner: interner)
        switch knownNames.collectionKind(of: symbol) {
        case .map?:
            return .map
        case .set?:
            return .set
        case .list?:
            return .list
        case .collection?:
            return .collection
        case .sequence?:
            return .sequence
        case .array?, nil:
            break
        }

        if symbol.name == interner.intern("Iterable")
            || symbol.fqName == [
                interner.intern("kotlin"),
                interner.intern("collections"),
                interner.intern("Iterable"),
            ]
        {
            return .iterable
        }
        return nil
    }

    static func stringReceiverKind(
        receiverType: TypeID,
        sema: SemaModule) -> MemberDispatchReceiverKind? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        if sema.types.isSubtype(nonNullReceiverType, sema.types.stringType) {
            return .string
        }
        if let charSequenceSymbol = sema.types.charSequenceInterfaceSymbol,
           case let .classType(classType) = sema.types.kind(of: nonNullReceiverType),
           classType.classSymbol == charSequenceSymbol
        {
            return .charSequence
        }
        return nil
    }

    static func rangeRuntimeLinkName(for key: MemberDispatchKey) -> String? {
        LeanParser.rangeRuntimeLinkName(for: key)
    }

    static func collectionRuntimeLinkName(for key: MemberDispatchKey) -> String? {
        guard let ownerKind = stdlibSurfaceOwnerKind(for: key.receiverKind) else {
            return nil
        }
        return StdlibSurfaceSpec.collectionHOFMember(
            ownerKind: ownerKind,
            memberName: key.memberName,
            arity: key.arity
        )?.runtimeLinkName
    }

    static func stringRuntimeCall(for key: MemberDispatchKey) -> MemberRuntimeCallSpec? {
        guard key.receiverKind == .string else {
            return nil
        }

        switch (key.memberName, key.arity) {
        case ("lowercase", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "kk_string_lowercase_flat")
        case ("uppercase", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "kk_string_uppercase_flat")
        case ("toDouble", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_toDouble_flat", canThrow: true)
        case ("toDoubleOrNull", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_toDoubleOrNull_flat")
        case ("toFloatOrNull", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_toFloatOrNull_flat")
        case ("toRegex", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_toRegex_flat")
        case ("firstOrNull", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_firstOrNull_flat")
        case ("lastOrNull", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_lastOrNull_flat")
        case ("singleOrNull", 0):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_singleOrNull_flat")
        case ("get", 1):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_get_flat")
        case ("compareTo", 1):
            return MemberRuntimeCallSpec(runtimeLinkName: "kk_string_compareTo_flat")
        case ("matches", 1):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_matches_regex_flat")
        case ("encodeToByteArray", 1):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_encodeToByteArray_charset_flat")
        case ("toByteArray", 1):
            return MemberRuntimeCallSpec(runtimeLinkName: "__kk_string_toByteArray_charset_flat")

        default:
            return nil
        }
    }

    static func rangeFirstLastPropertyLinkName(kind: MemberDispatchReceiverKind, wantLast: Bool) -> String {
        rangeFirstLastLinkName(kind: kind, wantLast: wantLast, orThrow: false)
    }

    static func rangeFirstLastOrThrowLinkName(kind: MemberDispatchReceiverKind, wantLast: Bool) -> String {
        rangeFirstLastLinkName(kind: kind, wantLast: wantLast, orThrow: true)
    }

    private static func rangeFirstLastLinkName(
        kind: MemberDispatchReceiverKind,
        wantLast: Bool,
        orThrow: Bool
    ) -> String {
        let member = wantLast ? "last" : "first"
        if orThrow {
            if kind.isULongRangeLike {
                return "__kk_ulong_range_\(member)_orThrow"
            }
            if kind.isUIntRangeLike {
                return "__kk_uint_range_\(member)_orThrow"
            }
            return "__kk_range_\(member)_orThrow"
        }
        // KSP-1523/KSP-1524: the non-throwing property getter has no
        // dedicated `__kk_uint_range_first`/`__kk_ulong_range_first` (or `_last`)
        // entry point — both UInt and ULong share the common `__kk_range_*`
        // bridge with signed ranges. The raw bits stored in the box are
        // reinterpreted by the caller, so no unsigned-specific comparison is
        // needed for a plain getter (unlike `contains`, which does need one).
        return "__kk_range_\(member)"
    }

    private static func stdlibSurfaceOwnerKind(
        for receiverKind: MemberDispatchReceiverKind
    ) -> StdlibSurfaceOwnerKind? {
        switch receiverKind {
        case .map:
            return .map
        case .sequence:
            return .sequence
        case .iterable, .list, .set, .collection:
            return .list
        default:
            return nil
        }
    }
}
