#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NearestOverrideCandidatesLeanTests {
    @Test
    func visitsInDeclarationOrderAndOnlyLoadsParentsOfUnmatchedOwners() throws {
        let owner = SymbolID(rawValue: 0)
        let left = SymbolID(rawValue: 2)
        let right = SymbolID(rawValue: 1)
        let nearest = SymbolID(rawValue: 4)
        let shared = SymbolID(rawValue: 3)
        let firstMatch = SymbolID(rawValue: 100)
        let secondMatch = SymbolID(rawValue: 99)
        let sharedMatch = SymbolID(rawValue: 101)
        let parents = [
            owner: [left, right],
            left: [owner, nearest],
            right: [shared, nearest],
            nearest: [shared],
        ]
        let matches = [nearest: [firstMatch, secondMatch], shared: [sharedMatch]]
        var parentLookups: [SymbolID] = []
        var matchLookups: [SymbolID] = []

        let candidates = try #require(LeanParser.nearestOverrideCandidates(
            owner: owner,
            parents: { node in
                parentLookups.append(node)
                return parents[node, default: []]
            },
            matches: { node in
                matchLookups.append(node)
                return matches[node, default: []]
            }
        ))

        #expect(candidates == [firstMatch, secondMatch, sharedMatch])
        #expect(matchLookups == [left, nearest, right, shared])
        #expect(parentLookups == [owner, left, right])
    }

    @Test
    func diamondCallFindsTheSharedProviderThroughAnIntermediateOverride() throws {
        try expectDefaultCall("""
        interface DefaultRoot { fun select(value: Int = 3): Int }
        interface Left : DefaultRoot { override fun select(value: Int): Int }
        interface Right : DefaultRoot
        class Impl : Left, Right { override fun select(value: Int): Int = value }
        fun probe(input: Impl): Int = input.select()
        """, provider: "DefaultRoot", defaultFlags: [true])
    }

    @Test
    func sameArityOverloadDoesNotHideTheDefaultProvider() throws {
        try expectDefaultCall("""
        interface Root { fun select(value: Int = 3): Int }
        interface Branch : Root { fun select(value: String): String }
        class Impl : Branch {
            override fun select(value: String): String = value
            override fun select(value: Int): Int = value
        }
        fun probe(input: Impl): Int = input.select()
        """, provider: "Root", defaultFlags: [true])
    }

    @Test
    func suspendCallInheritsDefaultFromSuspendOverride() throws {
        try expectDefaultCall("""
        interface Root { suspend fun select(value: Int = 3): Int }
        class Impl : Root { override suspend fun select(value: Int): Int = value }
        suspend fun probe(input: Impl): Int = input.select()
        """, provider: "Root", defaultFlags: [true])
    }

    @Test
    func genericOwnerSubstitutionPreservesDefault() throws {
        try expectDefaultCall("""
        interface Root<T> { fun select(value: T, marker: Int = 3): T }
        interface Branch<U> : Root<U>
        class Impl : Branch<String> {
            override fun select(value: String, marker: Int): String = value
        }
        fun probe(input: Impl): String = input.select("value")
        """, provider: "Root", defaultFlags: [false, true], providedArguments: [0: 0])
    }

    private func expectDefaultCall(
        _ source: String,
        provider: String,
        defaultFlags: [Bool],
        providedArguments: [Int: Int] = [:]
    ) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let member = "select"
        let call = try #require(memberCallExprIDs(named: member, in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        let base = try #require(sema.symbols.overrideDefaultsBaseSymbol(for: callee.id))

        #expect(callee.fqName == ["Impl", member].map(ctx.interner.intern))
        #expect(sema.symbols.symbol(base)?.fqName == [provider, member].map(ctx.interner.intern))
        #expect(sema.symbols.functionSignature(for: callee.id)?.valueParameterHasDefaultValues == defaultFlags)
        #expect(binding.parameterMapping == providedArguments)
    }
}
#endif
