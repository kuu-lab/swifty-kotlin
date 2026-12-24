@testable import CompilerCore
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionDestinationResolutionTests {
    @Test func applicableDeclaredDestinationBeatsCollectionRecovery() throws {
        let ctx = try semaContext(from: [
            """
            package imported
            fun Sequence<Int>.toCollection(destination: String, suffix: String = "!"): String =
                destination + suffix
            """,
            """
            package witness
            import imported.toCollection
            private fun Sequence<Int>.toCollection(destination: String): String = "package"
            fun literal(values: Sequence<Int>): String = values.toCollection(destination = "literal")
            fun typed(values: Sequence<Int>?, value: String): String? = values?.toCollection(value)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberName = ctx.interner.intern("toCollection")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == memberName else { return nil }
                return ExprID(rawValue: Int32(index))
            default:
                return nil
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName == ["imported", "toCollection"].map(ctx.interner.intern))
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}

extension CollectionDestinationResolutionTests {
    @Test func bundledDestinationFactoryUsesDeclaredTypeConstraints() throws {
        let library = """
        package kotlin.sequences
        public external fun <E> mutableListOf(): MutableList<E>
        public fun <T, C : MutableCollection<in T>> Sequence<T>.toCollection(destination: C): C =
            destination
        """
        let source = """
        fun exact(values: Sequence<Int>): Int {
            val copy = values.toCollection(destination = mutableListOf())
            copy.add(42)
            return copy[0]
        }
        fun widened(values: Sequence<Int>): MutableList<Number> =
            values.toCollection(mutableListOf())
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let file = ctx.sourceManager.addFile(
                path: "__bundled_sequence_destination.kt", contents: Data(library.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let selected = sema.bindings.callBindings.values.filter {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == file
                    && sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("toCollection")
            }
            #expect(selected.count == 2)
            #expect(selected.allSatisfy { $0.parameterMapping == [0: 0] })
        }
    }
}
