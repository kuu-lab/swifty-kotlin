extension LeanParser {
    private typealias DiagnoseMissingActual = @convention(c) (UInt8, UInt8, UInt8) -> UInt64

    private static let expectOrderEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_order", as: LeanBatchCall.EntryPoint.self
    )
    private static let actualCandidatesEntry = featureSymbol(
        "kswiftk_lean_batch_expect_actual_candidates", as: LeanBatchCall.EntryPoint.self
    )
    private static let missingActualEntry = featureSymbol(
        "kswiftk_lean_parser_expect_actual_missing", as: DiagnoseMissingActual.self
    )

    static func orderExpectDeclarations(
        _ expects: [(symbol: SemanticSymbol, nestingDepth: Int)]
    ) -> [SemanticSymbol]? {
        guard !expects.isEmpty else { return [] }
        var input: [UInt64] = []
        input.reserveCapacity(expects.count * 2)
        for (symbol, depth) in expects {
            input.append(UInt64(depth))
            input.append(expectActualOrderKey(symbol.id))
        }
        guard case let .success(indices) = LeanBatchCall.invoke(
            expectOrderEntry, input: input, outputCapacity: expects.count
        ), indices.count == expects.count,
            indices.allSatisfy({ $0 < expects.count })
        else { return nil }
        return indices.map { expects[Int($0)].symbol }
    }

    static func planActualCandidates(
        expect: SemanticSymbol,
        direct: [SemanticSymbol],
        aliasMembers: [SemanticSymbol]
    ) -> (candidates: [SemanticSymbol], hasDirectActual: Bool)? {
        let candidates = direct + aliasMembers
        guard !candidates.isEmpty else { return ([], false) }
        let expectFlags = flag(expect.kind == .class, bit: 0)
            | flag(expect.kind == .annotationClass, bit: 1)
            | flag(expect.flags.contains(.importedLibrary), bit: 2)
        var input: [UInt64] = [expectFlags, UInt64(direct.count)]
        input.reserveCapacity(2 + candidates.count * 2)
        for candidate in candidates {
            input.append(expectActualOrderKey(candidate.id))
            input.append(
                flag(candidate.kind == expect.kind, bit: 0)
                    | flag(candidate.kind == .typeAlias, bit: 1)
                    | flag(candidate.flags.contains(.actualDeclaration), bit: 2)
                    | flag(candidate.flags.contains(.importedLibrary), bit: 3)
            )
        }

        guard case let .success(output) = LeanBatchCall.invoke(
            actualCandidatesEntry, input: input, outputCapacity: candidates.count + 1
        ), let hasDirectActual = output.first, hasDirectActual <= 1
        else { return nil }
        let indices = output.dropFirst()
        guard indices.allSatisfy({ $0 < candidates.count }) else { return nil }
        return (indices.map { candidates[Int($0)] }, hasDirectActual == 1)
    }

    static func shouldDiagnoseMissingActual(
        commonModule: Bool, hasDirectActual: Bool, optionalExpectation: Bool
    ) -> Bool? {
        guard let result = missingActualEntry?(
            commonModule ? 1 : 0, hasDirectActual ? 1 : 0, optionalExpectation ? 1 : 0
        ), result <= 1 else { return nil }
        return result == 1
    }

    private static func expectActualOrderKey(_ id: SymbolID) -> UInt64 {
        UInt64(Int64(id.rawValue) - Int64(Int32.min))
    }

    private static func flag(_ value: Bool, bit: Int) -> UInt64 {
        value ? 1 << bit : 0
    }
}
