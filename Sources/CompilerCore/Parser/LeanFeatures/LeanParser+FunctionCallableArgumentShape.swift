extension LeanParser {
    enum FunctionCallableSite: UInt8 {
        case boundValue = 0
        case memberProperty = 1
        case extensionProperty = 2
    }

    enum FunctionCallableArgumentEvidence {
        case incompatible
        case typeParameter
        case subtype
        case signedIntegerLiteral(Int64, parameter: PrimitiveType)
        case unsignedIntegerLiteral(UInt64, parameter: PrimitiveType)
        case compatibleCallableReference
        case acceptsUnknownLambdaArity
        case lambdaArity(actual: Int, expected: Int)
    }

    private typealias FunctionCallableDispatchMatch = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias FunctionCallableArgumentProbe = @convention(c) (
        UnsafeRawPointer, UInt64, UInt8, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt8
    private typealias FunctionCallableShapeEntry = @convention(c) (
        UnsafeRawPointer, FunctionCallableDispatchMatch, FunctionCallableArgumentProbe,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt64, UInt64, UInt64
    ) -> UInt64
    private typealias FunctionCallableShapeQueries = (
        dispatchMatches: () -> Bool,
        argument: (Int, Bool) -> FunctionCallableArgumentEvidence
    )

    private static let functionCallableShapeEntry = featureSymbol(
        "kswiftk_lean_parser_function_callable_shape_accepts", as: FunctionCallableShapeEntry.self
    )

    static func functionCallableAcceptsArgumentShape(
        site: FunctionCallableSite, hasReceiver: Bool, isNonNull: Bool,
        hasTypeArguments: Bool, hasLabels: Bool, hasSpread: Bool,
        parameterCount: Int, inferredCount: Int, argumentCount: Int,
        dispatchMatches: () -> Bool,
        argument: (Int, Bool) -> FunctionCallableArgumentEvidence
    ) -> Bool {
        let entry = requireLeanResult(functionCallableShapeEntry)
        let result = withoutActuallyEscaping(dispatchMatches) { dispatchMatches in
            withoutActuallyEscaping(argument) { argument in
                let queries: FunctionCallableShapeQueries = (dispatchMatches, argument)
                return withUnsafePointer(to: queries) { context in
                    entry(context, { context in
                        let queries = context.assumingMemoryBound(to: FunctionCallableShapeQueries.self).pointee
                        return queries.dispatchMatches() ? 1 : 0
                    }, { context, index, receiverIsExplicit, first, second in
                        let queries = context.assumingMemoryBound(to: FunctionCallableShapeQueries.self).pointee
                        switch queries.argument(Int(index), receiverIsExplicit != 0) {
                        case .incompatible: return 0
                        case .typeParameter: return 1
                        case .subtype: return 2

                        case let .signedIntegerLiteral(value, parameter):
                            first.pointee = UInt64(bitPattern: value)
                            second.pointee = LeanParser.functionCallableIntegerParameterCode(parameter)
                            return 3
                        case let .unsignedIntegerLiteral(value, parameter):
                            first.pointee = value
                            second.pointee = LeanParser.functionCallableIntegerParameterCode(parameter)
                            return 7
                        case .compatibleCallableReference: return 4
                        case .acceptsUnknownLambdaArity: return 5
                        case let .lambdaArity(actualArity, expectedArity):
                            first.pointee = UInt64(actualArity)
                            second.pointee = UInt64(expectedArity)
                            return 6
                        }
                    }, site.rawValue, hasReceiver ? 1 : 0, isNonNull ? 1 : 0, hasTypeArguments ? 1 : 0,
                    hasLabels ? 1 : 0, hasSpread ? 1 : 0, UInt64(parameterCount), UInt64(inferredCount), UInt64(argumentCount))
                }
            }
        }
        return requireLeanResult(result <= 1 ? result == 1 : nil)
    }

    private static func functionCallableIntegerParameterCode(_ parameter: PrimitiveType) -> UInt64 {
        switch parameter {
        case .byte: 1
        case .short: 2
        case .long: 3
        case .ubyte: 4
        case .ushort: 5
        case .ulong: 6
        default: 0
        }
    }
}
