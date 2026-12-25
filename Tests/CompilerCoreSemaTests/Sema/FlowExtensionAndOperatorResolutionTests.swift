#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowDropWhileResolutionTests {
    @Test func visiblePredicateSignaturePreservesSuspendCallback() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.dropWhile
        import kotlinx.coroutines.flow.dropWhile as skipPrefix

        suspend fun small(value: Int): Boolean = value < 3
        fun ref(source: Flow<Int>): Flow<Int> = source.dropWhile(predicate = ::small)
        fun alias(source: Flow<String>): Flow<String> = source.skipPrefix { it.length < 3 }
        fun safe(source: Flow<Int>?): Flow<Int>? = source?.dropWhile { it < 3 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "dropWhile"].map(ctx.interner.intern)
        var count = 0
        for (id, binding) in sema.bindings.callBindings {
            guard sema.symbols.symbol(binding.chosenCallee)?.fqName == name else { continue }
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

    @Test(arguments: [true, false])
    func missingImportDoesNotInventADropWhileMember(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.dropWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }
}

@Suite
struct FlowTakeWhileResolutionTests {
    @Test func visiblePredicateSignaturePreservesSuspendCallback() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.takeWhile
        import kotlinx.coroutines.flow.takeWhile as prefix

        suspend fun small(value: Int): Boolean = value < 3
        fun ref(source: Flow<Int>): Flow<Int> = source.takeWhile(predicate = ::small)
        fun alias(source: Flow<String>): Flow<String> = source.prefix { it.length < 3 }
        fun safe(source: Flow<Int>?): Flow<Int>? = source?.takeWhile { it < 3 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "takeWhile"].map(ctx.interner.intern)
        var count = 0
        for (id, binding) in sema.bindings.callBindings {
            guard sema.symbols.symbol(binding.chosenCallee)?.fqName == name else { continue }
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

    @Test(arguments: [true, false])
    func missingImportDoesNotInventATakeWhileMember(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.takeWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }
}

@Suite
struct FlowExtensionResolutionTests {
    @Test func asFlowUsesImportedGenericOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.asFlow
        import kotlinx.coroutines.flow.asFlow as flowFrom

        fun <T> iterable(value: Iterable<T>): Flow<T> = value.asFlow()
        fun <T> sequence(value: Sequence<T>): Flow<T> = value.flowFrom()
        fun <T> nullable(value: Sequence<T>?): Flow<T>? = value?.asFlow()
        fun inferredRange(): Flow<Int> = (1..3).asFlow()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "asFlow"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 4)
        #expect(Set(bindings.map(\.chosenCallee)).count == 2)
        #expect(bindings.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test func asFlowDoesNotInventAnImport() throws {
        _ = try semaContext(from: """
        package sample
        fun missing(value: Sequence<Int>) = value.asFlow()
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func asFlowUsesLocalExtension() throws {
        let ctx = try semaContext(from: """
        package sample
        fun <T> Iterable<T>.asFlow(): String = "user"
        fun <T> selected(value: Iterable<T>): String = value.asFlow()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["sample", "asFlow"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }
}

@Suite
struct FlowOperatorResultInferenceTests {
    @Test
    func bindsBundledOperatorsUsingTransformResult() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        import kotlinx.coroutines.flow.*

        fun convert(value: Int): String = "converted"

        @OptIn(ExperimentalCoroutinesApi::class)
        fun result(
            source: Flow<Int>,
            mapper: suspend (Int) -> String,
            flatten: suspend (Int) -> Flow<String>
        ) {
            val fromLambda: Flow<String> = source.map { convert(it) }
            val fromReference: Flow<String> = source.map(::convert)
            val fromValue: Flow<String> = source.map(transform = mapper)
            val flattened: Flow<String> = source.flatMapConcat(transform = flatten)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ["map", "flatMapConcat"].contains(ctx.interner.resolve(name))
        }
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let callback = try #require(signature.parameterTypes.first)
            if case let .functionType(function) = sema.types.kind(of: callback) {
                #expect(function.isSuspend)
            } else {
                Issue.record("Expected a suspend function parameter")
            }
        }
    }
}
#endif
