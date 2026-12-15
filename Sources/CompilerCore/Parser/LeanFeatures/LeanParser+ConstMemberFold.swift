extension LeanParser {
    private typealias ConstMemberOperation = LeanBindings.ConstMemberFold.Operation
    private typealias ConstMemberType = LeanBindings.ConstMemberFold.ValueType
    private typealias ConstMemberSymbolPath = LeanBindings.ConstMemberFold.SymbolPath
    private typealias ConstMemberParameters = LeanBindings.ConstMemberFold.ParameterList

    private static func constMemberOperation(_ name: String) -> ConstMemberOperation {
        switch name {
        case "plus": .plus
        case "length": .length
        case "get": .get
        case "code": .code
        case "toInt": .toInt
        case "toLong": .toLong
        case "toFloat": .toFloat
        case "toDouble": .toDouble
        case "toChar": .toChar
        case "compareTo": .compareTo
        case "toString": .toString
        case "unaryPlus": .unaryPlus
        case "unaryMinus": .unaryMinus
        case "not": .not
        case "inv": .inv
        case "and": .and
        case "or": .or
        case "xor": .xor
        case "shl": .shl
        case "shr": .shr
        case "ushr": .ushr
        case "minus": .minus
        case "times": .times
        case "div": .div
        case "rem": .rem
        case "mod": .mod
        case "floorDiv": .floorDiv
        case "toByte": .toByte
        case "toShort": .toShort
        default: .other
        }
    }

    private static func constMemberType(_ type: TypeID?, in types: TypeSystem) -> ConstMemberType {
        guard let type else { return .other }
        return switch types.kind(of: type) {
        case .primitive(.boolean, .nonNull): .boolean
        case .primitive(.byte, .nonNull): .byte
        case .primitive(.short, .nonNull): .short
        case .primitive(.int, .nonNull): .int
        case .primitive(.long, .nonNull): .long
        case .primitive(.float, .nonNull): .float
        case .primitive(.double, .nonNull): .double
        case .primitive(.char, .nonNull): .char
        case .stringStruct(.nonNull): .string
        case .primitive(.ubyte, .nonNull): .ubyte
        case .primitive(.ushort, .nonNull): .ushort
        case .primitive(.uint, .nonNull): .uint
        case .primitive(.ulong, .nonNull): .ulong
        default: .other
        }
    }

    private static func constMemberSymbolPath(
        _ path: [InternedString]?,
        member: InternedString,
        interner: StringInterner
    ) -> ConstMemberSymbolPath {
        guard let path else { return .missing }
        let kotlin = interner.intern("kotlin")
        if path == [kotlin, member] {
            return .kotlin
        } else if path == [kotlin, interner.intern("text"), member] {
            return .kotlinText
        } else if path == [kotlin, interner.intern("String"), member] {
            return .kotlinString
        } else if path == [kotlin, interner.intern("Comparable"), member] {
            return .kotlinComparable
        }
        return .other
    }

    private static func constMemberParameters(_ parameters: [TypeID]?, in types: TypeSystem) -> ConstMemberParameters {
        guard let parameters else { return .unavailable }
        return switch parameters {
        case []: .empty
        case [types.intType]: .int
        case [types.stringType]: .string
        default: .other
        }
    }

    private static let constMemberFoldBinding = ConstMemberFoldScalar(resolve: resolveFeatureSymbol)

    static func canFoldConstMemberCall(
        _ expr: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let operation: ConstMemberOperation
        let receiver: ExprID
        let member: InternedString
        let argument: ExprID?
        let arity: Int
        let spread: Bool
        switch ast.arena.expr(expr) {
        case let .indexedAccess(indexedReceiver, indices, _):
            (operation, receiver, member) = (.indexedGet, indexedReceiver, interner.intern("get"))
            (argument, arity, spread) = (indices.first, indices.count, false)
        case let .memberCall(callReceiver, callee, _, args, _):
            (operation, receiver, member) = (constMemberOperation(interner.resolve(callee)), callReceiver, callee)
            (argument, arity, spread) = (args.first?.expr, args.count, args.first?.isSpread ?? false)
        default:
            return false
        }

        let types = sema.types
        let bindings = sema.bindings
        let symbols = sema.symbols
        let receiverType = bindings.exprType(for: receiver).map(types.makeNonNullable)
        let argumentType = argument.flatMap { bindings.exprType(for: $0) }
        let nonNullArgument = argumentType.map(types.makeNonNullable)
        let callee = bindings.callBinding(for: expr)?.chosenCallee
        let symbol = callee.flatMap(symbols.symbol)
        let signature = callee.flatMap(symbols.functionSignature)
        let property = callee.flatMap { callee in
            symbols.accessorOwnerProperty(for: callee)
                ?? (symbol?.kind == .property ? callee : symbols.parentSymbol(for: callee))
        }
        let propertySymbol = property.flatMap(symbols.symbol)
        let propertyPath = propertySymbol.flatMap { property in
            property.kind == .property && property.name == member ? property.fqName : nil
        }

        guard let decision = constMemberFoldBinding?.call(ConstMemberFoldInput(
            operation: operation,
            receiver: constMemberType(receiverType, in: types),
            arity: UInt8(clamping: arity),
            argument: constMemberType(nonNullArgument, in: types),
            exactArgument: argumentType == nonNullArgument,
            spread: spread,
            calleePath: constMemberSymbolPath(symbol?.fqName, member: member, interner: interner),
            sourceBacked: callee.map(symbols.isSourceBackedSymbol) == true,
            synthetic: symbol?.flags.contains(.synthetic) == true,
            syntheticStub: callee.map(symbols.isSyntheticStubSymbol) == true,
            function: symbol?.kind == .function,
            comparableOwner: callee.flatMap(symbols.parentSymbol) == types.comparableInterfaceSymbol,
            extensionReceiver: signature?.receiverType != nil,
            declaredReceiver: constMemberType(signature?.receiverType.map(types.makeNonNullable), in: types),
            parameters: constMemberParameters(signature?.parameterTypes, in: types),
            resultType: constMemberType(signature?.returnType, in: types),
            propertyPath: constMemberSymbolPath(propertyPath, member: member, interner: interner),
            sourceBackedProperty: property.map(symbols.isSourceBackedSymbol) == true,
            propertyReceiver: constMemberType(property.flatMap(symbols.extensionPropertyReceiverType), in: types)
        )) else {
            preconditionFailure("Lean const member folding decision is unavailable")
        }
        return decision.allowed
    }
}
