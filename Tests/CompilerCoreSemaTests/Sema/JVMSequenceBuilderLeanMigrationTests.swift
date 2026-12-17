#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JVMSequenceBuilderLeanMigrationTests {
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
