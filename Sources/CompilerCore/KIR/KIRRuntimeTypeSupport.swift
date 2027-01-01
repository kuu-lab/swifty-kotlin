import RuntimeABI

extension KIRLoweringContext {
    func lowerCapturedOrSymbolReifiedToken(
        _ tokenSymbol: SymbolID, tokenType: @autoclosure () -> TypeID,
        arena: KIRArena, instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        if let captured = localValue(for: tokenSymbol) { return captured }
        return emitConstant(.symbolRef(tokenSymbol), type: tokenType(), arena: arena, into: &instructions)
    }
}

typealias KIRRuntimeRangeFactory = RuntimeRangeFactory

enum KIRDefaultFieldInitializer {
    private typealias FieldKind = LeanBindings.KIRDefaultFieldInitializer.FieldKind
    private typealias LiteralKind = LeanBindings.KIRDefaultFieldInitializer.LiteralKind
    private typealias LeanNullability = LeanBindings.KIRDefaultFieldInitializer.Nullability

    private static func fieldKind(_ primitive: PrimitiveType) -> FieldKind {
        switch primitive {
        case .boolean: .boolean
        case .char: .char
        case .byte, .short, .int, .long: .signedInteger
        case .uint, .ulong, .ubyte, .ushort: .unsignedInteger
        case .float: .float
        case .double: .double
        }
    }

    static func isDefaultValue(
        _ value: KIRExprKind,
        for fieldType: TypeID,
        types: TypeSystem
    ) -> Bool {
        let (field, nullability) = fieldShape(types.kind(of: fieldType))
        let (literal, bits) = literalShape(value)
        return requireLeanResult(LeanParser.isDefaultFieldValue(KIRDefaultFieldInitializerInput(
            field: field,
            nullability: leanNullability(nullability),
            literal: literal,
            bits: bits
        )))
    }

    private static func fieldShape(_ type: TypeKind) -> (FieldKind, Nullability) {
        switch type {
        case .unit: (.unit, .nonNull)
        case .nullableUnit: (.unit, .nullable)
        case .platformUnit: (.unit, .platformType)
        case let .primitive(primitive, nullability): (fieldKind(primitive), nullability)
        case let .nothing(nullability), let .any(nullability), let .stringStruct(nullability):
            (.reference, nullability)
        case let .classType(type): (.reference, type.nullability)
        case let .typeParam(type): (.reference, type.nullability)
        case let .functionType(type): (.reference, type.nullability)
        case let .kClassType(type): (.reference, type.nullability)
        case .error, .intersection: (.other, .nonNull)
        }
    }

    private static func leanNullability(_ nullability: Nullability) -> LeanNullability {
        switch nullability {
        case .nonNull: .nonNull
        case .nullable: .nullable
        case .platformType: .platform
        }
    }

    private static func literalShape(_ value: KIRExprKind) -> (LiteralKind, UInt64) {
        switch value {
        case .null: (.null, 0)
        case let .boolLiteral(value): (.boolean, value ? 1 : 0)
        case let .charLiteral(value): (.char, UInt64(value))
        case let .intLiteral(value), let .longLiteral(value): (.signedInteger, UInt64(bitPattern: value))
        case let .uintLiteral(value), let .ulongLiteral(value): (.unsignedInteger, value)
        case let .floatLiteral(value): (.float, value.bitPattern)
        case let .doubleLiteral(value): (.double, value.bitPattern)
        case .stringLiteral, .symbolRef, .externSymbolAddress, .temporary, .unit: (.other, 0)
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

extension RuntimeRangeFactory {
    /// Only these four historical named-until bridges need the explicit
    /// legacy ABI conversion suppression. Ordinary source-backed range
    /// declarations now carry nominal types; do not broaden this policy to
    /// every range factory merely because its runtime result is a handle.
    var suppressesLegacyResultConversion: Bool {
        switch self {
        case .intOpen, .longOpen, .charOpen, .uintOpen: true
        default: false
        }
    }

    /// The integral factory routes participate in the existing itable
    /// registration path. Floating range factories keep their separate
    /// representation/dispatch route.
    var nominalClassName: String? {
        switch self {
        case .intClosed, .intOpen: "IntRange"
        case .longClosed, .longOpen: "LongRange"
        case .charClosed, .charOpen: "CharRange"
        case .uintClosed, .uintOpen: "UIntRange"
        case .ulongClosed, .ulongOpen: "ULongRange"
        case .floatClosed, .floatOpen, .doubleClosed, .doubleOpen: nil
        }
    }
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
        guard let factory = KIRRuntimeRangeFactory(rawValue: interner.resolve(factoryName)),
              let className = factory.nominalClassName
        else { return }
        let package = [interner.intern("kotlin"), interner.intern("ranges")]
        guard let nominalSymbol = sema.symbols.lookupNominal(fqName: package + [interner.intern(className)]),
              sema.symbols.symbol(nominalSymbol)?.kind == .class
        else { return }
        // Range factories return object handles, even when Sema keeps a scalar
        // element type for operator and loop inference. Do not box the handle
        // as an integer at Iterable or cast boundaries.
        arena.setExprType(sema.types.make(.classType(ClassType(
            classSymbol: nominalSymbol, args: [], nullability: .nonNull
        ))), for: objectValue)
        for interfaceName in ["ClosedRange", "OpenEndRange"] {
            guard let interface = sema.symbols.lookupNominal(fqName: package + [interner.intern(interfaceName)]),
                  sema.symbols.symbol(interface)?.kind == .interface
            else { continue }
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
    var visited: Set<SymbolID> = []
    appendTypeAncestryRegistrations(
        rootSymbol: rootSymbol, visited: &visited, sema: sema, arena: arena,
        interner: interner, instructions: &instructions
    )
}

func appendTypeAncestryRegistrations<Instructions: RangeReplaceableCollection>(
    rootSymbol: SymbolID,
    visited: inout Set<SymbolID>,
    sema: SemaModule,
    arena: KIRArena,
    interner: StringInterner,
    instructions: inout Instructions
) where Instructions.Element == KIRInstruction {
    let intType = sema.types.intType

    func emitTypeIDConst(_ symbol: SymbolID) -> KIRExprID {
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: symbol, sema: sema, interner: interner)
        let expr = emitConstant(.intLiteral(typeID), type: intType, arena: arena, into: &instructions)
        return expr
    }

    var stack: [SymbolID] = [rootSymbol]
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
                interner.intern("__kk_type_register_iface")
            } else {
                interner.intern("__kk_type_register_super")
            }
            instructions.append(.call(callee: registerCallee, arguments: [childExpr, parentExpr], result: registerResult, canThrow: false))
            stack.append(superSymbol)
        }
    }
}

enum LazyThreadSafetyModeLowering {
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
        let modeFlags: [UInt8] = arguments.map { argument in
            guard let type = sema.bindings.exprTypes[argument.expr] else {
                return 0
            }
            return isModeType(type, sema: sema, interner: interner) ? 1 : 0
        }
        let plan = requireLeanResult(LeanParser.runScan(LazyDelegateArgumentsInput(modeFlags: modeFlags)))
        guard plan.lockSlot != 0 else { return nil }
        return arguments[Int(plan.lockSlot - 1)].expr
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

func emitSequencePlusMinusRewrite<C: RangeReplaceableCollection>(
    operation: SequencePlusMinusRewriteOperation,
    receiver: KIRExprID,
    argument: KIRExprID,
    argumentIsCollection: Bool,
    result: KIRExprID?,
    arena: KIRArena,
    callees: SequencePlusMinusRuntimeCallees,
    instructions: inout C
) where C.Element == KIRInstruction {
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

    case .minus:
        instructions.append(.call(callee: callees.minus, arguments: [receiver, argument], result: result, canThrow: false))
    }
}

/// Unsigned arrays share their elements' layout with the signed array each one
/// wraps: slots are sign-extended, and `asUByteArray()` and friends alias them.
/// Every lowered element store therefore sign-extends and every read narrows.
enum UnsignedArrayElement {
    case ubyte, ushort, uint

    init?(arrayType: TypeID?, sema: SemaModule, interner: StringInterner) {
        let knownNames = KnownCompilerNames(interner: interner)
        let name = arrayType.flatMap {
            resolveClassTypeSymbol(sema.types.makeNonNullable($0), sema: sema)?.symbol.name
        }
        switch name {
        case knownNames.ubyteArray: self = .ubyte
        case knownNames.ushortArray: self = .ushort
        case knownNames.uintArray: self = .uint
        default: return nil
        }
    }
}

enum UnsignedElementRead {
    static func append(
        callee: String,
        arguments: [KIRExprID],
        receiverType: TypeID?,
        result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        guard let element = UnsignedArrayElement(arrayType: receiverType, sema: sema, interner: interner) else {
            instructions.append(.call(callee: interner.intern(callee), arguments: arguments, result: result, canThrow: false))
            return
        }
        let raw = arena.appendTemporary(type: sema.types.intType)
        instructions.append(.call(callee: interner.intern(callee), arguments: arguments, result: raw, canThrow: false))
        narrow(raw, as: element, into: result, sema: sema, arena: arena, interner: interner, instructions: &instructions)
    }

    static func narrow(
        _ raw: KIRExprID,
        as element: UnsignedArrayElement,
        into result: KIRExprID,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) {
        let mask: Int64
        switch element {
        case .ubyte: mask = 0xFF
        case .ushort: mask = 0xFFFF
        case .uint:
            instructions.append(.call(callee: interner.intern("kk_uint_narrow"), arguments: [raw], result: result, canThrow: false))
            return
        }
        let maskID = emitConstant(.intLiteral(mask), type: sema.types.intType, arena: arena, into: &instructions)
        instructions.append(.call(callee: interner.intern("kk_bitwise_and"), arguments: [raw, maskID], result: result, canThrow: false))
    }
}

enum UnsignedElementStore {
    /// Returns `value` in the form an element slot of `arrayType` holds, or
    /// `value` itself when `arrayType` is not an unsigned array.
    static func convert<Instructions: RangeReplaceableCollection>(
        _ value: KIRExprID,
        arrayType: TypeID?,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout Instructions
    ) -> KIRExprID where Instructions.Element == KIRInstruction {
        guard let element = UnsignedArrayElement(arrayType: arrayType, sema: sema, interner: interner) else {
            return value
        }
        func emit(_ callee: String, _ arguments: [KIRExprID]) -> KIRExprID {
            let result = arena.appendTemporary(type: sema.types.intType)
            instructions.append(.call(callee: interner.intern(callee), arguments: arguments, result: result, canThrow: false))
            return result
        }
        func literal(_ number: Int64) -> KIRExprID {
            emitConstant(.intLiteral(number), type: sema.types.intType, arena: arena, into: &instructions)
        }
        // The mask makes the result independent of how `value` was extended.
        func signExtend(mask: Int64, signBit: Int64) -> KIRExprID {
            let low = emit("kk_bitwise_and", [value, literal(mask)])
            let sign = literal(signBit)
            return emit("kk_op_sub", [emit("kk_bitwise_xor", [low, sign]), sign])
        }
        switch element {
        case .ubyte: return signExtend(mask: 0xFF, signBit: 0x80)
        case .ushort: return signExtend(mask: 0xFFFF, signBit: 0x8000)
        case .uint: return emit("kk_int_narrow", [value])
        }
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
