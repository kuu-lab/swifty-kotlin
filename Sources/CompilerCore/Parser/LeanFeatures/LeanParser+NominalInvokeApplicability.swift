extension LeanParser {
    enum NominalInvokeTier: UInt8, CaseIterable {
        case member = 0
        case dispatchExtension = 1
        case scopedExtension = 2
    }

    enum NominalInvokeTierStatus: UInt8, CaseIterable {
        case empty = 0
        case inapplicable = 1
        case applicable = 2
    }

    private typealias ReadNominalInvokeTier =
        @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias SelectNominalInvokeTier =
        @convention(c) (UnsafeRawPointer, ReadNominalInvokeTier) -> UInt64
    private typealias NominalInvokeLambdaMatch =
        @convention(c) (UInt64, UInt64, UInt8, UInt8) -> UInt8

    private static let selectNominalInvokeTierEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_invoke_select_tier", as: SelectNominalInvokeTier.self
    )
    private static let nominalInvokeLambdaMatchEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_invoke_lambda_matches_arity", as: NominalInvokeLambdaMatch.self
    )

    static func selectNominalInvokeTier(
        query: (NominalInvokeTier) -> NominalInvokeTierStatus
    ) -> NominalInvokeTier? {
        let entry = requireLeanResult(selectNominalInvokeTierEntry)
        let selected = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                entry(context) { context, tier in
                    let read = context.assumingMemoryBound(
                        to: ((NominalInvokeTier) -> NominalInvokeTierStatus).self
                    ).pointee
                    return read(requireLeanResult(NominalInvokeTier(rawValue: tier))).rawValue
                }
            }
        }
        guard selected != 3 else { return nil }
        return requireLeanResult(UInt8(exactly: selected).flatMap(NominalInvokeTier.init(rawValue:)))
    }

    static func nominalInvokeLambdaMatchesArity(
        _ arity: Int, expectedArity: Int?, acceptsUnknownArity: Bool
    ) -> Bool {
        let entry = requireLeanResult(nominalInvokeLambdaMatchEntry)
        let result = entry(
            UInt64(arity), UInt64(expectedArity ?? 0),
            expectedArity == nil ? 0 : 1, acceptsUnknownArity ? 1 : 0
        )
        return requireLeanResult(result <= 1 ? result == 1 : nil)
    }
}
