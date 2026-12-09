struct TypeSignatureInput {
    private enum Operation: UInt64 {
        case error = 0, unit, nothing, any, string, primitive
        case namedClass, missingClass, valueClass, typeParameter, function, kClass, intersection
        case covariant, contravariant, star
    }

    private let symbols: SymbolTable
    private let types: TypeSystem
    private let resolveName: (InternedString) -> String
    private let unboxValueClasses: Bool
    private let preservePlatformNullability: Bool
    private(set) var words: [UInt64]

    init(
        symbols: SymbolTable,
        types: TypeSystem,
        resolveName: @escaping (InternedString) -> String,
        unboxValueClasses: Bool,
        preservePlatformNullability: Bool
    ) {
        self.symbols = symbols
        self.types = types
        self.resolveName = resolveName
        self.unboxValueClasses = unboxValueClasses
        self.preservePlatformNullability = preservePlatformNullability
        self.words = [preservePlatformNullability ? 1 : 0]
    }

    mutating func append(_ type: TypeID) {
        switch types.kind(of: type) {
        case .error:
            appendOperation(.error)
        case .unit:
            appendOperation(.unit)
        case .nullableUnit:
            appendOperation(.unit, .nullable)
        case .platformUnit:
            appendOperation(.unit, .platformType)
        case let .nothing(nullability):
            appendOperation(.nothing, nullability)
        case let .any(nullability):
            appendOperation(.any, nullability)
        case let .stringStruct(nullability):
            appendOperation(.string, nullability)
        case let .primitive(primitive, nullability):
            appendOperation(.primitive, nullability)
            words.append(Self.primitiveTag(primitive))
        case let .classType(type):
            appendClass(type)
        case let .typeParam(type):
            appendOperation(.typeParameter, type.nullability)
            appendSymbolID(type.symbol)
        case let .functionType(type):
            for context in type.contextReceivers { append(context) }
            if let receiver = type.receiver { append(receiver) }
            for parameter in type.params { append(parameter) }
            append(type.returnType)
            appendOperation(.function, type.nullability)
            words.append(UInt64(type.contextReceivers.count))
            words.append(type.receiver == nil ? 0 : 1)
            words.append(UInt64(type.params.count))
            words.append(type.isSuspend ? 1 : 0)
            words.append(type.isCallableReference ? 1 : 0)
        case let .kClassType(type):
            append(type.argument)
            appendOperation(.kClass, type.nullability)
        case let .intersection(parts):
            for part in parts { append(part) }
            appendOperation(.intersection)
            words.append(UInt64(parts.count))
        }
    }

    private mutating func appendClass(_ type: ClassType) {
        let symbol = symbols.symbol(type.classSymbol)
        if symbol?.flags.contains(.valueType) == true,
           requireLeanResult(LeanParser.typeSignatureUsesValueClassUnderlyingType(
               nullabilityTag: Self.nullabilityTag(type.nullability),
               unboxValueClasses: unboxValueClasses,
               preservePlatformNullability: preservePlatformNullability
           )),
           let underlyingType = symbols.effectiveValueClassUnderlyingType(for: type.classSymbol)
        {
            append(underlyingType)
            appendOperation(.valueClass, type.nullability)
            return
        }

        let components = symbol?.fqName.map(resolveName)
        for argument in type.args { append(argument) }
        if let components {
            appendOperation(.namedClass, type.nullability)
            words.append(UInt64(type.args.count))
            words.append(UInt64(components.count))
            for component in components {
                let bytes = component.utf8
                words.append(UInt64(bytes.count))
                words.append(contentsOf: bytes.lazy.map(UInt64.init))
            }
        } else {
            appendOperation(.missingClass, type.nullability)
            words.append(UInt64(type.args.count))
            appendSymbolID(type.classSymbol)
        }
    }

    private mutating func append(_ argument: TypeArg) {
        switch argument {
        case let .invariant(type):
            append(type)
        case let .out(type):
            append(type)
            appendOperation(.covariant)
        case let .in(type):
            append(type)
            appendOperation(.contravariant)
        case .star:
            appendOperation(.star)
        }
    }

    private mutating func appendOperation(_ operation: Operation, _ nullability: Nullability = .nonNull) {
        words.append(operation.rawValue)
        words.append(UInt64(Self.nullabilityTag(nullability)))
    }

    private static func nullabilityTag(_ nullability: Nullability) -> UInt8 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    private mutating func appendSymbolID(_ symbol: SymbolID) {
        words.append(UInt64(UInt32(bitPattern: symbol.rawValue)))
    }

    private static func primitiveTag(_ primitive: PrimitiveType) -> UInt64 {
        switch primitive {
        case .boolean: 0
        case .char: 1
        case .int: 2
        case .long: 3
        case .uint: 4
        case .ulong: 5
        case .ubyte: 6
        case .ushort: 7
        case .byte: 8
        case .short: 9
        case .float: 10
        case .double: 11
        }
    }
}
