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
            #expect(owners == ["List": 1, "Iterable": 2, "Sequence": 1])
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
