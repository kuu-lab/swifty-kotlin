enum LeanValueClassABIPlanner {
    struct Conversion {
        let classSymbol: SymbolID
        let boxing: Bool
    }

    private enum Representation: UInt8 {
        case missing = 0
        case other = 1
        case erased = 2
        case nullableClass = 3
        case referenceClass = 4
        case valueClass = 5
        case nullableUnderlying = 6
        case referenceBacked = 7
    }

    private struct Shape {
        let representation: Representation
        let classSymbol: UInt32

        var isConversionCandidate: Bool {
            representation == .nullableUnderlying || representation == .referenceBacked
        }

        init(_ kind: TypeKind?, types: TypeSystem, symbols: SymbolTable) {
            switch kind {
            case nil:
                representation = .missing
                classSymbol = 0
            case .any, .typeParam:
                representation = .erased
                classSymbol = 0
            case let .classType(classType):
                classSymbol = UInt32(bitPattern: classType.classSymbol.rawValue)
                if classType.nullability != .nonNull {
                    representation = .nullableClass
                } else if symbols.symbol(classType.classSymbol)?.flags.contains(.valueType) != true {
                    representation = .referenceClass
                } else if nullableUnderlyingValueClassSymbol(of: kind, types: types, symbols: symbols) != nil {
                    representation = .nullableUnderlying
                } else if let kind, referenceBackedValueClassSymbol(of: kind, types: types, symbols: symbols) != nil {
                    representation = .referenceBacked
                } else {
                    representation = .valueClass
                }
            default:
                representation = .other
                classSymbol = 0
            }
        }
    }

    static func copy(
        from: TypeKind,
        to: TypeKind,
        types: TypeSystem,
        symbols: SymbolTable
    ) -> Conversion? {
        let source = Shape(from, types: types, symbols: symbols)
        let missing = Shape(nil, types: types, symbols: symbols)
        let target = Shape(to, types: types, symbols: symbols)
        return plan(symbol: source, name: missing, target: target, isCopy: true)?.conversion
    }

    static func callResult(
        symbolReturnType: TypeID?,
        nameReturnType: TypeID?,
        resultType: TypeID,
        rawRuntimeResult: Bool,
        boxedRuntimeResult: Bool,
        types: TypeSystem,
        symbols: SymbolTable
    ) -> (classSymbol: SymbolID, boxing: Bool, returnType: TypeID)? {
        let symbol = Shape(symbolReturnType.map { types.kind(of: $0) }, types: types, symbols: symbols)
        let name = Shape(nameReturnType.map { types.kind(of: $0) }, types: types, symbols: symbols)
        let target = Shape(types.kind(of: resultType), types: types, symbols: symbols)
        guard let result = plan(
            symbol: symbol, name: name, target: target, isCopy: false,
            rawRuntimeResult: rawRuntimeResult, boxedRuntimeResult: boxedRuntimeResult
        ) else { return nil }

        let returnType: TypeID? = switch result.signatureSource {
        case 0: symbolReturnType
        case 1: nameReturnType
        case 2: types.anyType
        default: nil
        }
        guard let returnType else {
            preconditionFailure("Lean value class ABI conversion returned a missing signature source")
        }
        return (result.conversion.classSymbol, result.conversion.boxing, returnType)
    }

    private static func plan(
        symbol: Shape,
        name: Shape,
        target: Shape,
        isCopy: Bool,
        rawRuntimeResult: Bool = false,
        boxedRuntimeResult: Bool = false
    ) -> (conversion: Conversion, signatureSource: UInt8)? {
        guard symbol.isConversionCandidate || name.isConversionCandidate || target.isConversionCandidate else {
            return nil
        }
        let input = ValueClassABIConversionInput(
            isCopy: isCopy,
            symbolRepresentation: symbol.representation.rawValue,
            symbolClass: symbol.classSymbol,
            nameRepresentation: name.representation.rawValue,
            nameClass: name.classSymbol,
            targetRepresentation: target.representation.rawValue,
            targetClass: target.classSymbol,
            rawRuntimeResult: rawRuntimeResult,
            boxedRuntimeResult: boxedRuntimeResult
        )
        guard let result = try? LeanParser.wordTransport?.call(input) else {
            preconditionFailure("Lean value class ABI conversion did not return a valid plan")
        }
        guard result.hasConversion else { return nil }
        let conversion = Conversion(
            classSymbol: SymbolID(rawValue: Int32(bitPattern: result.classSymbol)),
            boxing: result.boxing
        )
        return (conversion, result.signatureSource)
    }
}
