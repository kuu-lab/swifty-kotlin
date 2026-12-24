@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BoundedCollectionDeclarationTests {
    @Test func bundledSequenceNarrowingUsesDeclaredConstraintsOnUpperBounds() throws {
        let declaration = """
        package kotlin.sequences
        public external fun <T : Any> Sequence<T?>.requireNoNulls(): Sequence<T>
        """
        let source = """
        fun <S : Sequence<Int?>> bounded(values: S): Sequence<Int> = values.requireNoNulls()
        fun <S : Sequence<String?>?> safe(values: S): Sequence<String>? = values?.requireNoNulls()
        fun nominal(values: Sequence<Int?>): Sequence<Int> = values.requireNoNulls()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = ctx.sourceManager.addFile(
                path: "__bundled_sequence_narrowing.kt", contents: Data(declaration.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let selected = sema.bindings.callBindings.values.filter {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            }
            #expect(selected.count == 3)
            #expect(selected.allSatisfy { $0.parameterMapping.isEmpty })
        }
    }

    @Test func safeBoundedReceiverKeepsOrdinaryLexicalExtensionPriority() throws {
        let ctx = try semaContext(from: """
        package local
        private fun Sequence<Int?>.requireNoNulls(): String = "local"
        fun <S : Sequence<Int?>?> safe(values: S): String? = values?.requireNoNulls()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let fqName = ["local", "requireNoNulls"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
        })
    }

    @Test func safeBoundedReceiverKeepsMembersAndTheirDependentResultTypes() throws {
        let ctx = try semaContext(from: """
        open class Base {
            open fun requireNoNulls(): String = "member"
        }
        interface Box<E> {
            fun requireNoNulls(): E
        }
        private fun Sequence<Int?>.requireNoNulls(): Boolean = false
        fun <S> safeClass(values: S): String? where S : Base?, S : Sequence<Int?>? =
            values?.requireNoNulls()
        fun <E, S> safeInterface(values: S): E? where S : Box<E>?, S : Sequence<Int?>? =
            values?.requireNoNulls()
        fun <S> regular(values: S): String where S : Base, S : Sequence<Int?> =
            values.requireNoNulls()
        fun concreteFlow(values: Base?): String? =
            if (values != null) values.requireNoNulls() else null
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let selected = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        #expect(selected.filter { $0 == "Base.requireNoNulls" }.count == 3)
        #expect(selected.filter { $0 == "Box.requireNoNulls" }.count == 1)
    }

    @Test func sourceFreeNominalSequenceNarrowingRequiresDeclaration() throws {
        _ = try semaContext(from: """
        fun nominal(values: Sequence<Int?>): Sequence<Int> = values.requireNoNulls()
        fun safe(values: Sequence<Int?>?): Sequence<Int>? = values?.requireNoNulls()
        """, expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "requireNoNulls"),
            .error("KSWIFTK-SEMA-0024", containing: "requireNoNulls"),
        ], includeStdlib: false)
    }
}


extension BoundedCollectionDeclarationTests {
    @Test func safeGenericReceiverExtensionRetainsItsCallerType() throws {
        _ = try semaContext(from: """
        class Copy<T>(val value: T)
        fun <T : Sequence<Int>> T.copied(): Copy<T> = Copy(this)
        fun <T : Sequence<Int>> copy(value: T?): Copy<T>? = value?.copied()
        """, includeStdlib: false)
    }
}
