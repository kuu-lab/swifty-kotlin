#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ArraySourceBackedCandidatesLeanMigrationTests {
    private func arrayCandidateContext(
        _ source: String,
        expecting: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        try semaContext(
            from: [
                """
                package kotlin.collections
                import kotlin.CharArray
                fun CharArray.sumOf(selector: (Any) -> Int): Int = 0
                """,
                source,
            ],
            expecting: expecting,
            includeStdlib: false
        )
    }

    private func candidate(
        symbol: Int32,
        receiver: Int32 = 10,
        parameters: [Int32] = [20],
        contexts: [Int32] = [],
        hasTypeParameters: Bool = false,
        hasVararg: Bool = false,
        isSuspend: Bool = false,
        labelMatches: Bool = true
    ) -> LeanArraySourceBackedCandidatesPlanner.Candidate {
        LeanArraySourceBackedCandidatesPlanner.Candidate(
            symbol: SymbolID(rawValue: symbol),
            hasTypeParameters: hasTypeParameters,
            hasVararg: hasVararg,
            isSuspend: isSuspend,
            receiverType: TypeID(rawValue: receiver),
            contextReceiverTypes: contexts.map { TypeID(rawValue: $0) },
            parameterTypes: parameters.map { TypeID(rawValue: $0) },
            labelMatches: labelMatches
        )
    }

    private func select(
        user: LeanArraySourceBackedCandidatesPlanner.Candidate,
        source: LeanArraySourceBackedCandidatesPlanner.Candidate,
        suppressMatchingCharArraySumOf: Bool = true
    ) -> [Int32] {
        LeanArraySourceBackedCandidatesPlanner.select(
            userCandidates: [user],
            sourceCandidates: [source],
            suppressMatchingCharArraySumOf: suppressMatchingCharArraySumOf
        ).map(\.rawValue)
    }

    @Test
    func leanPolicyPreservesUserPriorityAndRequiresExactSignatureForSuppression() {
        let user = candidate(symbol: 1)
        let source = candidate(symbol: 2)
        #expect(select(user: user, source: source) == [1])
        #expect(select(user: user, source: source, suppressMatchingCharArraySumOf: false) == [1, 2])
        #expect(select(user: user, source: candidate(symbol: 1), suppressMatchingCharArraySumOf: false) == [1])
        #expect(select(user: candidate(symbol: 1, labelMatches: false), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, hasVararg: true), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, isSuspend: true), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, receiver: 11), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, contexts: [30]), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, parameters: [21]), source: source) == [1, 2])
        #expect(select(user: candidate(symbol: 1, hasTypeParameters: true), source: source) == [1, 2])
    }

    private func assertResolvedCandidate(
        _ source: String,
        expectedFQName: [String]
    ) throws {
        let ctx = try arrayCandidateContext(source)
        let ast = try #require(ctx.ast)
        let call = try #require(memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName == expectedFQName.map(ctx.interner.intern))
    }

    @Test
    func suspendMismatchKeepsTheStandardLibraryCandidate() throws {
        _ = try arrayCandidateContext(
            """
            package test.suspend
            import kotlin.CharArray
            import kotlin.collections.sumOf
            suspend fun CharArray.sumOf(selector: (Any) -> Int): Int = 99
            fun use(array: CharArray) {
                array.sumOf { 1 }
            }
            """,
            expecting: [
                .error("KSWIFTK-SEMA-0003", containing: "Ambiguous overload resolution."),
            ]
        )
    }

    @Test
    func broaderReceiverDoesNotSuppressTheMoreSpecificStandardLibraryCandidate() throws {
        try assertResolvedCandidate(
            """
            package test.receiver
            import kotlin.CharArray
            import kotlin.collections.sumOf
            fun Any.sumOf(selector: (Any) -> Int): Int = 99
            fun use(array: CharArray) {
                array.sumOf { 1 }
            }
            """,
            expectedFQName: ["kotlin", "collections", "sumOf"]
        )
    }

    @Test
    func namedArgumentAndVarargMismatchKeepTheStandardLibraryCandidate() throws {
        let ctx = try arrayCandidateContext("""
        package test.named
        import kotlin.CharArray
        import kotlin.collections.sumOf
        fun CharArray.sumOf(operation: (Any) -> Int): Int = 99
        fun CharArray.sumOf(vararg selector: (Any) -> Int): Int = 100
        fun use(array: CharArray) {
            array.sumOf(operation = { 1 })
            array.sumOf(selector = { 1 })
        }
        """)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: "sumOf", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        let sema = try #require(ctx.sema)
        let chosenNames = try calls.map { call -> [InternedString] in
            let binding = try #require(sema.bindings.callBinding(for: call))
            return try #require(sema.symbols.symbol(binding.chosenCallee)).fqName
        }
        #expect(chosenNames == [
            ["test", "named", "sumOf"].map(ctx.interner.intern),
            ["kotlin", "collections", "sumOf"].map(ctx.interner.intern),
        ])
    }
}
#endif
