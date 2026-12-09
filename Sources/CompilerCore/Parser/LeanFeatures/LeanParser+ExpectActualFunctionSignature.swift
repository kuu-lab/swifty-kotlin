extension LeanParser {
    enum ExpectActualFunctionSignatureCheck: UInt8 {
        case parameterCount = 0
        case suspend = 1
        case vararg = 2
        case reified = 3
        case classTypeParameterCount = 4
        case ownerTypeParameters = 5
        case bindTypeParameter = 6
        case firstUpperBounds = 7
        case allUpperBounds = 8
        case receiver = 9
        case parameters = 10
        case returnType = 11
    }

    private typealias SignatureQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, Int) -> UInt8
    private typealias MatchFunctionSignature = @convention(c) (
        UnsafeMutableRawPointer, SignatureQuery, Int, Int, UInt8
    ) -> UInt8

    private static let matchFunctionSignatureEntry = featureSymbol(
        "kswiftk_lean_parser_match_expect_actual_function_signature", as: MatchFunctionSignature.self
    )

    private final class FunctionSignatureQueryState {
        let query: (ExpectActualFunctionSignatureCheck, Int) -> Bool

        init(_ query: @escaping (ExpectActualFunctionSignatureCheck, Int) -> Bool) {
            self.query = query
        }
    }

    private static let functionSignatureQuery: SignatureQuery = { state, rawCheck, index in
        guard let check = ExpectActualFunctionSignatureCheck(rawValue: rawCheck) else {
            preconditionFailure("Lean requested an invalid expect/actual function signature check")
        }
        let state = Unmanaged<FunctionSignatureQueryState>.fromOpaque(state).takeUnretainedValue()
        return state.query(check, index) ? 1 : 0
    }

    static func matchExpectActualFunctionSignature(
        expectTypeParameterCount: Int,
        actualTypeParameterCount: Int,
        deferReturnType: Bool,
        query: (ExpectActualFunctionSignatureCheck, Int) -> Bool
    ) -> Bool {
        guard let match = matchFunctionSignatureEntry else {
            preconditionFailure("Lean expect/actual function signature matching is unavailable")
        }
        return withoutActuallyEscaping(query) { query in
            let state = FunctionSignatureQueryState(query)
            let result = withExtendedLifetime(state) {
                match(
                    Unmanaged.passUnretained(state).toOpaque(), functionSignatureQuery,
                    expectTypeParameterCount, actualTypeParameterCount, deferReturnType ? 1 : 0
                )
            }
            switch result {
            case 0: return false
            case 1: return true
            default: preconditionFailure("Lean returned an invalid expect/actual function signature decision")
            }
        }
    }
}
