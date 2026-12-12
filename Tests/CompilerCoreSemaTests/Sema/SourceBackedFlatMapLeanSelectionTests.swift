#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SourceBackedFlatMapLeanSelectionTests {
    @Test
    func sourceBackedOverloadsFollowTransformReturnTypeForSequenceAndIterable() throws {
        let ctx = try semaContext(from: """
            fun sequenceIterable(sequenceIterableInput: Sequence<Int>): Sequence<Int> =
                sequenceIterableInput.flatMap { listOf(it) }
            fun sequenceSequence(sequenceSequenceInput: Sequence<Int>): Sequence<Int> =
                sequenceSequenceInput.flatMap { sequenceOf(it) }
            fun iterableValues(value: Int): Iterable<Int> = listOf(value)
            fun collectionIterable(collectionIterableInput: Collection<Int>): List<Int> =
                collectionIterableInput.flatMap { iterableValues(it) }
            fun collectionSequence(collectionSequenceInput: Collection<Int>): List<Int> =
                collectionSequenceInput.flatMap { sequenceOf(it) }
            """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let classifier = ReceiverClassifier(sema: sema, interner: ctx.interner)

        for (receiverName, namespace, returnsSequence) in [
            ("sequenceIterableInput", "sequences", false),
            ("sequenceSequenceInput", "sequences", true),
            ("collectionIterableInput", "collections", false),
            ("collectionSequenceInput", "collections", true),
        ] {
            let callID = try #require(firstExprID(in: ast) { _, expr in
                guard case let .memberCall(receiver, callee, _, arguments, _) = expr,
                      ctx.interner.resolve(callee) == "flatMap",
                      arguments.count == 1,
                      case let .nameRef(name, _) = ast.arena.expr(receiver)
                else { return false }
                return name == ctx.interner.intern(receiverName)
            })
            let binding = try #require(sema.bindings.callBinding(for: callID))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", namespace, "flatMap"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiverType = try #require(signature.receiverType)
            let (_, receiverSymbol) = try #require(resolveClassTypeSymbol(receiverType, sema: sema))
            let receiverName = namespace == "sequences" ? "Sequence" : "Iterable"
            #expect(receiverSymbol.fqName.map(ctx.interner.resolve) == ["kotlin", namespace, receiverName])
            let parameterType = try #require(signature.parameterTypes.first)
            guard case let .functionType(transform) = sema.types.kind(of: parameterType) else {
                Issue.record("Expected the selected flatMap overload to have a function transform parameter")
                continue
            }
            #expect(classifier.isSequenceLikeType(transform.returnType) == returnsSequence)
        }
    }

    @Test
    func sequenceOverloadSelectionFallsBackToFirstEligibleSourceCandidate() throws {
        let ctx = try semaContext(from: """
            package kotlin.sequences

            class Box<out T>
            fun <T, R> Sequence<T>.flatMap(transform: Int): Sequence<R> = null!!
            fun <T, R> Sequence<T>.flatMap(transform: (T) -> Box<R>): Sequence<R> = null!!
            fun probe(values: Sequence<Int>): Sequence<Int> = values.flatMap { values }
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let callID = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(receiver, callee, _, arguments, _) = expr,
                  ctx.interner.resolve(callee) == "flatMap",
                  arguments.count == 1,
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else { return false }
            return receiverName == ctx.interner.intern("values")
        })
        let binding = try #require(sema.bindings.callBinding(for: callID))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.parameterTypes == [sema.types.intType])
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
    }
}
#endif
