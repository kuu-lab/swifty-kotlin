extension LeanParser {
    private enum ConstMemberOperation: UInt8 {
        case other = 0, indexedGet, plus, length, get, code, toInt, toLong, toFloat, toDouble
        case toChar, compareTo, toString, unaryPlus, unaryMinus, not, inv, and, or, xor
        case shl, shr, ushr, minus, times, div, rem, mod, floorDiv, toByte, toShort

        init(_ name: String) {
            self = switch name {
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
    }

    private enum ConstMemberType: UInt8 {
        case other = 0, boolean, byte, short, int, long, float, double, char, string
        case ubyte, ushort, uint, ulong

        init(_ type: TypeID?, in types: TypeSystem) {
            guard let type else {
                self = .other
                return
            }
            self = switch types.kind(of: type) {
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
    }

    private enum ConstMemberSymbolPath: UInt8 {
        case other = 0, missing, kotlin, kotlinText, kotlinString, kotlinComparable

        init(_ path: [InternedString]?, member: InternedString, interner: StringInterner) {
            guard let path else {
                self = .missing
                return
            }
            let kotlin = interner.intern("kotlin")
            if path == [kotlin, member] {
                self = .kotlin
            } else if path == [kotlin, interner.intern("text"), member] {
                self = .kotlinText
            } else if path == [kotlin, interner.intern("String"), member] {
                self = .kotlinString
            } else if path == [kotlin, interner.intern("Comparable"), member] {
                self = .kotlinComparable
            } else {
                self = .other
            }
        }
    }

    private enum ConstMemberParameters: UInt8 {
        case unavailable = 0, empty, int, string, other

        init(_ parameters: [TypeID]?, in types: TypeSystem) {
            guard let parameters else {
                self = .unavailable
                return
            }
            self = switch parameters {
            case []: .empty
            case [types.intType]: .int
            case [types.stringType]: .string
            default: .other
            }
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
            (operation, receiver, member) = (ConstMemberOperation(interner.resolve(callee)), callReceiver, callee)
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
            operation: operation.rawValue,
            receiver: ConstMemberType(receiverType, in: types).rawValue,
            arity: UInt8(clamping: arity),
            argument: ConstMemberType(nonNullArgument, in: types).rawValue,
            exactArgument: argumentType == nonNullArgument ? 1 : 0,
            spread: spread ? 1 : 0,
            calleePath: ConstMemberSymbolPath(symbol?.fqName, member: member, interner: interner).rawValue,
            sourceBacked: callee.map(symbols.isSourceBackedSymbol) == true ? 1 : 0,
            synthetic: symbol?.flags.contains(.synthetic) == true ? 1 : 0,
            syntheticStub: callee.map(symbols.isSyntheticStubSymbol) == true ? 1 : 0,
            function: symbol?.kind == .function ? 1 : 0,
            comparableOwner: callee.flatMap(symbols.parentSymbol) == types.comparableInterfaceSymbol ? 1 : 0,
            extensionReceiver: signature?.receiverType != nil ? 1 : 0,
            declaredReceiver: ConstMemberType(signature?.receiverType.map(types.makeNonNullable), in: types).rawValue,
            parameters: ConstMemberParameters(signature?.parameterTypes, in: types).rawValue,
            resultType: ConstMemberType(signature?.returnType, in: types).rawValue,
            propertyPath: ConstMemberSymbolPath(propertyPath, member: member, interner: interner).rawValue,
            sourceBackedProperty: property.map(symbols.isSourceBackedSymbol) == true ? 1 : 0,
            propertyReceiver: ConstMemberType(property.flatMap(symbols.extensionPropertyReceiverType), in: types).rawValue
        )) else {
            preconditionFailure("Lean const member folding decision is unavailable")
        }
        return decision.allowed != 0
    }
}
