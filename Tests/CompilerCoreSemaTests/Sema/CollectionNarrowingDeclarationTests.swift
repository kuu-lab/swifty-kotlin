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
        fun sequence(values: Sequence<Int?>): Sequence<Int> = values.requireNoNulls()
        """, includeStdlib: false)
    }
}
