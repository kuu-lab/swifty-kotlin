import RuntimeABI

/// Compiler-only interpretation of the explicit RuntimeABI hidden operand
/// role. No new serialized ABI/snapshot field is needed: the C signature
/// already carries the terminal pointeeTypeToken parameter.
struct RuntimeResultTypeArgumentToken: Equatable, Sendable {
    let nominalFQName: [String]
    let typeArgumentCount: Int
    let argumentIndex: Int
    let setterLinkName: String?

    func nominalArguments(
        of type: TypeID, symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) -> [TypeArg]? {
        guard case let .classType(result) = types.kind(of: type),
              let nominal = symbols.lookupNominal(fqName: nominalFQName.map(interner.intern)),
              result.classSymbol == nominal,
              result.args.count == typeArgumentCount,
              result.args.indices.contains(argumentIndex)
        else { return nil }
        return result.args
    }

    func projectedType(
        from resultType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> TypeID? {
        nominalArguments(
            of: resultType, symbols: sema.symbols, types: sema.types, interner: interner
        )?[argumentIndex].projectionComponents.type
    }
}

struct RuntimePointerConversion: Equatable, Sendable {
    enum Operand: String, Sendable {
        case value, handle
    }

    let operand: Operand
    let token: RuntimeResultTypeArgumentToken

    func receiverType(pointer: SymbolID, types: TypeSystem) -> TypeID {
        switch operand {
        case .value: types.longType
        case .handle: types.make(.classType(ClassType(classSymbol: pointer, args: [.star])))
        }
    }

    func resultType(pointer: SymbolID, binder: SymbolID, types: TypeSystem) -> TypeID {
        let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
        return types.make(.classType(ClassType(
            classSymbol: pointer, args: [.invariant(element)], nullability: operand == .value ? .nullable : .nonNull
        )))
    }

    func matches(_ signature: FunctionSignature, pointer: SymbolID, types: TypeSystem) -> Bool {
        guard signature.receiverType == receiverType(pointer: pointer, types: types),
              signature.parameterTypes.isEmpty, signature.classTypeParameterCount == 0,
              signature.typeParameterSymbols.count == 1, signature.reifiedTypeParameterIndices.isEmpty,
              signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
              !signature.isSuspend, !signature.canThrow
        else { return false }
        return signature.returnType == resultType(pointer: pointer, binder: signature.typeParameterSymbols[0], types: types)
    }
}

extension RuntimeABIFunctionSpec {
    private func pointerResultTypeToken(firstOperand: String, setter: String?) -> RuntimeResultTypeArgumentToken? {
        // The explicit terminal ABI role is shared by pointer-producing
        // functions and mutable property getters. The first operand's role
        // distinguishes conversion values from owning variable handles.
        guard !isThrowing, returnType == .intptr, parameters.count == 2,
              parameters[0].name == firstOperand, parameters[0].type == .intptr,
              parameters[1].name == "pointeeTypeToken", parameters[1].type == .intptr
        else { return nil }
        return RuntimeResultTypeArgumentToken(
            nominalFQName: ["kotlinx", "cinterop", "CPointer"],
            typeArgumentCount: 1,
            argumentIndex: 0,
            setterLinkName: setter
        )
    }

    var propertyGetterResultTypeToken: RuntimeResultTypeArgumentToken? {
        // Word-shaped cvar stores are not interchangeable: this setter
        // consumes a pointer handle rather than a scalar payload.
        pointerResultTypeToken(firstOperand: "varHandle", setter: "kk_cvar_cpointer_store")
    }

    var functionResultTypeToken: RuntimePointerConversion? {
        guard let first = parameters.first, let operand = RuntimePointerConversion.Operand(rawValue: first.name),
              let token = pointerResultTypeToken(firstOperand: operand.rawValue, setter: nil)
        else { return nil }
        return RuntimePointerConversion(operand: operand, token: token)
    }
}

/// The ordinary call binding, not a source name or return-context guess,
/// identifies the instantiated pointee of a non-reified linked conversion.
func instantiatedRuntimeCallResultTypeToken(
    target: SymbolID, binding: CallBinding?, sema: SemaModule, interner: StringInterner
) -> TypeID? {
    guard let signature = sema.symbols.functionSignature(for: target),
          let link = sema.symbols.externalLinkNameIfKnown(for: target),
          let descriptor = RuntimeABISpec.byName[link]?.functionResultTypeToken,
          let pointer = sema.symbols.lookupNominal(fqName: descriptor.token.nominalFQName.map(interner.intern)),
          descriptor.matches(signature, pointer: pointer, types: sema.types),
          let binding, binding.chosenCallee == target,
          binding.substitutedTypeArguments.count == 1
    else { return nil }
    return binding.substitutedTypeArguments[0]
}

func requiresRuntimeCallResultTypeToken(target: SymbolID, sema: SemaModule) -> Bool {
    guard let link = sema.symbols.externalLinkNameIfKnown(for: target) else { return false }
    return RuntimeABISpec.byName[link]?.functionResultTypeToken != nil
        && sema.symbols.functionSignature(for: target)?.reifiedTypeParameterIndices.isEmpty == true
}

/// Resolve a property token using the actual result type and the ordinary
/// receiver substitution; shared by direct/safe reads and typed references.
func resolvedRuntimePropertyGetterTypeToken(
    descriptor: RuntimeResultTypeArgumentToken,
    property: SymbolID,
    resultType: TypeID,
    receiverType: TypeID?,
    receiverDeclaration: SymbolID?,
    sema: SemaModule,
    interner: StringInterner
) -> Int64? {
    // Safe-call storage may intentionally be erased to Any? for a property
    // declared as an owner type parameter. Recover its logical result through
    // the ordinary member-property substitution, not the erased ABI slot.
    let projected = descriptor.projectedType(from: resultType, sema: sema, interner: interner) ?? {
        guard let receiverType,
              let owner = sema.symbols.parentSymbol(for: property),
              let declaredType = sema.symbols.propertyType(for: property)
        else { return nil }
        let instantiated = TypeCheckHelpers().resolveMemberPropertyType(
            declaredType, receiverType: receiverType, receiverDeclaration: receiverDeclaration,
            ownerSymbol: owner, sema: sema
        )
        return descriptor.projectedType(from: instantiated, sema: sema, interner: interner)
    }()
    return projected.map {
        RuntimeTypeCheckToken.encode(type: $0, sema: sema, interner: interner)
    }
}

func appendRuntimePropertyGetterResultTypeToken(
    to arguments: inout [KIRExprID],
    linkName: String,
    property: SymbolID,
    resultType: TypeID,
    receiverType: TypeID?,
    receiverDeclaration: SymbolID?,
    usageRange: SourceRange?,
    sema: SemaModule,
    interner: StringInterner,
    arena: KIRArena,
    instructions: inout [KIRInstruction]
) {
    guard let descriptor = RuntimeABISpec.byName[linkName]?.propertyGetterResultTypeToken else {
        return
    }
    let encoded = resolvedRuntimePropertyGetterTypeToken(
        descriptor: descriptor, property: property, resultType: resultType,
        receiverType: receiverType, receiverDeclaration: receiverDeclaration,
        sema: sema, interner: interner
    ) ?? 0
    if encoded & RuntimeTypeCheckToken.baseMask != RuntimeTypeCheckToken.nominalBase,
       let declaration = sema.symbols.symbol(property),
       declaration.declSite != nil,
       !declaration.flags.contains(.synthetic)
    {
        sema.diagnostics.error(
            "KSWIFTK-KIR-PROPERTY-TOKEN",
            "External property getter requires a concrete instantiated result type argument token.",
            range: usageRange
        )
    }
    // Retain the legacy unresolved synthetic token behavior only until its
    // source declaration and erased ABI carrier are migrated. A diagnostic
    // above prevents an unsupported newly authored property from executing.
    let token = arena.appendExpr(.intLiteral(encoded), type: sema.types.intType)
    instructions.append(.constValue(result: token, value: .intLiteral(encoded)))
    arguments.append(token)
}

/// Declared Runtime-backed property reads use the ABI's explicit exception
/// channel, not a hard-coded accessor spelling. Legacy effects without an
/// outThrown slot do not imply an extra argument.
func declaredExternalPropertyGetterCanThrow(
    property: SymbolID,
    linkName: String,
    argumentCount: Int,
    sema: SemaModule
) -> Bool {
    guard sema.symbols.isSourceBackedSymbol(property),
          let spec = RuntimeABISpec.byName[linkName],
          spec.isThrowing,
          spec.parameters.last?.isThrownResult == true
    else { return false }
    return spec.parameters.count == argumentCount + 1
}
func externalGlobalPropertyGetterArguments<C: RangeReplaceableCollection>(
    for property: SymbolID,
    sema: SemaModule,
    arena: KIRArena,
    into instructions: inout C
) -> [KIRExprID] where C.Element == KIRInstruction {
    guard let owner = sema.symbols.parentSymbol(for: property),
          sema.symbols.symbol(owner)?.kind == .object
    else { return [] }
    let ownerType = sema.types.make(.classType(ClassType(
        classSymbol: owner, args: [], nullability: .nonNull
    )))
    let receiver = emitConstant(.symbolRef(owner), type: ownerType, arena: arena, into: &instructions)
    return [receiver]
}

func emitConstant<C: RangeReplaceableCollection>(
    _ value: KIRExprKind,
    type: TypeID?,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let result = arena.appendExpr(value, type: type)
    instructions.append(.constValue(result: result, value: value))
    return result
}

func boxedValueForReferenceSlot<C: RangeReplaceableCollection>(
    _ value: KIRExprID,
    slotType: TypeID,
    sema: SemaModule,
    interner: StringInterner,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let types = sema.types
    if case .primitive = types.kind(of: slotType) {
        return value
    }
    guard let valueType = arena.exprType(value),
          kirIsNonReifiedErasedABIType(slotType, sema: sema)
          || ABILoweringPass().boxingPlan(
              argType: valueType,
              paramType: slotType,
              callee: nil,
              types: types,
              interner: interner,
              boxingCalleeTable: BoxingCalleeTable.forLowering(interner: interner, arena: arena),
              symbols: sema.symbols,
              boxTypeParamBoundary: true
          ) != nil
    else {
        return value
    }
    return boxValueForAnySlot(
        value, sourceType: valueType, types: types, symbols: sema.symbols,
        interner: interner, arena: arena, sema: sema, into: &instructions
    )
}

func valueForPropertySlot<C: RangeReplaceableCollection>(
    _ value: KIRExprID,
    slotType: TypeID,
    sema: SemaModule,
    interner: StringInterner,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let boxed = boxedValueForReferenceSlot(
        value, slotType: slotType, sema: sema, interner: interner, arena: arena, into: &instructions
    )
    return normalizedValueForNullablePrimitiveSlot(
        boxed, slotType: slotType, types: sema.types, arena: arena, into: &instructions
    )
}

@discardableResult
func emitNonThrowingCall<C: RangeReplaceableCollection>(
    callee: InternedString,
    arg: KIRExprID,
    resultType: TypeID?,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let result = arena.appendTemporary(type: resultType)
    emitNonThrowingCall(
        callee: callee,
        arg: arg,
        result: result,
        into: &instructions
    )
    return result
}

func boxValueForAnySlot<C: RangeReplaceableCollection>(
    _ value: KIRExprID,
    sourceType: TypeID,
    types: TypeSystem,
    symbols: SymbolTable?,
    interner: StringInterner,
    arena: KIRArena,
    resultType: TypeID? = nil,
    requireNonNull: Bool = false,
    boxingCalleeTable: BoxingCalleeTable? = nil,
    sema: SemaModule? = nil,
    cache: KIRNominalDispatchCache? = nil,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let rawKind = types.kind(of: sourceType)
    if let symbols,
       let vcSymbol = nullableUnderlyingValueClassSymbol(of: rawKind, types: types, symbols: symbols)
           ?? referenceBackedValueClassSymbol(of: rawKind, types: types, symbols: symbols)
    {
        let effectiveResultType = resultType ?? types.anyType
        let boxedResult = arena.appendTemporary(type: effectiveResultType)
        emitValueClassBoxCall(
            value: value, classSymbol: vcSymbol, result: boxedResult, types: types, symbols: symbols,
            interner: interner, arena: arena, into: &instructions
        )
        return boxedResult
    }
    let resolvedKind = resolveValueClassKind(rawKind, types: types, symbols: symbols)
    let table = boxingCalleeTable ?? BoxingCalleeTable.forLowering(interner: interner, arena: arena)
    guard let boxPlan = table.boxingPlan(for: resolvedKind, requireNonNull: requireNonNull) else {
        return value
    }
    let effectiveResultType = resultType ?? types.anyType
    let boxedResult = arena.appendTemporary(type: effectiveResultType)
    emitBoxCallWithValueClassTag(
        boxPlan: boxPlan,
        value: value,
        rawSourceKind: rawKind,
        result: boxedResult,
        resultType: effectiveResultType,
        types: types,
        symbols: symbols,
        interner: interner,
        arena: arena,
        sema: sema,
        cache: cache,
        into: &instructions
    )
    return boxedResult
}

/// A store into a `P?`-typed slot (nullable primitive class field, captured
/// variable cell, or backing-field global) must leave the slot
/// box-or-sentinel: a raw `Long`/`ULong`/`Double`/`Float` scalar whose bits
/// collide with `runtimeNullSentinelInt` would read as `null` to every null
/// check (KUU-854), and `===` on `P?` operands is JVM reference equality on
/// the boxed value, which requires every nullable primitive slot — not just
/// sentinel-colliding ones — to hold the box (KUU-1385). Emitting a `.copy`
/// through a `slotType`-typed temporary lets ABILoweringPass pick the
/// always-boxing `kk_box_*` callee for a non-null source while passing
/// existing box/sentinel content through verbatim.
func normalizedValueForNullablePrimitiveSlot<C: RangeReplaceableCollection>(
    _ value: KIRExprID,
    slotType: TypeID,
    types: TypeSystem,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    guard case let .primitive(_, nullability) = types.kind(of: slotType),
          nullability != .nonNull
    else {
        return value
    }
    let slot = arena.appendTemporary(type: slotType)
    instructions.append(.copy(from: value, to: slot))
    return slot
}

func emitNonThrowingCall<C: RangeReplaceableCollection>(
    callee: InternedString,
    arg: KIRExprID,
    result: KIRExprID,
    symbol: SymbolID? = nil,
    into instructions: inout C
) where C.Element == KIRInstruction {
    instructions.append(.call(symbol: symbol, callee: callee, arguments: [arg], result: result, canThrow: false))
}

func emitThrowingCall<C: RangeReplaceableCollection>(
    callee: InternedString,
    arg: KIRExprID,
    result: KIRExprID,
    into instructions: inout C
) where C.Element == KIRInstruction {
    instructions.append(.call(callee: callee, arguments: [arg], result: result, canThrow: true))
}

func resolveDestructuringComponentCallee(
    componentName: InternedString,
    receiverType: TypeID,
    semaChosen: SymbolID? = nil,
    sema: SemaModule,
    interner: StringInterner
) -> (symbol: SymbolID?, callee: InternedString, candidate: SymbolID?) {
    // Sema's choice wins: it also covers operator extensions (e.g. a user
    // `operator fun C.component1()`), which the member-only lookup misses.
    let chosen = semaChosen ?? TypeCheckHelpers().collectMemberFunctionCandidates(
        named: componentName,
        receiverType: receiverType,
        sema: sema,
        interner: interner
    ).first
    guard let chosen else {
        return (nil, componentName, nil)
    }
    let symbol = sema.symbols.isSourceBackedSymbol(chosen) ? chosen : nil
    if let linkName = sema.symbols.externalLinkName(for: chosen), !linkName.isEmpty {
        return (symbol, interner.intern(linkName), chosen)
    }
    return (symbol, componentName, chosen)
}

extension CallLowerer {
    func emitDestructuringComponentCall(
        candidate: SymbolID?,
        symbol: SymbolID?,
        callee: InternedString,
        receiverExpr: ExprID?,
        receiverID: KIRExprID,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        var arguments: [KIRExprID] = []
        var dispatchReceiverID = receiverID
        let isLocalFunction = candidate.flatMap { sema.symbols.symbol($0)?.flags.contains(.localFunction) } == true
        let isMemberExtension = candidate.map { sema.symbols.memberExtensionOwnerSymbol(for: $0) != nil } == true

        if isLocalFunction, let candidate {
            arguments = driver.lambdaLowerer.localFunctionCaptureValues(
                for: candidate, missingCaptureKind: "local component function", sema: sema,
                arena: arena, interner: interner, instructions: &instructions
            )
        }

        if isMemberExtension, let candidate {
            guard let memberExtensionDispatchReceiver = memberExtensionDispatchReceiver(
                for: candidate,
                callExprID: nil,
                sema: sema,
                arena: arena,
                interner: interner,
                instructions: &instructions
            ) else {
                assertionFailure("BuildKIRPhase: member-extension component call has no dispatch receiver")
                return
            }
            dispatchReceiverID = memberExtensionDispatchReceiver
            arguments.append(memberExtensionDispatchReceiver)
        }
        arguments.append(receiverID)

        if !isLocalFunction, let virtualInstruction = tryEmitVirtualDispatch(
            chosenCallee: candidate,
            calleeName: callee,
            receiverExpr: isMemberExtension ? nil : receiverExpr,
            loweredReceiverID: dispatchReceiverID,
            isSuperCall: false,
            finalArguments: arguments,
            result: result,
            sema: sema,
            arena: arena,
            interner: interner
        ) {
            instructions.append(virtualInstruction)
            return
        }
        instructions.append(.call(symbol: symbol, callee: callee, arguments: arguments, result: result, canThrow: false))
    }
}

func unboxIfEnumTyped<C: RangeReplaceableCollection>(
    _ exprID: KIRExprID,
    staticType: TypeID?,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    guard let staticType,
          case let .classType(classType) = sema.types.kind(of: staticType),
          let sym = sema.symbols.symbol(classType.classSymbol),
          sym.kind == .enumClass
    else {
        return exprID
    }
    return unboxEnumOperandForEquality(
        exprID, sema: sema, arena: arena, interner: interner, into: &instructions
    )
}

func enumEqualityOperandClassSymbol(_ staticType: TypeID?, sema: SemaModule) -> SymbolID? {
    guard let staticType,
          case let .classType(classType) = sema.types.kind(of: sema.types.makeNonNullable(staticType)),
          sema.symbols.symbol(classType.classSymbol)?.kind == .enumClass
    else {
        return nil
    }
    return classType.classSymbol
}

func unboxEnumOperandForEquality<C: RangeReplaceableCollection>(
    _ exprID: KIRExprID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let intType = sema.types.make(.primitive(.int, .nonNull))
    return emitNonThrowingCall(
        callee: ABILoweringPass.primitiveUnboxingCallee(for: .int, interner: interner),
        arg: exprID,
        resultType: intType,
        arena: arena,
        into: &instructions
    )
}

func boxEnumOperandForEquality<C: RangeReplaceableCollection>(
    _ exprID: KIRExprID,
    staticType: TypeID?,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    guard let staticType,
          case let .classType(classType) = sema.types.kind(of: staticType),
          classType.nullability == .nonNull
    else {
        return exprID
    }
    let boxed = arena.appendTemporary(type: sema.types.anyType)
    emitBoxCallWithValueClassTag(
        boxPlan: BoxingPlan(ABILoweringPass.primitiveBoxingCallee(for: .int, interner: interner)),
        value: exprID,
        rawSourceKind: sema.types.kind(of: staticType),
        result: boxed,
        resultType: sema.types.anyType,
        types: sema.types,
        symbols: sema.symbols,
        interner: interner,
        arena: arena,
        sema: sema,
        into: &instructions
    )
    return boxed
}

func normalizeEnumEqualityOperands<C: RangeReplaceableCollection>(
    lhsID: KIRExprID,
    lhsType: TypeID?,
    rhsID: KIRExprID,
    rhsType: TypeID?,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    into instructions: inout C
) -> (lhs: KIRExprID, rhs: KIRExprID) where C.Element == KIRInstruction {
    let lhsEnumSymbol = enumEqualityOperandClassSymbol(lhsType, sema: sema)
    let rhsEnumSymbol = enumEqualityOperandClassSymbol(rhsType, sema: sema)
    if let lhsEnumSymbol, lhsEnumSymbol == rhsEnumSymbol {
        let ordinalLhs = unboxEnumOperandForEquality(
            lhsID, sema: sema, arena: arena, interner: interner, into: &instructions
        )
        let ordinalRhs = unboxEnumOperandForEquality(
            rhsID, sema: sema, arena: arena, interner: interner, into: &instructions
        )
        return (ordinalLhs, ordinalRhs)
    }
    let effectiveLhsID = lhsEnumSymbol != nil
        ? boxEnumOperandForEquality(
            lhsID, staticType: lhsType, sema: sema, arena: arena,
            interner: interner, into: &instructions
        )
        : lhsID
    let effectiveRhsID = rhsEnumSymbol != nil
        ? boxEnumOperandForEquality(
            rhsID, staticType: rhsType, sema: sema, arena: arena,
            interner: interner, into: &instructions
        )
        : rhsID
    return (effectiveLhsID, effectiveRhsID)
}

func nullableUnderlyingValueClassSymbol(
    of kind: TypeKind?,
    types: TypeSystem,
    symbols: SymbolTable?
) -> SymbolID? {
    guard case let .classType(classType) = kind,
          classType.nullability == .nonNull,
          let symbols,
          let sym = symbols.symbol(classType.classSymbol),
          sym.flags.contains(.valueType),
          let declaredUnderlyingType = symbols.effectiveValueClassUnderlyingType(for: classType.classSymbol)
    else { return nil }
    let underlyingType = types.substituteNominalTypeParameters(
        in: declaredUnderlyingType,
        owner: classType.classSymbol,
        ownerArgs: classType.args
    )
    var visited: Set<SymbolID> = [classType.classSymbol]
    return valueClassReprCanBeNull(underlyingType, types: types, symbols: symbols, visited: &visited)
        ? classType.classSymbol
        : nil
}

private func valueClassReprCanBeNull(
    _ type: TypeID,
    types: TypeSystem,
    symbols: SymbolTable,
    visited: inout Set<SymbolID>
) -> Bool {
    switch types.kind(of: type) {
    case .typeParam:
        return true
    case let .classType(classType) where classType.nullability == .nonNull:
        guard let sym = symbols.symbol(classType.classSymbol),
              sym.flags.contains(.valueType),
              visited.insert(classType.classSymbol).inserted,
              let declaredInner = symbols.effectiveValueClassUnderlyingType(for: classType.classSymbol)
        else { return false }
        let inner = types.substituteNominalTypeParameters(
            in: declaredInner,
            owner: classType.classSymbol,
            ownerArgs: classType.args
        )
        return valueClassReprCanBeNull(inner, types: types, symbols: symbols, visited: &visited)
    default:
        return types.nullability(of: type) != .nonNull
    }
}

func valueClassBoxTargetIsBoxed(_ kind: TypeKind, symbols: SymbolTable?) -> Bool {
    switch kind {
    case .any, .typeParam:
        return true
    case let .classType(classType):
        if classType.nullability != .nonNull { return true }
        return symbols?.symbol(classType.classSymbol)?.flags.contains(.valueType) != true
    default:
        return false
    }
}

func valueClassUnboxSourceIsBoxed(_ kind: TypeKind, targetClassSymbol: SymbolID) -> Bool {
    switch kind {
    case .any, .typeParam:
        return true
    case let .classType(classType):
        return classType.nullability != .nonNull
            || classType.classSymbol != targetClassSymbol
    default:
        return false
    }
}

/// True when a `.nullAssert`/`!!` operand's static type is non-null AND its
/// runtime slot cannot encode a null value at all — a raw non-null
/// primitive, or the flat payload of a value class kept unboxed.
/// `kk_op_notnull` probes the slot for the null-sentinel bit pattern, but
/// for these operands that pattern is always a legitimate value —
/// `Long.MIN_VALUE`, `ULong`'s `2^63`, `-0.0`, or `V(null)` for a nullable
/// underlying type — never a null reference, so the probe can only fire
/// spuriously and lowering must skip it (KUU-3899). Reference-typed,
/// nullable, platform, and erased slots keep the probe: there the sentinel
/// still means a genuine null (or an illegible platform value, which JVM's
/// `Intrinsics.checkNotNull` reports the same way).
public func nullAssertProbeCannotBeNull(
    _ kind: TypeKind?,
    types: TypeSystem,
    symbols: SymbolTable?
) -> Bool {
    switch kind {
    case .primitive(_, .nonNull):
        return true
    default:
        return isNonNullUnboxedValueClassOperand(kind, symbols: symbols)
    }
}

func isNonNullUnboxedValueClassOperand(
    _ kind: TypeKind?,
    symbols: SymbolTable?
) -> Bool {
    guard case let .classType(classType) = kind,
          classType.nullability == .nonNull,
          let symbols,
          symbols.symbol(classType.classSymbol)?.flags.contains(.valueType) == true
    else { return false }
    return symbols.effectiveValueClassUnderlyingType(for: classType.classSymbol) != nil
}

func emitValueClassBoxCall<C: RangeReplaceableCollection>(
    value: KIRExprID, classSymbol: SymbolID, result: KIRExprID,
    types: TypeSystem, symbols: SymbolTable, interner: StringInterner,
    arena: KIRArena, into instructions: inout C
) where C.Element == KIRInstruction {
    emitValueClassConversionCall(
        "kk_value_class_box", value: value, classSymbol: classSymbol, result: result,
        types: types, symbols: symbols, interner: interner, arena: arena, into: &instructions
    )
}

func emitValueClassUnboxCall<C: RangeReplaceableCollection>(
    value: KIRExprID, classSymbol: SymbolID, result: KIRExprID,
    types: TypeSystem, symbols: SymbolTable, interner: StringInterner,
    arena: KIRArena, into instructions: inout C
) where C.Element == KIRInstruction {
    emitValueClassConversionCall(
        "kk_value_class_unbox", value: value, classSymbol: classSymbol, result: result,
        types: types, symbols: symbols, interner: interner, arena: arena, into: &instructions
    )
}

private func emitValueClassConversionCall<C: RangeReplaceableCollection>(
    _ callee: String, value: KIRExprID, classSymbol: SymbolID, result: KIRExprID,
    types: TypeSystem, symbols: SymbolTable, interner: StringInterner,
    arena: KIRArena, into instructions: inout C
) where C.Element == KIRInstruction {
    let classID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: classSymbol, symbols: symbols, interner: interner
    )
    let intType = types.make(.primitive(.int, .nonNull))
    let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)
    instructions.append(.call(callee: interner.intern(callee), arguments: [value, classIDExpr], result: result, canThrow: false))
}

func unboxedValueClassReceiverExpr<C: RangeReplaceableCollection>(
    value: KIRExprID,
    receiverType: TypeID,
    types: TypeSystem,
    symbols: SymbolTable,
    interner: StringInterner,
    arena: KIRArena,
    into instructions: inout C
) -> KIRExprID where C.Element == KIRInstruction {
    let rawReceiverKind = types.kind(of: receiverType)
    guard case let .classType(receiverClass) = rawReceiverKind,
          receiverClass.nullability == .nonNull,
          symbols.symbol(receiverClass.classSymbol)?.flags.contains(.valueType) == true
    else {
        return value
    }
    if let valueClassSymbol = nullableUnderlyingValueClassSymbol(
        of: rawReceiverKind, types: types, symbols: symbols
    ) ?? referenceBackedValueClassSymbol(
        of: rawReceiverKind, types: types, symbols: symbols
    ) {
        // A value already statically typed as the non-null `V` carries the
        // raw payload representation — which *is* what member bodies consume
        // — even when the payload is itself a nominal box of the same class
        // (`VC(VC(5))` stores a boxed inner `VC` as `v`). Unboxing here would
        // strip that legitimate inner wrapper (KUU-4086). Only `V?`, erased
        // (`Any`/type-parameter), or foreign reference slots carry the outer
        // nominal box that `kk_value_class_unbox` removes.
        if let valueType = arena.exprType(value),
           case let .classType(valueClass) = types.kind(of: valueType),
           valueClass.nullability == .nonNull,
           valueClass.classSymbol == receiverClass.classSymbol
        {
            return value
        }
        let unboxedReceiver = arena.appendTemporary(type: receiverType)
        emitValueClassUnboxCall(
            value: value,
            classSymbol: valueClassSymbol,
            result: unboxedReceiver,
            types: types,
            symbols: symbols,
            interner: interner,
            arena: arena,
            into: &instructions
        )
        if let declaredUnderlyingType = symbols.effectiveValueClassUnderlyingType(for: valueClassSymbol) {
            let underlyingType = types.substituteNominalTypeParameters(
                in: declaredUnderlyingType,
                owner: valueClassSymbol,
                ownerArgs: receiverClass.args
            )
            if let primitiveUpperBound = resolvePrimitiveValueUpperBound(
                of: underlyingType,
                types: types,
                symbols: symbols
            ), case .primitive(_, .nonNull) = types.kind(of: primitiveUpperBound),
               let unboxCallee = BoxingCalleeTable(interner: interner).unboxCallee(
                   for: primitiveUpperBound,
                   types: types,
                   requireNonNull: true,
                   preferStaticPrimitive: true
               )
            {
                let primitiveReceiver = arena.appendTemporary(type: primitiveUpperBound)
                instructions.append(.call(
                    callee: unboxCallee,
                    arguments: [unboxedReceiver],
                    result: primitiveReceiver,
                    canThrow: false
                ))
                return primitiveReceiver
            }
        }
        return unboxedReceiver
    }
    let resolvedReceiverKind = resolveValueClassKind(rawReceiverKind, types: types, symbols: symbols)
    if case .primitive = resolvedReceiverKind,
       let unboxCallee = BoxingCalleeTable(interner: interner).unboxCallee(
           for: resolvedReceiverKind,
           requireNonNull: true
       )
    {
        let unboxedReceiver = arena.appendTemporary(type: types.make(resolvedReceiverKind))
        instructions.append(.call(
            callee: unboxCallee,
            arguments: [value],
            result: unboxedReceiver,
            canThrow: false
        ))
        return unboxedReceiver
    }
    return value
}

/// Value classes are unboxed to their underlying primitive everywhere
/// (ValueClassUnboxingPass) except at reference-type boundaries, where every
/// boxing-callee lookup in ABILoweringPass and CollectionLiteralLoweringPass
/// resolves a value class to its underlying primitive kind first (so it can
/// reuse the ordinary `kk_box_*` callee). Without the extra tag, the
/// resulting box is indistinguishable from a plain boxed primitive, so
/// `is`/`as`/`KClass.isInstance` against the value class name would
/// incorrectly fail — and against the underlying primitive name would
/// incorrectly succeed. `rawSourceKind` must be the *unresolved* kind (i.e.
/// computed before resolving a value class to its underlying primitive) so
/// the value class identity is still visible.
///
/// Nullable-underlying value classes are different again (KUU-3115): the
/// primitive box path cannot keep a null payload apart from a null wrapper,
/// so they box through `kk_value_class_box` instead of `kk_box_*` + tag.
func emitBoxCallWithValueClassTag<C: RangeReplaceableCollection>(
    boxPlan: BoxingPlan,
    value: KIRExprID,
    rawSourceKind: TypeKind,
    result: KIRExprID,
    resultType: TypeID?,
    types: TypeSystem,
    symbols: SymbolTable?,
    interner: StringInterner,
    arena: KIRArena,
    sema: SemaModule? = nil,
    cache: KIRNominalDispatchCache? = nil,
    into instructions: inout C
) where C.Element == KIRInstruction {
    func emitPlainBoxCall() {
        instructions.append(.call(callee: boxPlan.callee, arguments: [value], result: result, canThrow: false))
    }
    guard case let .classType(classType) = rawSourceKind,
          classType.nullability == .nonNull,
          let symbols,
          let sym = symbols.symbol(classType.classSymbol)
    else {
        emitPlainBoxCall()
        return
    }
    // `.synthetic` enum classes (e.g. Platform.OsFamily, RegexOption — see
    // ensureSyntheticPlatformEnumClass / rewriteSyntheticEnumEntryRefs) are
    // header-only symbols with no source declSite: they never get a
    // `.nominalType` KIR declaration, so DataEnumSealedSynthesisPass never
    // synthesizes their `$enumOrdinalToName$<encodedFqName>` helper. Fall back to a
    // plain (untagged) box for these — same as before this function grew
    // enum awareness — rather than emitting a call to a helper that will
    // never exist.
    let enumHasOrdinalNameHelper = enumBoxingHasOrdinalNameHelper(
        sym, symbols: symbols, interner: interner
    )
    if enumHasOrdinalNameHelper {
        emitEnumOrdinalBoxCall(
            ordinal: value,
            classSymbol: classType.classSymbol,
            result: result,
            types: types,
            symbols: symbols,
            interner: interner,
            arena: arena,
            sema: sema,
            cache: cache,
            into: &instructions
        )
        return
    }
    guard sym.flags.contains(.valueType) else {
        emitPlainBoxCall()
        return
    }
    if case let .nonNullLong(isUnsigned, isStatic) = boxPlan.valueClassStorage {
        let classID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: classType.classSymbol, symbols: symbols, interner: interner
        )
        guard classID != 0 else {
            emitPlainBoxCall()
            return
        }
        let intType = types.make(.primitive(.int, .nonNull))
        let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)
        let isUnsignedExpr = emitConstant(.intLiteral(isUnsigned ? 1 : 0), type: intType, arena: arena, into: &instructions)
        let isStaticExpr = emitConstant(.intLiteral(isStatic ? 1 : 0), type: intType, arena: arena, into: &instructions)
        instructions.append(.call(
            callee: interner.intern("kk_value_class_box_primitive"),
            arguments: [value, classIDExpr, isUnsignedExpr, isStaticExpr],
            result: result,
            canThrow: false
        ))
        return
    }
    // A nullable payload needs a nominal wrapper to distinguish `V(null)`
    // from null. A reference payload also needs a wrapper rather than tagging
    // the original object, which may be shared outside the value class.
    if boxPlan.valueClassStorage == .nominal
        || nullableUnderlyingValueClassSymbol(of: rawSourceKind, types: types, symbols: symbols) != nil
    {
        emitValueClassBoxCall(
            value: value, classSymbol: classType.classSymbol, result: result, types: types, symbols: symbols,
            interner: interner, arena: arena, into: &instructions
        )
        return
    }
    let classID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: classType.classSymbol, symbols: symbols, interner: interner
    )
    guard classID != 0 else {
        emitPlainBoxCall()
        return
    }
    let boxedTemp = arena.appendTemporary(type: resultType)
    instructions.append(.call(callee: boxPlan.callee, arguments: [value], result: boxedTemp, canThrow: false))
    let intType = types.make(.primitive(.int, .nonNull))
    let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)
    let tagCallee = interner.intern("kk_tag_value_class_box")
    instructions.append(.call(callee: tagCallee, arguments: [boxedTemp, classIDExpr], result: result, canThrow: false))
}

func enumOrdinalNameHelperSymbol(
    for owner: SemanticSymbol,
    name: InternedString,
    symbols: SymbolTable
) -> SymbolID? {
    symbols.lookupAll(fqName: owner.fqName + [name]).first { id in
        symbols.symbol(id).map { $0.kind == .function } ?? false
    }
}

func enumBoxingHasOrdinalNameHelper(
    _ sym: SemanticSymbol,
    symbols: SymbolTable,
    interner: StringInterner
) -> Bool {
    guard sym.kind == .enumClass else { return false }
    guard sym.flags.contains(.synthetic) else { return true }
    let probeName = NameMangler.enumOrdinalToNameHelperName(for: sym, interner: interner)
    return enumOrdinalNameHelperSymbol(for: sym, name: probeName, symbols: symbols) != nil
}

func emitEnumOrdinalBoxCall<C: RangeReplaceableCollection>(
    ordinal: KIRExprID,
    classSymbol: SymbolID,
    result: KIRExprID,
    types: TypeSystem,
    symbols: SymbolTable,
    interner: StringInterner,
    arena: KIRArena,
    sema: SemaModule? = nil,
    cache: KIRNominalDispatchCache? = nil,
    into instructions: inout C
) where C.Element == KIRInstruction {
    guard let classSym = symbols.symbol(classSymbol),
          classSym.kind == .enumClass
    else {
        preconditionFailure("emitEnumOrdinalBoxCall requires an enum class symbol")
    }
    if classSym.flags.contains(.synthetic) {
        // Header-only synthetic enums never get a `$enumOrdinalToName$`
        // helper; `.kklib`-imported enums are synthetic-flagged but carry
        // theirs in the artifact, so only those with a resolvable helper
        // may proceed (KUU-1364).
        let probeName = NameMangler.enumOrdinalToNameHelperName(for: classSym, interner: interner)
        let helperExists = enumOrdinalNameHelperSymbol(for: classSym, name: probeName, symbols: symbols) != nil
        precondition(helperExists,
                     "emitEnumOrdinalBoxCall requires a non-synthetic enum class symbol or an imported enum with a serialized helper")
    }

    // Casts can retain a tagged box while exposing a concrete enum type.
    // Normalize both raw and boxed inputs before reading or storing the
    // ordinal, so a reboxed enum cannot contain another handle as its value.
    let intType = types.make(.primitive(.int, .nonNull))
    let normalizedOrdinal = arena.appendTemporary(type: intType)
    instructions.append(.call(callee: interner.intern("kk_unbox_int"), arguments: [ordinal], result: normalizedOrdinal, canThrow: false))

    let nameHelperCallee = NameMangler.enumOrdinalToNameHelperName(for: classSym, interner: interner)
    let helperSymbol = enumOrdinalNameHelperSymbol(for: classSym, name: nameHelperCallee, symbols: symbols)
    if classSym.declSite != nil,
       classSym.flags.intersection([.synthetic, .importedLibrary, .expectDeclaration]).isEmpty
    {
        arena.recordEnumOrdinalNameHelperDemand(classSymbol)
    }
    let nameResult = arena.appendTemporary(type: types.stringType)
    instructions.append(.call(symbol: helperSymbol, callee: nameHelperCallee, arguments: [normalizedOrdinal], result: nameResult, canThrow: false))

    let classID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: classSymbol, symbols: symbols, interner: interner
    )
    let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)

    instructions.append(.call(
        callee: interner.intern("kk_enum_box_ordinal"),
        arguments: [normalizedOrdinal, nameResult, classIDExpr],
        result: result, canThrow: false
    ))

    if let sema {
        appendEnumAnyToStringRegistration(
            classSymbol: classSym, sema: sema,
            arena: arena, interner: interner, into: &instructions
        )
    }

    // BUG-B: an enum value crossing into an interface-typed slot (e.g. `val
    // nm: Named = Dir.S`) is boxed here the same way it is for Any-erasure,
    // but a dynamic itable dispatch through that interface reference
    // (`nm.label`, or a bound `Named::label` reference) resolves its itable
    // slot per-*object* via `kk_object_register_itable_iface` -- the
    // registration every other heap object gets from its own `<init>`
    // (`appendObjectItableMethodRegistrations`). Enum entries never run a
    // constructor that could register it, so register it here instead, once
    // per box, using the enum class's statically known itable slot layout.
    appendEnumBoxItableRegistrations(
        boxedValue: result,
        classSymbol: classSymbol,
        types: types,
        symbols: symbols,
        interner: interner,
        arena: arena,
        sema: sema,
        cache: cache,
        into: &instructions
    )
}

func appendEnumAnyToStringRegistration<C: RangeReplaceableCollection>(
    classSymbol: SemanticSymbol,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    into instructions: inout C
) where C.Element == KIRInstruction {
    guard !classSymbol.flags.contains(.importedLibrary),
          let override = enumToStringOverrideHelper(for: classSymbol, symbols: sema.symbols, interner: interner),
          let bridge = anyToStringBridgeSymbolForImplementation(
              override.symbol, arena: arena, sema: sema, interner: interner
          )
    else { return }
    let intType = sema.types.intType
    let bridgeExpr = emitConstant(.symbolRef(bridge), type: intType, arena: arena, into: &instructions)
    let classID = RuntimeTypeCheckToken.stableNominalTypeID(
        symbol: classSymbol.id, symbols: sema.symbols, interner: interner
    )
    let classIDExpr = emitConstant(.intLiteral(classID), type: intType, arena: arena, into: &instructions)
    let registerResult = arena.appendTemporary(type: intType)
    instructions.append(.call(
        callee: interner.intern("kk_value_class_register_any_to_string"),
        arguments: [classIDExpr, bridgeExpr], result: registerResult,
        canThrow: false
    ))
}

private func appendEnumBoxItableRegistrations<C: RangeReplaceableCollection>(
    boxedValue: KIRExprID,
    classSymbol: SymbolID,
    types: TypeSystem,
    symbols: SymbolTable,
    interner: StringInterner,
    arena: KIRArena,
    sema: SemaModule?,
    cache: KIRNominalDispatchCache?,
    into instructions: inout C
) where C.Element == KIRInstruction {
    guard let objectLayout = symbols.nominalLayout(for: classSymbol) else {
        return
    }
    var pending = symbols.directSupertypes(for: classSymbol)
    var visited: Set<SymbolID> = []
    var interfaceSupertypes: [SymbolID] = []
    while let current = pending.popLast() {
        guard visited.insert(current).inserted else { continue }
        if symbols.symbol(current)?.kind == .interface {
            interfaceSupertypes.append(current)
        }
        pending.append(contentsOf: symbols.directSupertypes(for: current))
    }
    guard !interfaceSupertypes.isEmpty else { return }

    let intType = types.make(.primitive(.int, .nonNull))
    interfaceSupertypes.sort(by: { $0.rawValue < $1.rawValue })
    for interfaceSymbol in interfaceSupertypes {
        guard let ifaceSlot = objectLayout.itableSlots[interfaceSymbol] else { continue }
        let interfaceTypeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: interfaceSymbol, symbols: symbols, interner: interner
        )
        let interfaceTypeExpr = emitConstant(.intLiteral(interfaceTypeID), type: intType, arena: arena, into: &instructions)
        let ifaceSlotExpr = emitConstant(.intLiteral(Int64(ifaceSlot)), type: intType, arena: arena, into: &instructions)
        let registerResult = arena.appendTemporary(type: intType)
        instructions.append(.call(
            callee: interner.intern("kk_object_register_itable_iface"),
            arguments: [boxedValue, interfaceTypeExpr, ifaceSlotExpr],
            result: registerResult,
            canThrow: false
        ))
    }

    // The interface->slot mapping above only tells the runtime where an
    // interface's slots live; each member still needs a function pointer
    // registered at its slot -- what `appendObjectItableMethodRegistrations`
    // does from every other class's `<init>`, which this box never runs.
    // Both methods and property getters need the full `SemaModule` (nominal
    // layouts, member lookup), which not every caller of this boxing helper
    // has threaded through yet; skip them there rather than widen every call
    // site's signature.
    if let sema {
        appendEnumBoxItableMethodRegistrations(
            boxedValue: boxedValue,
            classSymbol: classSymbol,
            interfaceSymbols: interfaceSupertypes,
            objectLayout: objectLayout,
            sema: sema,
            cache: cache ?? KIRNominalDispatchCache(),
            interner: interner,
            arena: arena,
            into: &instructions
        )
        appendObjectItablePropertyGetterRegistrations(
            objectValue: boxedValue,
            nominalSymbol: classSymbol,
            sema: sema,
            cache: cache ?? KIRNominalDispatchCache(),
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
        appendObjectItablePropertySetterRegistrations(
            objectValue: boxedValue,
            nominalSymbol: classSymbol,
            sema: sema,
            cache: cache ?? KIRNominalDispatchCache(),
            arena: arena,
            interner: interner,
            instructions: &instructions
        )
    }
}

private func appendEnumBoxItableMethodRegistrations<C: RangeReplaceableCollection>(
    boxedValue: KIRExprID,
    classSymbol: SymbolID,
    interfaceSymbols: [SymbolID],
    objectLayout: NominalLayout,
    sema: SemaModule,
    cache: KIRNominalDispatchCache,
    interner: StringInterner,
    arena: KIRArena,
    into instructions: inout C
) where C.Element == KIRInstruction {
    guard let classInfo = sema.symbols.symbol(classSymbol) else { return }

    func entryDispatchHelper(for baseSymbol: SymbolID) -> SymbolID? {
        guard let baseInfo = sema.symbols.symbol(baseSymbol) else { return nil }
        let helperName = NameMangler.enumEntryDispatchHelperName(for: baseInfo, interner: interner)
        return kirLookupEnumEntryDispatchHelper(
            for: baseSymbol, in: classSymbol, ownerFQName: classInfo.fqName,
            helperName: helperName, symbols: sema.symbols
        )
    }

    let intType = sema.types.intType
    let registerCallee = interner.intern("kk_object_register_itable_method")
    for interfaceSymbol in interfaceSymbols {
        guard let ifaceSlot = objectLayout.itableSlots[interfaceSymbol],
              let interfaceLayout = sema.symbols.nominalLayout(for: interfaceSymbol)
        else {
            continue
        }
        let entries = kirItableMethodEntries(
            for: interfaceSymbol, interfaceLayout: interfaceLayout, sema: sema, interner: interner
        )
        guard !entries.isEmpty else { continue }
        let ifaceSlotExpr = emitConstant(.intLiteral(Int64(ifaceSlot)), type: intType, arena: arena, into: &instructions)

        for (methodSymbol, methodSlot) in entries {
            let implementation = cache.itableImplementation(
                for: methodSymbol, in: classSymbol, sema: sema, interner: interner
            )
            let target = entryDispatchHelper(for: methodSymbol)
                ?? entryDispatchHelper(for: implementation)
                ?? implementation
            let registered: SymbolID
            if sema.symbols.parentSymbol(for: target) == classSymbol {
                guard let implementationSignature = sema.symbols.functionSignature(for: target) else {
                    continue
                }
                registered = itableBridgeSymbolForMethod(
                    interfaceMethod: methodSymbol,
                    implementation: target,
                    nominalSymbol: classSymbol,
                    implementationSignature: implementationSignature,
                    arena: arena,
                    sema: sema,
                    interner: interner
                )
            } else if target == methodSymbol,
                      sema.symbols.parentSymbol(for: target) == interfaceSymbol,
                      let targetInfo = sema.symbols.symbol(target),
                      !targetInfo.flags.contains(.abstractType),
                      // Imported members all carry `.synthetic`, so use the
                      // stub predicate (imported stdlib + empty link name) —
                      // a `kk_fn_*` interface default is a real body and must
                      // register (KUU-3258).
                      !sema.symbols.isSyntheticStubSymbol(target),
                      (sema.symbols.externalLinkName(for: target).map {
                          !$0.isEmpty && CallLowerer.isSourceBackedLinkName($0)
                      } ?? true)
            {
                registered = target
            } else {
                continue
            }

            appendItableMethodRegistration(
                objectValue: boxedValue, ifaceSlotExpr: ifaceSlotExpr, methodSlot: Int64(methodSlot),
                method: registered, intType: intType, registerCallee: registerCallee,
                arena: arena, instructions: &instructions
            )
        }
    }
}
