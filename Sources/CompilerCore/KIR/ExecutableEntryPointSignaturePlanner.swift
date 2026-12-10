public enum ExecutableEntryPointArgumentMode: Equatable, Sendable {
    case noArguments
    case stringArray
}

public enum ExecutableEntryPointSignaturePlanner {
    private enum ArrayProjection: UInt64 {
        case invariant = 0
        case out = 1
        case `in` = 2
        case star = 3
        case unavailable = 4
    }

    public static func resolveMode(
        function: KIRFunction,
        signature: FunctionSignature?,
        interner: StringInterner,
        symbols: SymbolTable?,
        types: TypeSystem?
    ) -> ExecutableEntryPointArgumentMode? {
        var parameterIsKotlinArray = false
        var arrayIsNonNull = false
        var arrayArgumentCount: UInt64 = 0
        var arrayProjection = ArrayProjection.unavailable
        var arrayElementIsString = false

        if function.params.count == 1,
           let parameter = function.params.first,
           let types,
           case let .classType(arrayType) = types.kind(of: parameter.type) {
            if let symbols, let symbol = symbols.symbol(arrayType.classSymbol) {
                parameterIsKotlinArray = symbol.fqName == KnownCompilerNames(interner: interner).kotlinArrayFQName
            }
            arrayIsNonNull = arrayType.nullability == .nonNull
            arrayArgumentCount = UInt64(arrayType.args.count)
            if arrayType.args.count == 1 {
                let elementType: TypeID?
                switch arrayType.args[0] {
                case let .invariant(type):
                    arrayProjection = .invariant
                    elementType = type
                case let .out(type):
                    arrayProjection = .out
                    elementType = type
                case let .in(type):
                    arrayProjection = .in
                    elementType = type
                case .star:
                    arrayProjection = .star
                    elementType = nil
                }
                arrayElementIsString = elementType == types.stringType
            }
        }

        return LeanParser.entryPointArgumentShape(EntryPointArgumentShapeInput(
            parameterCount: UInt64(function.params.count),
            hasSignature: signature != nil,
            hasReceiver: signature?.receiverType != nil,
            hasContextReceivers: !(signature?.contextReceiverTypes.isEmpty ?? true),
            hasTypeParameters: !(signature?.typeParameterSymbols.isEmpty ?? true),
            isSuspend: signature?.isSuspend ?? false,
            parameterIsKotlinArray: parameterIsKotlinArray,
            arrayIsNonNull: arrayIsNonNull,
            arrayArgumentCount: arrayArgumentCount,
            arrayProjection: arrayProjection.rawValue,
            arrayElementIsString: arrayElementIsString
        ))
    }
}
