@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CollectionNarrowingDeclarationTests {
    @Test func receiverOnlyNarrowingSelectsTheDeclaredReceiverFamily() throws {
        let listAndIterable = """
        package kotlin.collections
        public external fun <T : Any> List<T?>.requireNoNulls(): List<T>
        public external fun <T : Any> Iterable<T?>.requireNoNulls(): Iterable<T>
        """
        let sequence = """
        package kotlin.sequences
        public external fun <T : Any> Sequence<T?>.requireNoNulls(): Sequence<T>
        """
        let source = """
        fun list(values: List<Int?>): List<Int> = values.requireNoNulls()
        fun iterable(values: Iterable<Int?>): Iterable<Int> = values.requireNoNulls()
        fun collection(values: Collection<Int?>): Iterable<Int> = values.requireNoNulls()
        fun sequence(values: Sequence<Int?>): Sequence<Int> = values.requireNoNulls()
        fun <S : Sequence<Int?>?> flow(values: S): Sequence<Int>? =
            if (values != null) values.requireNoNulls() else null
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let bundled = [
                ctx.sourceManager.addFile(
                    path: "__bundled_collection_narrowing.kt", contents: Data(listAndIterable.utf8), origin: .bundledStdlib
                ),
                ctx.sourceManager.addFile(
                    path: "__bundled_sequence_narrowing.kt", contents: Data(sequence.utf8), origin: .bundledStdlib
                ),
            ]
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            var owners: [String: Int] = [:]
            for binding in sema.bindings.callBindings.values {
                guard let source = sema.symbols.sourceFileID(for: binding.chosenCallee),
                      bundled.contains(source) else { continue }
                let declaration = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiver = try #require(declaration.receiverType)
                guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected a nominal declared receiver")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(receiverType.classSymbol))
                owners[ctx.interner.resolve(owner.name), default: 0] += 1
                #expect(binding.substitutedTypeArguments == [sema.types.intType])
            }
            #expect(owners == ["List": 1, "Iterable": 2, "Sequence": 2])
        }
    }

    @Test func flowNarrowedNullableBoundsKeepMemberAndExtensionSelection() throws {
        let ctx = try semaContext(from: """
        package flow
        open class Base {
            open fun requireNoNulls(): String = "member"
        }
        interface Box<E> {
            fun requireNoNulls(): E
        }
        private fun Sequence<Int?>.requireNoNulls(): String = "lexical"
        fun <S> classMember(values: S): String? where S : Base?, S : Sequence<Int?>? =
            if (values != null) values.requireNoNulls() else null
        fun <E, S> interfaceMember(values: S): E? where S : Box<E>?, S : Sequence<Int?>? =
            if (null != values) values.requireNoNulls() else null
        fun <S : Sequence<Int?>?> extensionCall(values: S): String? =
            if (values == null) null else values.requireNoNulls()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let chosen = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        #expect(chosen.filter { $0 == "flow.Base.requireNoNulls" }.count == 1)
        #expect(chosen.filter { $0 == "flow.Box.requireNoNulls" }.count == 1)
        #expect(chosen.filter { $0 == "flow.requireNoNulls" }.count == 1)
    }

    @Test func nullBranchDoesNotMakeNullableBoundsUsable() throws {
        let source = """
        interface Box<E> {
            fun requireNoNulls(): E
        }
        fun <E, S> nullBranch(values: S): E? where S : Box<E>?, S : Sequence<Int?>? =
            if (values == null) values.requireNoNulls() else null
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test func noStdlibRetainsNominalNarrowing() throws {
        _ = try semaContext(from: """
        fun list(values: List<Int?>): List<Int> = values.requireNoNulls()
        fun iterable(values: Iterable<Int?>): Iterable<Int> = values.requireNoNulls()
        fun collection(values: Collection<Int?>): Iterable<Int> = values.requireNoNulls()
        """, includeStdlib: false)
    }
}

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
