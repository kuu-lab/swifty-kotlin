
struct MemberCallReceiver {
    let expr: ExprID
    let loweredID: KIRExprID
    let typeOverride: TypeID?

    init(expr: ExprID, loweredID: KIRExprID, typeOverride: TypeID? = nil) {
        self.expr = expr
        self.loweredID = loweredID
        self.typeOverride = typeOverride
    }

    func type(in sema: SemaModule) -> TypeID? {
        typeOverride ?? sema.bindings.exprType(for: expr)
    }
}

/// Selects the runtime operator after the direct or safe call admits the receiver.
/// Keep the raw right-hand type for bitwise and shift validation.
func integralMemberOperatorCallee(
    _ name: String,
    receiverType nonNullReceiverType: TypeID,
    rawRhsType: TypeID,
    types: TypeSystem,
    interner: StringInterner
) -> InternedString? {
    let intType = types.intType
    let longType = types.longType
    let uintType = types.uintType
    let ulongType = types.ulongType
    let ubyteType = types.ubyteType
    let ushortType = types.ushortType
    let nonNullRhsType = types.makeNonNullable(rawRhsType)
    let isShiftReceiver = nonNullReceiverType == intType || nonNullReceiverType == longType || nonNullReceiverType == uintType || nonNullReceiverType == ulongType
    let isBitwiseReceiver = isShiftReceiver || nonNullReceiverType == ubyteType || nonNullReceiverType == ushortType
    let isUnsignedReceiver = types.isUnsigned(nonNullReceiverType)
    return switch name {
    case "plus":
        interner.intern("kk_op_add")
    case "minus":
        interner.intern("kk_op_sub")
    case "times":
        interner.intern("kk_op_mul")
    case "div":
        // swiftlint:disable:next void_function_in_ternary
        isUnsignedReceiver ? interner.intern("kk_op_udiv") : interner.intern("kk_op_div")
    case "floorDiv":
        // swiftlint:disable:next void_function_in_ternary
        isUnsignedReceiver ? interner.intern("kk_op_udiv") : interner.intern("kk_op_floor_div")
    case "rem":
        // swiftlint:disable:next void_function_in_ternary
        isUnsignedReceiver ? interner.intern("kk_op_urem") : interner.intern("kk_op_mod")
    case "mod":
        isUnsignedReceiver
            // swiftlint:disable:next void_function_in_ternary
            ? interner.intern("kk_op_urem")
            : interner.intern(nonNullReceiverType == longType || nonNullRhsType == longType ? "kk_op_lfloor_mod" : "kk_op_floor_mod")
    case "and":
        isBitwiseReceiver && rawRhsType == nonNullReceiverType ? interner.intern("kk_bitwise_and") : nil
    case "or":
        isBitwiseReceiver && rawRhsType == nonNullReceiverType ? interner.intern("kk_bitwise_or") : nil
    case "xor":
        isBitwiseReceiver && rawRhsType == nonNullReceiverType ? interner.intern("kk_bitwise_xor") : nil
    case "shl":
        isShiftReceiver && rawRhsType == intType ? interner.intern("kk_op_shl") : nil
    case "shr":
        isShiftReceiver && rawRhsType == intType ? interner.intern("kk_op_shr") : nil
    case "ushr":
        (nonNullReceiverType == intType || nonNullReceiverType == longType) && rawRhsType == intType ? interner.intern("kk_op_ushr") : nil
    default:
        nil
    }
}

/// Selects the runtime conversion shared by direct and safe primitive member calls.
/// Callers still own identity conversions, operand materialization and null handling.
private func primitiveMemberConversionCallee(
    _ name: String,
    receiverType: TypeID,
    resultType: TypeID,
    types: TypeSystem,
    interner: StringInterner
) -> InternedString? {
    let intType = types.intType
    let longType = types.longType
    let uintType = types.uintType
    let ulongType = types.ulongType
    let ubyteType = types.ubyteType
    let ushortType = types.ushortType
    let byteType = types.byteType
    let shortType = types.shortType
    let floatType = types.floatType
    let doubleType = types.doubleType
    return switch (name, receiverType, resultType) {
    case ("toInt", uintType, intType): interner.intern("kk_uint_to_int")
    case ("toInt", ulongType, intType): interner.intern("kk_ulong_to_int")
    case ("toInt", ubyteType, intType): interner.intern("kk_ubyte_to_int")
    case ("toInt", ushortType, intType): interner.intern("kk_ushort_to_int")
    case ("toInt", doubleType, intType): interner.intern("__kk_double_to_int")
    case ("toInt", floatType, intType): interner.intern("__kk_float_to_int")
    case ("toInt", longType, intType): interner.intern("kk_long_to_int")
    case ("toUInt", intType, uintType): interner.intern("kk_int_to_uint")
    case ("toUInt", longType, uintType): interner.intern("kk_long_to_uint")
    case ("toUInt", ubyteType, uintType): interner.intern("kk_ubyte_to_uint")
    case ("toUInt", ushortType, uintType): interner.intern("kk_ushort_to_uint")
    case ("toUInt", byteType, uintType): interner.intern("kk_int_to_uint")
    case ("toUInt", shortType, uintType): interner.intern("kk_int_to_uint")
    // KSP-1533: ULong.toUInt() narrows 64 bits to 32 and must mask the
    // high bits away (kk_ulong_to_uint has no dedicated symbol; reuse
    // kk_long_to_uint, which already truncates via UInt32(truncatingIfNeeded:)
    // on the same raw-register representation).
    case ("toUInt", ulongType, uintType): interner.intern("kk_long_to_uint")
    case ("toLong", intType, longType): interner.intern("kk_int_to_long")
    case ("toLong", uintType, longType): interner.intern("kk_uint_to_long")
    case ("toLong", ubyteType, longType): interner.intern("kk_ubyte_to_long")
    case ("toLong", ushortType, longType): interner.intern("kk_ushort_to_long")
    case ("toLong", doubleType, longType): interner.intern("__kk_double_to_long")
    case ("toLong", floatType, longType): interner.intern("__kk_float_to_long")
    case ("toULong", intType, ulongType): interner.intern("kk_int_to_ulong")
    case ("toULong", longType, ulongType): interner.intern("kk_long_to_ulong")
    case ("toULong", uintType, ulongType): interner.intern("kk_uint_to_ulong")
    case ("toULong", ubyteType, ulongType): interner.intern("kk_ubyte_to_ulong")
    case ("toULong", ushortType, ulongType): interner.intern("kk_ushort_to_ulong")
    case ("toULong", byteType, ulongType): interner.intern("kk_int_to_ulong")
    case ("toULong", shortType, ulongType): interner.intern("kk_int_to_ulong")
    case ("toFloat", intType, floatType): interner.intern("kk_int_to_float")
    case ("toFloat", longType, floatType): interner.intern("kk_long_to_float")
    case ("toFloat", uintType, floatType): interner.intern("kk_uint_to_float")
    case ("toFloat", ulongType, floatType): interner.intern("kk_ulong_to_float")
    case ("toFloat", ubyteType, floatType): interner.intern("kk_ubyte_to_float")
    case ("toFloat", ushortType, floatType): interner.intern("kk_ushort_to_float")
    case ("toFloat", byteType, floatType): interner.intern("kk_int_to_float")
    case ("toFloat", shortType, floatType): interner.intern("kk_int_to_float")
    case ("toFloat", doubleType, floatType): interner.intern("kk_double_to_float")
    case ("toDouble", uintType, doubleType): interner.intern("kk_uint_to_double")
    case ("toDouble", ulongType, doubleType): interner.intern("kk_ulong_to_double")
    case ("toDouble", ubyteType, doubleType): interner.intern("kk_ubyte_to_double")
    case ("toDouble", ushortType, doubleType): interner.intern("kk_ushort_to_double")
    case ("toDouble", byteType, doubleType): interner.intern("kk_int_to_double_bits")
    case ("toDouble", shortType, doubleType): interner.intern("kk_int_to_double_bits")
    case ("toDouble", longType, doubleType): interner.intern("kk_long_to_double")
    case ("toDouble", floatType, doubleType): interner.intern("__kk_float_to_double_bits")
    case ("toByte", intType, byteType): interner.intern("kk_int_to_byte")
    case ("toByte", longType, byteType): interner.intern("kk_long_to_byte")
    case ("toByte", uintType, byteType): interner.intern("kk_uint_to_byte")
    case ("toByte", ulongType, byteType): interner.intern("kk_ulong_to_byte")
    case ("toByte", ubyteType, byteType): interner.intern("kk_ubyte_to_byte")
    case ("toByte", ushortType, byteType): interner.intern("kk_ushort_to_byte")
    case ("toByte", shortType, byteType): interner.intern("kk_int_to_byte")
    case ("toShort", intType, shortType): interner.intern("kk_int_to_short")
    case ("toShort", longType, shortType): interner.intern("kk_long_to_short")
    case ("toShort", uintType, shortType): interner.intern("kk_uint_to_short")
    case ("toShort", ulongType, shortType): interner.intern("kk_ulong_to_short")
    case ("toShort", ubyteType, shortType): interner.intern("kk_ubyte_to_short")
    case ("toShort", ushortType, shortType): interner.intern("kk_ushort_to_short")
    case ("toUByte", intType, ubyteType): interner.intern("kk_int_to_ubyte")
    case ("toUByte", longType, ubyteType): interner.intern("kk_long_to_ubyte")
    case ("toUByte", uintType, ubyteType): interner.intern("kk_uint_to_ubyte")
    case ("toUByte", ulongType, ubyteType): interner.intern("kk_ulong_to_ubyte")
    case ("toUByte", ushortType, ubyteType): interner.intern("kk_ushort_to_ubyte")
    case ("toUByte", byteType, ubyteType): interner.intern("kk_byte_to_ubyte")
    case ("toUByte", shortType, ubyteType): interner.intern("kk_short_to_ubyte")
    case ("toUShort", intType, ushortType): interner.intern("kk_int_to_ushort")
    case ("toUShort", byteType, ushortType): interner.intern("kk_int_to_ushort")
    case ("toUShort", shortType, ushortType): interner.intern("kk_int_to_ushort")
    case ("toUShort", longType, ushortType): interner.intern("kk_long_to_ushort")
    case ("toUShort", uintType, ushortType): interner.intern("kk_uint_to_ushort")
    case ("toUShort", ulongType, ushortType): interner.intern("kk_ulong_to_ushort")
    case ("toUShort", ubyteType, ushortType): interner.intern("kk_ubyte_to_ushort")
    default: nil
    }
}

enum PrimitiveMemberConversionPlan: Equatable {
    case runtime(InternedString)
    case identity
    case representationPreserving
}

/// Shared primitive conversion selection for ordinary and safe member calls.
/// The caller still owns nullable storage and boxing; no call is emitted
/// merely because a receiver happens to be a primitive.
func primitiveMemberConversionPlan(
    _ name: String,
    receiverType: TypeID,
    resultType: TypeID,
    types: TypeSystem,
    interner: StringInterner
) -> PrimitiveMemberConversionPlan? {
    if let callee = primitiveMemberConversionCallee(
        name, receiverType: receiverType, resultType: resultType,
        types: types, interner: interner
    ) {
        return .runtime(callee)
    }
    guard case let .primitive(receiver, .nonNull) = types.kind(of: receiverType),
          case let .primitive(result, .nonNull) = types.kind(of: resultType),
          receiver != .boolean
    else { return nil }

    switch (name, receiver, result) {
    case ("toLong", .ulong, .long),
         ("toULong", .long, .ulong),
         ("toInt", .char, .int),
         ("toInt", .byte, .int), ("toInt", .short, .int),
         ("toLong", .byte, .long), ("toLong", .short, .long),
         ("toShort", .byte, .short):
        return .representationPreserving
    default:
        break
    }
    // An identity conversion must also name its actual result type. Do
    // not hijack a different same-named operation with a mismatched result.
    if receiver == result, name == "to" + receiver.kotlinName {
        return .identity
    }
    return nil
}

/// Tag scheme shared by every `kk_any_to_string`/`kk_any_hashCode`/`kk_any_equals`
/// call site (Any-fallback member calls, string concatenation/interpolation,
/// data class `toString()` synthesis, `println(dataClass)` rewriting, ...):
/// 1=default (erased Any), 2=Boolean, 3=String, 4=Char, 5=Float,
/// 6=Double, 7=ULong, 8=Long, 9=UInt, 10=UByte, 11=UShort, 12=Byte,
/// 13=Short, 14=Int. Tag 14 keeps raw signed Int payloads distinct from
/// erased object/function handles at Any boundaries. ULong spans the full 64
/// bits, so `kk_any_to_string` must reinterpret it as unsigned; treating it as
/// signed would print a negative value or even "null" when the bits equal
/// Int.min. UInt/UByte/
/// UShort are zero-extended into this container, so their dedicated tags let
/// `kk_any_hashCode` reinterpret the low 32/8/16 bits as Kotlin's signed
/// backing value. UIntArray views may retain sign-extended IntArray words, so
/// `kk_any_to_string` also interprets tag 9 as a 32-bit unsigned value. The
/// primitive-specific tags preserve boxed `equals` type identity while values
/// are still unboxed.
/// This is a free function (not a `CallLowerer` method) so every lowering pass
/// that dispatches through these Any bridges shares the exact same tag computation.
func computeAnyFallbackTag(for type: TypeID, sema: SemaModule) -> Int64 {
    // Value classes can expose a raw primitive through a generic type
    // parameter when their receiver is unboxed. Preserve that primitive's
    // renderer tag so a generic `T.toString()` decodes Float/Double bits
    // instead of interpreting them as an Int or pointer.
    let tagType = resolvePrimitiveValueUpperBound(
        of: type,
        types: sema.types,
        symbols: sema.symbols
    ) ?? sema.types.makeNonNullable(type)
    // Enum entries use ordinal-backed RuntimeIntBox boxes, but their Any
    // rendering and identity are nominal. Do not let the value-class kind
    // resolution below reclassify them as plain signed integers.
    if case let .classType(classType) = sema.types.kind(of: tagType),
       sema.symbols.symbol(classType.classSymbol)?.kind == .enumClass
    {
        return 1
    }
    // Value-class receivers are unboxed at this call boundary, so their raw
    // payload needs the same tag as the underlying primitive (e.g. Long).
    // Otherwise an explicitly-invoked Any.equals compares a raw Long as Int
    // against the boxed Long argument and rejects equal values.
    return switch resolveValueClassKind(
        sema.types.kind(of: sema.types.makeNonNullable(tagType)),
        types: sema.types,
        symbols: sema.symbols
    ) {
    case .primitive(.boolean, _):
        2
    case .stringStruct:
        3
    case .primitive(.char, _):
        4
    case .primitive(.float, _):
        5
    case .primitive(.double, _):
        6
    case .primitive(.ulong, _):
        7
    case .primitive(.long, _):
        8
    case .primitive(.int, _):
        14
    case .primitive(.uint, _):
        9
    case .primitive(.ubyte, _):
        10
    case .primitive(.ushort, _):
        11
    case .primitive(.byte, _):
        12
    case .primitive(.short, _):
        13
    default:
        1
    }
}

func usesPrimitiveAnyFallbackRepresentation(for type: TypeID, sema: SemaModule) -> Bool {
    let kind = sema.types.kind(of: sema.types.makeNonNullable(type))
    if case .primitive = kind {
        return true
    }
    guard case let .classType(classType) = kind,
          let symbol = sema.symbols.symbol(classType.classSymbol),
          symbol.kind != .enumClass,
          symbol.flags.contains(.valueType),
          case .primitive = resolveValueClassKind(kind, types: sema.types, symbols: sema.symbols)
    else {
        return false
    }
    return true
}

/// Boxes a statically non-null Long, ULong, or Double before generic Any
/// dispatch (`kk_any_hashCode`/`kk_any_equals`). Their raw 64-bit
/// representations can equal the runtime null sentinel, so passing them
/// directly would turn a legitimate value into the null hash or a null
/// equality operand (KUU-3784). `boxValueForAnySlot` selects the `_nonnull`
/// callee variants for these types while leaving nullable sources on their
/// existing sentinel-preserving path.
func boxSentinelProneValueForAnyDispatch(
    _ value: KIRExprID,
    sourceType: TypeID,
    sema: SemaModule,
    interner: StringInterner,
    arena: KIRArena,
    into instructions: inout [KIRInstruction]
) -> KIRExprID {
    switch sema.types.kind(of: sourceType) {
    case .primitive(.long, .nonNull),
         .primitive(.ulong, .nonNull),
         .primitive(.double, .nonNull):
        return boxValueForAnySlot(
            value,
            sourceType: sourceType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner,
            arena: arena,
            resultType: sema.types.anyType,
            requireNonNull: true,
            sema: sema,
            into: &instructions
        )
    default:
        return value
    }
}

/// `.synthetic` enum classes (Platform.OsFamily, RegexOption, …) are
/// header-only symbols with no source declSite, so
/// DataEnumSealedSynthesisPass never synthesizes their helper — see
/// `emitBoxCallWithValueClassTag`, which skips them for the same reason.
/// A nullable enum is excluded too: its null sentinel would be fed to the
/// helper as an ordinal.
func resolveEnumOrdinalToNameCallee(
    for type: TypeID,
    sema: SemaModule,
    interner: StringInterner
) -> (callee: InternedString, symbol: SymbolID?)? {
    guard case let .classType(classType) = sema.types.kind(of: type),
          classType.nullability == .nonNull,
          let symbol = sema.symbols.symbol(classType.classSymbol),
          symbol.kind == .enumClass
    else {
        return nil
    }
    // `.synthetic` header-only enum classes (Platform.OsFamily, RegexOption,
    // …) never get a `$enumOrdinalToName` helper, so a bare-name call would
    // not resolve. Enums imported from a `.kklib` are `.synthetic`-flagged
    // too, but their helper is serialized with the artifact — keep those
    // when the helper symbol is actually present (KUU-1364: `p.kind`).
    if symbol.flags.contains(.synthetic) {
        let probeName = NameMangler.enumOrdinalToNameHelperName(for: symbol, interner: interner)
        let helperExists = sema.symbols.lookupAll(fqName: symbol.fqName + [probeName]).contains { id in
            sema.symbols.symbol(id).map { $0.kind == .function } ?? false
        }
        guard helperExists else {
            return nil
        }
    }
    if let override = enumToStringOverrideHelper(for: symbol, symbols: sema.symbols, interner: interner) {
        return (override.name, override.symbol)
    }
    let helperName = NameMangler.enumOrdinalToNameHelperName(for: symbol, interner: interner)
    let helperSymbol = sema.symbols.lookupAll(fqName: symbol.fqName + [helperName]).first { id in
        sema.symbols.symbol(id).map { $0.kind == .function } ?? false
    }
    return (helperName, helperSymbol)
}

func resolveClassToStringSymbol(
    for classSymbolID: SymbolID,
    sema: SemaModule,
    interner: StringInterner
) -> SymbolID? {
    let toStringName = interner.intern("toString")
    var currentSymbolID = classSymbolID
    var visited: Set<SymbolID> = []

    while visited.insert(currentSymbolID).inserted {
        guard let classSymbol = sema.symbols.symbol(currentSymbolID) else {
            break
        }
        let candidate = sema.symbols.lookupAll(
            fqName: classSymbol.fqName + [toStringName]
        ).first { id in
            guard let symbol = sema.symbols.symbol(id), symbol.kind == .function,
                  // A member extension is only callable inside its owner with
                  // an explicit extension receiver — it can never be the
                  // erased-`Any` `toString` implementation, whose dispatch ABI
                  // passes the instance alone (KUU-3824).
                  !symbol.flags.contains(.memberExtension)
            else {
                return false
            }
            guard let signature = sema.symbols.functionSignature(for: id) else {
                return true
            }
            return signature.parameterTypes.isEmpty
                && signature.contextParameterTypes.isEmpty
        }
        if let candidate,
           let symbol = sema.symbols.symbol(candidate),
           !isSyntheticAnyToStringSymbol(symbol, interner: interner)
        {
            return candidate
        }

        guard let superclass = sema.symbols.directSupertypes(for: currentSymbolID).first(where: { id in
            sema.symbols.symbol(id)?.kind == .class
        }) else {
            break
        }
        currentSymbolID = superclass
    }
    return nil
}

/// `type` may be nullable: the class symbol is resolved from its non-null
/// form, but callers passing a nullable `type` are responsible for
/// null-guarding the receiver before invoking the returned callee (calling a
/// member function on a null receiver crashes) — see the null-guard scaffold
/// in `CallLowerer.emitAnyToStringWithNullGuard` for the pattern.
func resolveClassOwnToStringCallee(
    for type: TypeID,
    sema: SemaModule,
    interner: StringInterner
) -> (callee: InternedString, symbol: SymbolID)? {
    let toStringName = interner.intern("toString")
    let toStringSymbolID: SymbolID?
    if case .unit = sema.types.kind(of: sema.types.makeNonNullable(type)) {
        guard let unitClassSymbol = sema.types.unitClassSymbol,
              let unitSymbol = sema.symbols.symbol(unitClassSymbol)
        else {
            return nil
        }
        let toStringFQName = unitSymbol.fqName + [toStringName]
        toStringSymbolID = sema.symbols.lookupAll(fqName: toStringFQName).first { id in
            guard let symbol = sema.symbols.symbol(id), symbol.kind == .function else {
                return false
            }
            return sema.symbols.functionSignature(for: id)?.parameterTypes.isEmpty ?? true
        }
    } else {
        guard let (_, classSymbol) = resolveClassTypeSymbol(type, sema: sema) else {
            return nil
        }
        // Enum base values are tagged ordinal boxes whose override is registered
        // with runtime Any dispatch, rather than ordinary vtable receivers.
        // HashSet, ULongRange, and ULongProgression are source-backed for
        // their nominal APIs, but their runtime representations do not carry
        // Kotlin vtables. Fall back to the generic Any path, whose runtime
        // formatter understands these boxes.
        let knownNames = KnownCompilerNames(interner: interner)
        let isRuntimeBackedULongRange = ["ULongRange", "ULongProgression"].contains { name in
            classSymbol.fqName == [
                interner.intern("kotlin"),
                interner.intern("ranges"),
                interner.intern(name),
            ]
        }
        guard classSymbol.fqName != knownNames.kotlinCollectionsHashSetFQName,
              classSymbol.fqName != [interner.intern("kotlin"), interner.intern("Enum")],
              !isRuntimeBackedULongRange
        else {
            return nil
        }
        toStringSymbolID = resolveClassToStringSymbol(
            for: classSymbol.id,
            sema: sema,
            interner: interner
        )
    }
    guard let toStringSymbolID,
          let toStringSymbol = sema.symbols.symbol(toStringSymbolID),
          !isSyntheticAnyToStringSymbol(toStringSymbol, interner: interner)
    else {
        return nil
    }
    let externalLinkName = sema.symbols.externalLinkName(for: toStringSymbolID)
    let callee: InternedString = if let externalLinkName, !externalLinkName.isEmpty {
        interner.intern(externalLinkName)
    } else {
        toStringName
    }
    return (callee, toStringSymbolID)
}

public func isSyntheticAnyToStringSymbol(_ sym: SemanticSymbol, interner: StringInterner) -> Bool {
    guard sym.flags.contains(.synthetic) else { return false }
    let anyToStringFQName: [InternedString] = [interner.intern("kotlin"), interner.intern("Any"), interner.intern("toString")]
    return sym.fqName == anyToStringFQName
}

extension CallLowerer {
    static let unresolvedCoroutineHandleMemberNames: Set<String> = [
        "await", "join", "awaitCompletion",
        "cancel", "complete", "completeExceptionally",
        "isActive", "isCompleted", "isCancelled"
    ]
    static let unresolvedChannelMemberNames: Set<String> = ["send", "receive"]
    static let unresolvedFlowMemberNames: Set<String> = [
        "buffer", "conflate", "collectLatest", "debounce", "sample", "flowOn",
        "transform", "dropWhile", "flatMapConcat", "flatMapMerge", "flatMapLatest",
        "catch", "retry", "retryWhen", "single",
    ]

    enum PrimitiveCompareABIKind: Int32 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case boolean = 4
        case char = 5
        case float = 6
        case double = 7
    }

    func primitiveCompareABIKind(for type: TypeID, sema: SemaModule) -> PrimitiveCompareABIKind? {
        switch sema.types.kind(of: sema.types.makeNonNullable(type)) {
        case .primitive(.byte, _), .primitive(.short, _), .primitive(.int, _),
             .primitive(.ubyte, _), .primitive(.ushort, _):
            return .int
        case .primitive(.long, _):
            return .long
        case .primitive(.uint, _):
            return .uint
        case .primitive(.ulong, _):
            return .ulong
        case .primitive(.boolean, _):
            return .boolean
        case .primitive(.char, _):
            return .char
        case .primitive(.float, _):
            return .float
        case .primitive(.double, _):
            return .double
        default:
            return nil
        }
    }

    func anyFallbackTag(for type: TypeID, sema: SemaModule) -> Int64 {
        computeAnyFallbackTag(for: type, sema: sema)
    }

    func smartcastNarrowedPrimitiveType(of type: TypeID, sema: SemaModule) -> TypeID? {
        switch sema.types.kind(of: type) {
        case .primitive(_, .nonNull):
            return type
        case let .intersection(parts):
            return parts.first {
                if case .primitive(_, .nonNull) = sema.types.kind(of: $0) { return true }
                return false
            }
        default:
            return nil
        }
    }

    func smartcastStorageNeedsPrimitiveUnbox(
        _ storedKind: TypeKind,
        narrowedPrimitive: PrimitiveType
    ) -> Bool {
        switch storedKind {
        case let .primitive(storedPrimitive, .nullable):
            storedPrimitive == narrowedPrimitive
        case .any, .typeParam, .classType:
            true
        default:
            false
        }
    }

    func materializePrimitiveValue(
        _ value: KIRExprID,
        toType primitiveType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard case let .primitive(narrowedPrimitive, .nonNull) = sema.types.kind(of: primitiveType),
              let storedType = arena.exprType(value),
              smartcastStorageNeedsPrimitiveUnbox(
                  sema.types.kind(of: storedType),
                  narrowedPrimitive: narrowedPrimitive
              )
        else {
            return nil
        }
        let narrowed = arena.appendTemporary(type: primitiveType)
        instructions.append(.copy(from: value, to: narrowed))
        return narrowed
    }

    func materializeSmartcastedPrimitiveValue(
        _ value: KIRExprID,
        boundType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let boundType else { return nil }
        if case let .primitive(primitive, .nullable) = sema.types.kind(of: boundType),
           let storedType = arena.exprType(value),
           smartcastStorageNeedsNullablePrimitiveAlias(
               sema.types.kind(of: storedType), primitive: primitive
           )
        {
            // A nullable primitive smartcast keeps the erased box or null
            // sentinel representation. Give the value its narrowed static
            // type so equality lowering can select the IEEE-aware nullable
            // comparison bridge without unboxing away nullness.
            let narrowed = arena.appendTemporary(type: boundType)
            instructions.append(.copy(from: value, to: narrowed))
            return narrowed
        }
        guard let primitiveType = smartcastNarrowedPrimitiveType(of: boundType, sema: sema) else { return nil }
        return materializePrimitiveValue(
            value, toType: primitiveType, sema: sema, arena: arena,
            instructions: &instructions
        )
    }

    func materializeSmartcastedValueClassValue(
        _ value: KIRExprID,
        boundType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard let boundType,
              let targetClass = resolveClassType(boundType, sema: sema),
              let targetSymbol = sema.symbols.symbol(targetClass.classSymbol),
              targetSymbol.flags.contains(.valueType),
              sema.symbols.effectiveValueClassUnderlyingType(for: targetClass.classSymbol) != nil,
              let storedType = arena.exprType(value)
        else {
            return nil
        }
        switch sema.types.kind(of: storedType) {
        case .any, .typeParam:
            break
        default:
            return nil
        }

        let targetType = sema.types.make(.classType(targetClass))
        let result = arena.appendTemporary(type: targetType)
        if let valueClassSymbol = nullableUnderlyingValueClassSymbol(
            of: sema.types.kind(of: targetType), types: sema.types, symbols: sema.symbols
        ) {
            emitValueClassUnboxCall(
                value: value,
                classSymbol: valueClassSymbol,
                result: result,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                into: &instructions
            )
            return result
        }

        let targetKind = resolveValueClassKind(
            sema.types.kind(of: targetType), types: sema.types, symbols: sema.symbols
        )
        if case .primitive(_, .nonNull) = targetKind,
           let unboxCallee = BoxingCalleeTable(interner: interner).unboxCallee(
               for: targetKind, requireNonNull: true, preferStaticPrimitive: true
           )
        {
            instructions.append(.call(
                callee: unboxCallee,
                arguments: [value],
                result: result,
                canThrow: false
            ))
            return result
        }
        if let valueClassSymbol = referenceBackedValueClassSymbol(
            of: sema.types.kind(of: targetType), types: sema.types, symbols: sema.symbols
        ) {
            emitValueClassUnboxCall(
                value: value,
                classSymbol: valueClassSymbol,
                result: result,
                types: sema.types,
                symbols: sema.symbols,
                interner: interner,
                arena: arena,
                into: &instructions
            )
            return result
        }
        return nil
    }

    private func smartcastStorageNeedsNullablePrimitiveAlias(
        _ storedKind: TypeKind,
        primitive: PrimitiveType
    ) -> Bool {
        switch storedKind {
        case .any, .typeParam, .classType:
            true
        case let .primitive(storedPrimitive, .nullable):
            storedPrimitive != primitive
        default:
            false
        }
    }

    /// Target kind for `kk_number_to_primitive` (KSP-1540). Mirrors the
    /// Runtime-side `RuntimeNumberConversionTargetKind` by raw value — the two
    /// enums live in separate modules linked only through the C ABI, so they
    /// must be kept in sync manually.
    enum NumberConversionTargetKind: Int32 {
        case double = 0
        case float = 1
        case long = 2
        case int = 3
        case short = 4
        case byte = 5
        case char = 6
    }

    func numberConversionTargetKind(for calleeName: InternedString, interner: StringInterner) -> NumberConversionTargetKind? {
        switch interner.resolve(calleeName) {
        case "toDouble": return .double
        case "toFloat": return .float
        case "toLong": return .long
        case "toInt": return .int
        case "toShort": return .short
        case "toByte": return .byte
        case "toChar": return .char
        default: return nil
        }
    }

    func enumOrdinalToNameCallee(
        for type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> (callee: InternedString, symbol: SymbolID?)? {
        resolveEnumOrdinalToNameCallee(for: type, sema: sema, interner: interner)
    }

    /// guarding against the null-sentinel collision for nullable
    /// Float?/Double?/ULong? (tags 5/6/7): their null-sentinel bit pattern
    /// (Int.min) coincides with a legitimate in-range value (-0.0, or a
    /// ULong of exactly 2^63), and kk_any_to_string decodes those tags
    /// *before* checking for the sentinel, so an actually-null value must be
    /// intercepted here first or it renders as that in-range value instead of
    /// "null". Every call site that stringifies an arbitrary Any-typed value
    /// for concatenation/interpolation should route through this helper
    func emitAnyToStringWithNullGuard(
        valueID: KIRExprID,
        valueType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if sema.types.makeNonNullable(valueType) == sema.types.stringType,
           sema.types.nullability(of: valueType) != .nonNull
        {
            return emitNullableStringConversion(
                valueID: valueID, stringType: sema.types.stringType, arena: arena,
                interner: interner, instructions: &instructions
            )
        }
        return emitRuntimeStringConversion(
            valueID: valueID, valueType: valueType, sema: sema, arena: arena,
            interner: interner, instructions: &instructions
        )
    }

    func emitNullableStringConversion(
        valueID: KIRExprID,
        stringType: TypeID,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let converted = arena.appendTemporary(type: stringType)
        let nullString = interner.intern("null")
        let nullStringID = arena.appendExpr(.stringLiteral(nullString), type: stringType)
        instructions.append(.constValue(result: nullStringID, value: .stringLiteral(nullString)))
        let nonNullLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        instructions.append(.jumpIfNotNull(value: valueID, target: nonNullLabel))
        instructions.append(.copy(from: nullStringID, to: converted))
        instructions.append(.jump(endLabel))
        instructions.append(.label(nonNullLabel))
        instructions.append(.copy(from: valueID, to: converted))
        instructions.append(.label(endLabel))
        return converted
    }

    func emitRuntimeStringConversion(
        valueID: KIRExprID,
        valueType: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let intType = sema.types.make(.primitive(.int, .nonNull))
        let stringType = sema.types.stringType
        let isNullable = sema.types.makeNonNullable(valueType) != valueType
        let isUnit: Bool = if case .unit = sema.types.kind(of: sema.types.makeNonNullable(valueType)) {
            true
        } else {
            false
        }
        // Unit has no nullable TypeKind variant, but a safe call returning Unit
        // still carries the null sentinel at runtime. Keep the null guard for
        // Unit values so string interpolation does not invoke Unit.toString()
        // on that sentinel.
        let needsNullGuard = isNullable || isUnit
        if let nameHelper = enumOrdinalToNameCallee(for: valueType, sema: sema, interner: interner) {
            let name = arena.appendTemporary(type: stringType)
            instructions.append(.call(symbol: nameHelper.symbol, callee: nameHelper.callee, arguments: [valueID], result: name, canThrow: false))
            return name
        }
        // A statically class-typed value (data class, ordinary class, or value
        // class) is represented at runtime as a heap pointer or — for a
        // non-nullable value class — its raw unboxed underlying primitive.
        // Neither representation carries enough information for the generic
        // kk_any_to_string tag path below to recover the class's own
        // toString(). Use the shared resolver so data-class synthesis and this
        // string-conversion funnel agree on the selected symbol. When the
        // receiver is open/interface-typed, preserve virtual dispatch so a
        // derived override is selected at runtime.
        if let classToString = resolveClassOwnToStringCallee(for: valueType, sema: sema, interner: interner) {
            let converted = arena.appendTemporary(type: stringType)
            func emitToStringCall(into result: KIRExprID) {
                // A `V?`/erased value-class slot carries the tagged or
                // nominal box, but the member ABI expects the unboxed
                // payload — normalize before the direct call or the impl
                // re-renders its own wrapper (`IC(s=IC(s=…))`, KUU-3902).
                let receiverID = unboxedValueClassReceiverExpr(
                    value: valueID,
                    receiverType: sema.types.makeNonNullable(valueType),
                    types: sema.types,
                    symbols: sema.symbols,
                    interner: interner,
                    arena: arena,
                    into: &instructions
                )
                instructions.append(
                    tryEmitVirtualDispatch(
                        chosenCallee: classToString.symbol,
                        calleeName: classToString.callee,
                        receiverExpr: nil,
                        loweredReceiverID: receiverID,
                        isSuperCall: false,
                        finalArguments: [],
                        result: result,
                        sema: sema,
                        arena: arena,
                        interner: interner
                    ) ?? .call(symbol: classToString.symbol, callee: classToString.callee, arguments: [receiverID], result: result, canThrow: false)
                )
            }
            guard needsNullGuard else {
                emitToStringCall(into: converted)
                return converted
            }
            let nonNullLabel = driver.ctx.makeLoopLabel()
            let endLabel = driver.ctx.makeLoopLabel()
            let nullStr = interner.intern("null")
            let nullStrID = arena.appendExpr(.stringLiteral(nullStr), type: stringType)
            instructions.append(.constValue(result: nullStrID, value: .stringLiteral(nullStr)))
            instructions.append(.jumpIfNotNull(value: valueID, target: nonNullLabel))
            instructions.append(.copy(from: nullStrID, to: converted))
            instructions.append(.jump(endLabel))
            instructions.append(.label(nonNullLabel))
            let innerConverted = arena.appendTemporary(type: stringType)
            emitToStringCall(into: innerConverted)
            instructions.append(.copy(from: innerConverted, to: converted))
            instructions.append(.label(endLabel))
            return converted
        }
        // Long.MIN_VALUE has the same bits as the null sentinel. Preserve a
        // statically non-null Long by boxing it before the generic renderer
        // checks for null; nullable Long values keep their existing sentinel
        // representation and tag.
        let isNonNullLong: Bool = if case .primitive(.long, .nonNull) = sema.types.kind(of: valueType) {
            true
        } else {
            false
        }
        let renderedValue = isNonNullLong ? boxValueForAnySlot(
            valueID,
            sourceType: valueType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner,
            arena: arena,
            resultType: sema.types.anyType,
            requireNonNull: true,
            into: &instructions
        ) : valueID
        let tag = isNonNullLong ? Int64(1) : anyFallbackTag(for: valueType, sema: sema)
        let tagID = arena.appendExpr(.intLiteral(tag), type: intType)
        instructions.append(.constValue(result: tagID, value: .intLiteral(tag)))
        let converted = arena.appendTemporary(type: stringType)
        // Objects may implement a throwing toString. Preserve existing raw
        // primitive/tag/null handling; use a private error channel only at
        // source-generated object conversion, including original IO wrappers.
        let objectConversionCanThrow: Bool
        switch sema.types.kind(of: sema.types.makeNonNullable(valueType)) {
        case .primitive, .stringStruct, .unit: objectConversionCanThrow = false
        default: objectConversionCanThrow = true
        }
        if objectConversionCanThrow {
            let thrown = arena.appendTemporary(type: sema.types.nullableAnyType)
            instructions.append(.call(callee: interner.intern("__kk_any_to_string_throwing"),
                arguments: [renderedValue, tagID], result: converted, canThrow: true, thrownResult: thrown))
            let failure = driver.ctx.makeLoopLabel()
            let continuation = driver.ctx.makeLoopLabel()
            instructions.append(.jumpIfNotNull(value: thrown, target: failure))
            instructions.append(.jump(continuation))
            instructions.append(.label(failure))
            instructions.append(.rethrow(value: thrown))
            instructions.append(.label(continuation))
            return converted
        }
        guard isNullable, tag == 5 || tag == 6 || tag == 7 else {
            instructions.append(.call(
                callee: interner.intern("kk_any_to_string"),
                arguments: [renderedValue, tagID],
                result: converted,
                canThrow: false
            ))
            return converted
        }
        let nonNullLabel = driver.ctx.makeLoopLabel()
        let endLabel = driver.ctx.makeLoopLabel()
        let nullStr = interner.intern("null")
        let nullStrID = arena.appendExpr(.stringLiteral(nullStr), type: stringType)
        instructions.append(.constValue(result: nullStrID, value: .stringLiteral(nullStr)))
        instructions.append(.jumpIfNotNull(value: valueID, target: nonNullLabel))
        instructions.append(.copy(from: nullStrID, to: converted))
        instructions.append(.jump(endLabel))
        instructions.append(.label(nonNullLabel))
        let innerConverted = arena.appendTemporary(type: stringType)
        instructions.append(.call(callee: interner.intern("kk_any_to_string"), arguments: [valueID, tagID], result: innerConverted, canThrow: false))
        instructions.append(.copy(from: innerConverted, to: converted))
        instructions.append(.label(endLabel))
        return converted
    }

    func isFlowReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (classType, _) = resolveClassTypeSymbol(receiverType, sema: sema),
              let flowSymbol = sema.symbols.lookup(fqName: [
                  interner.intern("kotlinx"), interner.intern("coroutines"),
                  interner.intern("flow"), interner.intern("Flow"),
              ])
        else {
            return false
        }
        return classType.classSymbol == flowSymbol
    }

    func isCoroutineContextReceiverType(
        _ receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard let (_, symbol) = resolveClassTypeSymbol(receiverType, sema: sema) else {
            return false
        }
        guard interner.resolve(symbol.name) == "CoroutineContext" else {
            return false
        }
        let kotlinxCoroutinesPkg: [InternedString] = [
            interner.intern("kotlinx"),
            interner.intern("coroutines"),
        ]
        let kotlinCoroutinesPkg: [InternedString] = [
            interner.intern("kotlin"),
            interner.intern("coroutines"),
        ]
        return symbol.fqName.starts(with: kotlinxCoroutinesPkg)
            || symbol.fqName.starts(with: kotlinCoroutinesPkg)
    }
    static let unresolvedCollectionMemberNames: Set<String> = [
        "size", "get", "contains", "containsAll", "containsKey", "containsValue",
        "isEmpty", "first", "last", "indexOf", "lastIndexOf", "indexOfFirst", "indexOfLast",
        "count", "iterator",
        "map", "filter", "filterNot", "mapNotNull", "mapIndexedNotNullTo", "flatMapIndexedTo", "flatMapIndexed", "firstNotNullOf", "firstNotNullOfOrNull", "filterNotNull", "requireNoNulls", "forEach", "flatMap",
        "map", "filter", "filterNot", "mapNotNull", "mapIndexedNotNullTo", "flatMapTo", "firstNotNullOf", "firstNotNullOfOrNull", "filterNotNull", "requireNoNulls", "forEach", "flatMap",
        "any", "none", "all",
        "fold", "foldIndexed", "foldRight", "foldRightIndexed",
        "reduce", "reduceRight", "reduceRightOrNull", "reduceRightIndexed", "reduceRightIndexedOrNull", "reduceIndexed", "reduceIndexedOrNull",
        "scan", "scanIndexed", "runningFold", "runningFoldIndexed",
        "runningReduce", "runningReduceIndexed",
        "groupBy", "groupByTo", "groupingBy", "sortedBy", "find", "findLast", "associateBy", "associateByTo", "associateWith", "associateWithTo", "associate", "associateTo", "zip", "zipWithNext", "unzip",
        "eachCount", "eachCountTo", "aggregate", "aggregateTo",
        "withIndex", "forEachIndexed", "mapIndexed", "mapIndexedNotNull", "filterIndexed", "mapValues", "mapValuesTo", "mapKeys", "mapKeysTo", "filterKeys", "filterValues",
        "getValue", "getOrDefault", "getOrElse", "getOrPut", "getOrNull", "elementAtOrNull", "elementAt", "elementAtOrElse",
        "putAll", "addAll",
        "maxBy", "minBy", "max", "min", "maxByOrNull", "minByOrNull", "maxOfOrNull", "minOfOrNull", "maxOrNull", "minOrNull",
        "plus", "plusElement", "minus", "minusElement",
        "asSequence", "asIterable", "toList", "toSet", "toMap", "toCollection", "toMutableList", "toMutableSet", "toSortedSet", "toTypedArray",
        "toBooleanArray", "toCharArray", "toShortArray", "toDoubleArray", "toFloatArray", "toIntArray", "toLongArray", "toByteArray", "toUByteArray", "toUShortArray", "toUIntArray", "toULongArray",
        "take", "takeWhile", "takeLast", "drop", "reversed", "asReversed", "sorted", "distinct", "flatten", "chunked", "windowed", "collect", "subList",
        "sortedDescending", "sortedByDescending", "sortedWith", "partition",
        "maxWith", "maxWithOrNull", "minWith", "minWithOrNull",
        "maxOf", "minOf",
        "maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull",
        "sort", "sortWith", "sortBy", "sortByDescending",
        "onEach", "onEachIndexed",
        "fill",
        "firstOrNull", "lastOrNull", "singleOrNull",
        "addAll", "removeAll", "retainAll",
        // Mutating members that resolve to receiver-first `__kk_mutable_*`
        // runtime bridges (unresolvedSyntheticMemberCallee). Without the
        // receiver the emitted call shifts every argument left and the
        // bridge reads the element as the collection handle.
        "add", "set", "remove", "removeAt", "clear", "listIterator",
        "removeFirst", "removeFirstOrNull", "removeLast", "removeLastOrNull",
        "plusAssign", "minusAssign",
        "intersect", "union", "subtract",
        "toHashSet",
        "containsAll", "binarySearch", "average",
        "addFirst", "addLast",
        "sum", "sumOf", "sumBy", "sumByDouble",
    ]

}
