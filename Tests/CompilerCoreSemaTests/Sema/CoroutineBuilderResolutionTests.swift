#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineBuilderResolutionTests {}

extension CoroutineBuilderResolutionTests {
    private static let flowDeclarations = """
    package kotlinx.coroutines.flow

    interface FlowCollector<in T> {
        suspend fun emit(value: T)
    }
    suspend fun <T> emitAll(flow: Flow<T>) {}
    """

    @Test
    func selectsBuilderElements() throws {
        let cases = [
            ("fun result() = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { }", "Any"),
            ("fun result(): Flow<*> = flow { emit(1) }", "Int"),
            ("fun result(): Flow<Any> = flow<Long> { emit(1) }", "Long"),
            ("fun result(): Flow<Long> = flow { emit(1) }", "Long"),
            ("fun result(source: Flow<String>) = flow { emitAll(source) }", "String"),
            ("fun result(source: Flow<*>) = flow { emitAll(source); emit(1) }", "Int"),
            ("fun result(source: Flow<String>) = flow { emitAll(source); emit(1) }", "Any"),
        ]
        let sources = cases.enumerated().map { index, testCase in
            """
            package testcase\(index)
            import kotlinx.coroutines.flow.*
            \(testCase.0)
            """
        }
        let ctx = try semaContext(from: sources + [Self.flowDeclarations], includeStdlib: false)
        for (index, (declaration, expectedElement)) in cases.enumerated() {
            let (sema, call) = try flowCall(in: ctx, path: ctx.options.inputs[index])
            let elementType = try #require(sema.bindings.flowElementType(forExpr: call))
            #expect(sema.types.renderType(elementType) == expectedElement, "\(declaration)")
        }
    }

    @Test
    func nestedFlowCollectorShadowsBuilderEmit() throws {
        let ctx = try semaContext(from: ["""
        import kotlinx.coroutines.flow.*

        fun withCollector(receiver: FlowCollector<String>, block: suspend FlowCollector<String>.() -> Unit) {}

        class Enclosing {
            fun emit(value: Int) {}

            fun result(other: FlowCollector<String>) = flow {
                withCollector(other) { emit("other") }
                emit(1)
            }
        }
        """, Self.flowDeclarations], includeStdlib: false)
        let path = ctx.options.inputs[0]
        let (sema, call) = try flowCall(in: ctx, path: path)
        #expect(sema.bindings.flowElementType(forExpr: call) == sema.types.intType)

        let ast = try #require(ctx.ast)
        let emits = unqualifiedCalls(named: "emit", in: ast, path: path, ctx: ctx)
        #expect(emits.count == 2)
        let boundEmits = emits.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        let callee = try #require(boundEmits.first)
        #expect(boundEmits.count == 1)
        #expect(sema.symbols.symbol(callee)?.fqName.map(ctx.interner.resolve) == [
            "kotlinx", "coroutines", "flow", "FlowCollector", "emit",
        ])
    }

    private func flowCall(in ctx: CompilationContext, path: String) throws -> (SemaModule, ExprID) {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = unqualifiedCalls(named: "flow", in: ast, path: path, ctx: ctx)
        #expect(calls.count == 1)
        return (sema, try #require(calls.first))
    }

    private func unqualifiedCalls(
        named name: String, in ast: ASTModule, path: String, ctx: CompilationContext
    ) -> [ExprID] {
        allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
    }
}

extension CoroutineBuilderResolutionTests {
    private static let residualSequenceSource = """
    package kotlin.sequences

    interface Sequence<out T>
    interface SequenceScope<in T> {
        suspend fun yield(value: T)
    }
    fun <T> sequence(block: suspend SequenceScope<T>.() -> Unit): Sequence<T> = null!!
    fun <T> iterator(block: suspend SequenceScope<T>.() -> Unit): kotlin.collections.Iterator<T> = null!!
    """

    private static let residualCollectionsSource = """
    package kotlin.collections

    interface Iterator<out T>
    """

    @Test
    func residualSequenceFactoryUsesReceiverBuilderInferenceInJVMMode() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            sequence { yield(1) }
        }
        """)
        let sema = try #require(ctx.sema)
        let sequenceCalls = try callBindings(to: ["kotlin", "sequences", "sequence"], in: ctx)
        #expect(sequenceCalls.count == 1, "Expected one resolved stdlib sequence call")
        #expect(sequenceCalls.allSatisfy { sema.bindings.callBinding(for: $0)?.substitutedTypeArguments == [sema.types.intType] })
    }

    @Test
    func residualIteratorFactoryUsesReceiverBuilderInferenceInJVMMode() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            iterator { yield(1) }
        }
        """)
        let iteratorCalls = try callBindings(to: ["kotlin", "sequences", "iterator"], in: ctx)
        #expect(iteratorCalls.count == 1, "Expected one resolved stdlib iterator call")
        let sema = try #require(ctx.sema)
        #expect(iteratorCalls.allSatisfy { sema.bindings.callBinding(for: $0)?.substitutedTypeArguments == [sema.types.intType] })
    }

    @Test
    func localShadowBypassesResidualFactoryInterception() throws {
        let ctx = try makeJVMContext("""
        fun build() {
            val sequence: (() -> Unit) -> Unit = { block -> block() }
            sequence { }
        }
        """)
        let stdlibSequenceCalls = try callBindings(to: ["kotlin", "sequences", "sequence"], in: ctx)
        #expect(stdlibSequenceCalls.isEmpty, "A local callable value must disable stdlib builder interception")
    }

    @Test
    func nonSyntheticUserCandidateDisablesResidualFactoryInterception() throws {
        let ctx = try makeJVMContext("""
        fun sequence(block: () -> Unit): Int = 0
        fun build() {
            sequence { }
        }
        """)
        let sema = try #require(ctx.sema)
        let userSequenceCalls = sema.bindings.callBindings.filter { _, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  ctx.interner.resolve(symbol.name) == "sequence",
                  let site = symbol.declSite
            else { return false }
            return ctx.sourceManager.origin(of: site.start.file) == .user
        }
        #expect(userSequenceCalls.count == 1, "Expected the user sequence candidate to win")
        #expect(userSequenceCalls.allSatisfy { !sema.bindings.isCollectionExpr($0.key) })
    }

    private func makeJVMContext(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        let sequenceFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm>/test-sequence-builder.kt",
            contents: Data(Self.residualSequenceSource.utf8),
            origin: .residualStdlib
        )
        let collectionsFile = ctx.sourceManager.addFile(
            path: "<kswiftk-jvm>/test-collections.kt",
            contents: Data(Self.residualCollectionsSource.utf8),
            origin: .residualStdlib
        )
        ctx.jvmStdlibDeclarationFiles.formUnion([sequenceFile, collectionsFile])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        return ctx
    }

    private func callBindings(to fqName: [String], in ctx: CompilationContext) throws -> [ExprID] {
        let sema = try #require(ctx.sema)
        return sema.bindings.callBindings.compactMap { expr, binding in
            guard let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.map(ctx.interner.resolve) == fqName
            else { return nil }
            return expr
        }
    }
}
#endif
