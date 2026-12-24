#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowPredicateResolutionTests {
    @Test(arguments: ["takeWhile", "dropWhile"])
    func visiblePredicateSignaturePreservesSuspendCallback(name: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.\(name)
        import kotlinx.coroutines.flow.\(name) as aliasedPredicate

        suspend fun small(value: Int): Boolean = value < 3
        fun ref(source: Flow<Int>): Flow<Int> = source.\(name)(predicate = ::small)
        fun alias(source: Flow<String>): Flow<String> = source.aliasedPredicate { it.length < 3 }
        fun safe(source: Flow<Int>?): Flow<Int>? = source?.\(name) { it < 3 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", name].map(ctx.interner.intern)
        var count = 0
        for (id, binding) in sema.bindings.callBindings {
            guard sema.symbols.symbol(binding.chosenCallee)?.fqName == qualifiedName else { continue }
            let args: [CallArgument]
            switch ast.arena.expr(id) {
            case let .memberCall(_, _, _, arguments, _), let .safeMemberCall(_, _, _, arguments, _):
                args = arguments
            default:
                continue
            }
            let callback = try #require(args.first?.expr)
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let type = try #require(signature.parameterTypes.first)
            guard case let .functionType(predicate) = sema.types.kind(of: type) else {
                Issue.record("Expected a predicate function type")
                continue
            }
            #expect(predicate.isSuspend)
            #expect(predicate.returnType == sema.types.booleanType)
            let actualType = try #require(sema.bindings.exprType(for: callback))
            guard case let .functionType(actualPredicate) = sema.types.kind(of: actualType) else {
                Issue.record("Expected an inferred callback function type")
                continue
            }
            #expect(actualPredicate.isSuspend)
            #expect(actualPredicate.returnType == sema.types.booleanType)
            count += 1
        }
        #expect(count == 3)
    }

    @Test(arguments: ["takeWhile", "dropWhile"], [true, false])
    func missingImportDoesNotInventAPredicateMember(name: String, includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.\(name) { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }
}
#endif
