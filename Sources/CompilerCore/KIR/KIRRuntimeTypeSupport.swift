enum KIRDefaultFieldInitializer {
    static func isDefaultValue(
        _ value: KIRExprKind,
        for fieldType: TypeID,
        types: TypeSystem
    ) -> Bool {
        let type = types.kind(of: fieldType)
        if case .null = value {
            return acceptsNullDefault(type)
        }

        guard case let .primitive(primitive, .nonNull) = type else {
            return false
        }
        return switch primitive {
        case .boolean:
            value == .boolLiteral(false)
        case .char:
            value == .charLiteral(0)
        case .byte, .short, .int:
            isSignedIntegerZero(value)
        case .long:
            isSignedIntegerZero(value)
        case .uint, .ulong, .ubyte, .ushort:
            isIntegerZero(value)
        case .float:
            isFloatZero(value)
        case .double:
            isDoubleZero(value)
        }
    }

    private static func acceptsNullDefault(_ type: TypeKind) -> Bool {
        switch type {
        case .nullableUnit, .platformUnit, .nothing(.nullable), .any(.nullable), .stringStruct(.nullable):
            true
        case let .primitive(_, nullability):
            nullability == .nullable
        case let .classType(classType):
            classType.nullability == .nullable
        case let .typeParam(typeParam):
            typeParam.nullability == .nullable
        case let .functionType(functionType):
            functionType.nullability == .nullable
        case let .kClassType(kClassType):
            kClassType.nullability == .nullable
        default:
            false
        }
    }

    private static func isSignedIntegerZero(_ value: KIRExprKind) -> Bool {
        switch value {
        case .intLiteral(0), .longLiteral(0): true
        default: false
        }
    }

    private static func isIntegerZero(_ value: KIRExprKind) -> Bool {
        switch value {
        case .intLiteral(0), .longLiteral(0), .uintLiteral(0), .ulongLiteral(0): true
        default: false
        }
    }

    private static func isFloatZero(_ value: KIRExprKind) -> Bool {
        switch value {
        case let .floatLiteral(number): Float(number).bitPattern == 0
        case let .doubleLiteral(number): Float(number).bitPattern == 0
        default: false
        }
    }

    private static func isDoubleZero(_ value: KIRExprKind) -> Bool {
        switch value {
        case let .floatLiteral(number): Double(Float(number)).bitPattern == 0
        case let .doubleLiteral(number): number.bitPattern == 0
        default: false
        }
    }
}

func shouldAutoInlineFunction(
    _ function: FunDecl,
    parameterTypes: [TypeID],
    types: TypeSystem
) -> Bool {
    let hasLambdaParam = parameterTypes.contains { type in
        if case .functionType = types.kind(of: type) { return true }
        return false
    }
    let hasNoInlineAnnotation = function.annotations.contains { annotation in
        annotation.name == "NoInline" || annotation.name == "kotlin.native.NoInline"
            || annotation.name == "KsNoInline" || annotation.name == "kotlin.internal.KsNoInline"
    }
    return hasLambdaParam && !function.isSuspend && !hasNoInlineAnnotation
}

extension CallLowerer {
    func appendRuntimeRangeItableRegistrations(
        objectValue: KIRExprID,
        factoryName: InternedString,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let className: String
        switch interner.resolve(factoryName) {
        case "__kk_op_rangeTo", "__kk_op_rangeUntil":
            className = "IntRange"
        case "__kk_long_rangeTo", "__kk_long_rangeUntil":
            className = "LongRange"
        case "__kk_char_rangeTo", "__kk_char_rangeUntil":
            className = "CharRange"
        case "__kk_uint_rangeTo", "__kk_uint_rangeUntil":
            className = "UIntRange"
        case "__kk_ulong_rangeTo", "__kk_op_ulong_rangeUntil":
            className = "ULongRange"
        default:
            return
        }
        let package = [interner.intern("kotlin"), interner.intern("ranges")]
        guard let nominalSymbol = sema.symbols.lookup(fqName: package + [interner.intern(className)])
        else { return }
        // Range factories return object handles, even when Sema keeps a scalar
        // element type for operator and loop inference. Do not box the handle
        // as an integer at Iterable or cast boundaries.
        arena.setExprType(sema.types.make(.classType(ClassType(
            classSymbol: nominalSymbol, args: [], nullability: .nonNull
        ))), for: objectValue)
        for interfaceName in ["ClosedRange", "OpenEndRange"] {
            guard let interface = sema.symbols.lookup(fqName: package + [interner.intern(interfaceName)]) else { continue }
            appendObjectItableMethodRegistrations(
                objectValue: objectValue,
                nominalSymbol: nominalSymbol,
                driver: driver,
                sema: sema,
                cache: driver.ctx.nominalDispatchCache,
                arena: arena,
                interner: interner,
                interfaceFilter: interface,
                instructions: &instructions
            )
        }
    }
}

public enum KIRStage: Int, CaseIterable, Comparable, CustomStringConvertible, Sendable {
    case raw = 0
    case tailrecLowered = 1
    case desugared = 2
    case valueClassUnboxed = 3
    case propertyLowered = 4
    case integerNarrowed = 5
    case abiLowered = 6

    public static func < (lhs: KIRStage, rhs: KIRStage) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var description: String {
        switch self {
        case .raw:
            return "raw"
        case .tailrecLowered:
            return "tailrecLowered"
        case .desugared:
            return "desugared"
        case .valueClassUnboxed:
            return "valueClassUnboxed"
        case .propertyLowered:
            return "propertyLowered"
        case .integerNarrowed:
            return "integerNarrowed"
        case .abiLowered:
            return "abiLowered"
        }
    }
}

enum KIRStageViolation: Error, Equatable, CustomStringConvertible {
    case unexpectedInput(
        passName: String,
        required: KIRStage,
        actual: KIRStage
    )
    case regressingOutput(
        passName: String,
        required: KIRStage,
        produced: KIRStage
    )

    var description: String {
        switch self {
        case let .unexpectedInput(passName, required, actual):
            return "Lowering pass \(passName) requires KIR stage \(required), but the module is at \(actual)."
        case let .regressingOutput(passName, required, produced):
            return "Lowering pass \(passName) declares output stage \(produced), which regresses from required stage \(required)."
        }
    }
}

/// BUG-224: a supertype reachable only through another, never-instantiated
/// nominal (typically an interface, e.g. `Ranked` between `Bronze` and
/// `Comparable` in `interface Ranked : Comparable<Ranked>`) never gets its
/// own edge to ITS supertypes registered anywhere, because interfaces (and
/// abstract classes) are never themselves constructed — only concrete
/// instantiation sites emit these registrations. `runtimeIsAssignable`'s BFS
/// over `state.typeParents` (`Sources/Runtime/RuntimeHelpers.swift`) walks
/// one edge per node, so it needs an entry at every node along the chain,
/// not just at `rootSymbol` itself.
func appendTypeAncestryRegistrations<Instructions: RangeReplaceableCollection>(
    rootSymbol: SymbolID,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout Instructions
) where Instructions.Element == KIRInstruction {
    let intType = sema.types.intType

    func emitTypeIDConst(_ symbol: SymbolID) -> KIRExprID {
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: symbol, sema: sema, interner: interner)
        let expr = arena.appendExpr(.intLiteral(typeID), type: intType)
        instructions.append(.constValue(result: expr, value: .intLiteral(typeID)))
        return expr
    }

    var stack: [SymbolID] = [rootSymbol]
    var visited: Set<SymbolID> = []
    while let node = stack.popLast() {
        guard visited.insert(node).inserted else { continue }
        let directSupers = sema.symbols.directSupertypes(for: node)
        guard !directSupers.isEmpty else { continue }
        let childExpr = emitTypeIDConst(node)
        for superSymbol in directSupers {
            let parentExpr = emitTypeIDConst(superSymbol)
            let registerResult = arena.appendTemporary(type: intType)
            let superKind = sema.symbols.symbol(superSymbol)?.kind
            let registerCallee: InternedString = if superKind == .interface {
                interner.intern("kk_type_register_iface")
            } else {
                interner.intern("kk_type_register_super")
            }
            instructions.append(.call(callee: registerCallee, arguments: [childExpr, parentExpr], result: registerResult, canThrow: false))
            stack.append(superSymbol)
        }
    }
}

enum LazyThreadSafetyModeLowering {
    /// A value typed as `LazyThreadSafetyMode` is deliberately not treated as a
    /// lock because the mode value is forwarded to the runtime lazy factory.
    static func lockExpression(
        from delegateExpression: ExprID?,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> ExprID? {
        guard let delegateExpression,
              case let .call(_, _, arguments, _) = ast.arena.expr(delegateExpression)
        else {
            return nil
        }
        for argument in arguments.dropLast().reversed() {
            guard let type = sema.bindings.exprTypes[argument.expr] else {
                return argument.expr
            }
            if isModeType(type, sema: sema, interner: interner) {
                continue
            }
            return argument.expr
        }
        return nil
    }

    static func isModeType(
        _ type: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .classType(classType) = sema.types.kind(of: type),
              let modeType = sema.symbols.symbol(classType.classSymbol)
        else {
            return false
        }
        return modeType.fqName == [interner.intern("kotlin"), interner.intern("LazyThreadSafetyMode")]
    }
}

struct SequencePlusMinusRuntimeCallees {
    let plus: InternedString
    let minus: InternedString
    let ofSingle: InternedString

    init(plus: InternedString, minus: InternedString, ofSingle: InternedString) {
        self.plus = plus
        self.minus = minus
        self.ofSingle = ofSingle
    }

    init(interner: StringInterner) {
        self.init(
            plus: interner.intern("kk_sequence_plus"),
            minus: interner.intern("kk_sequence_minus"),
            ofSingle: interner.intern("kk_sequence_of_single")
        )
    }
}

enum SequencePlusMinusRewriteOperation {
    case plus
    case minus
}

enum SequencePlusMinusRewriteResult {
    case emitted
    case unsupportedCollectionMinus
}

@discardableResult
func emitSequencePlusMinusRewrite<C: RangeReplaceableCollection>(
    operation: SequencePlusMinusRewriteOperation,
    receiver: KIRExprID,
    argument: KIRExprID,
    argumentIsCollection: Bool,
    result: KIRExprID?,
    arena: KIRArena,
    callees: SequencePlusMinusRuntimeCallees,
    instructions: inout C
) -> SequencePlusMinusRewriteResult where C.Element == KIRInstruction {
    switch operation {
    case .plus:
        let effectiveArgument: KIRExprID
        if argumentIsCollection {
            effectiveArgument = argument
        } else {
            // Keep kk_sequence_plus ABI inputs unambiguous by passing a
            // collection handle even for single-element plus.
            let wrappedArgument = arena.appendTemporary(type: nil)
            emitNonThrowingCall(
                callee: callees.ofSingle,
                arg: argument,
                result: wrappedArgument,
                into: &instructions
            )
            effectiveArgument = wrappedArgument
        }
        instructions.append(.call(callee: callees.plus, arguments: [receiver, effectiveArgument], result: result, canThrow: false))
        return .emitted

    case .minus:
        guard !argumentIsCollection else {
            return .unsupportedCollectionMinus
        }
        instructions.append(.call(callee: callees.minus, arguments: [receiver, argument], result: result, canThrow: false))
        return .emitted
    }
}

/// All runtime integers live in uniform 64-bit slots, and Sema types `x++` on
/// Byte / Short / UByte / UShort as a plain `.binary(add)`, so the result would otherwise
/// escape the type's range (`Byte.MAX_VALUE++` -> 128). `IntegerNarrowingPass` deliberately
/// does not narrow these result types generically: Sema types `UByte + UByte` as `UByte`
/// (Kotlin: `UInt`), so a pass-level wrap would corrupt `200u.toUByte() + 200u.toUByte()`.
/// Increment / decrement / compound-assign lowering therefore wraps at the source.
enum SmallIntegerWrap {
    static func append(
        _ value: KIRExprID,
        type: TypeID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID? {
        guard case let .primitive(primitive, .nonNull) = sema.types.kind(of: type) else { return nil }
        let calleeName: String
        switch primitive {
        case .byte: calleeName = "kk_int_to_byte"
        case .short: calleeName = "kk_int_to_short"
        case .ubyte: calleeName = "kk_int_to_ubyte"
        case .ushort: calleeName = "kk_int_to_ushort"
        default: return nil
        }
        let wrapped = arena.appendTemporary(type: type)
        instructions.append(.call(callee: interner.intern(calleeName), arguments: [value], result: wrapped, canThrow: false))
        return wrapped
    }
}
