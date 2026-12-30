@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlattenOrdinaryResolutionTests {
    @Test
    func nestedReceiversUseKotlinDeclarationsAndLexicalPriority() throws {
        let ctx = try semaContext(from: """
        class Fixed<T> : Iterable<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "xy").iterator()
        }
        class FixedSeq<T> : Sequence<String?> {
            override fun iterator(): Iterator<String?> = listOf(null, "zz").iterator()
        }
        fun lists(items: List<List<Int>>): List<Int> = items.flatten()
        fun inheritedIterable(items: List<Fixed<Boolean>>): List<String?> = items.flatten()
        fun seqIterable(items: Sequence<Iterable<String?>>): Sequence<String?> = items.flatten()
        fun seqSequence(items: Sequence<Sequence<String?>>): Sequence<String?> = items.flatten()
        fun inheritedSequence(items: Sequence<FixedSeq<Boolean>>): Sequence<String?> = items.flatten()
        fun arrays(items: Array<Array<Int>>): List<Int> = items.flatten()
        fun lexical(items: Sequence<Sequence<String?>>): List<Int> {
            fun Sequence<Sequence<String?>>.flatten(): List<Int> = listOf(100)
            return items.flatten()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "flatten", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let expectedOwners = [
            "kotlin.collections", "kotlin.collections", "kotlin.sequences",
            "kotlin.sequences", "kotlin.sequences", "kotlin.collections",
        ]
        #expect(calls.count == expectedOwners.count + 1)
        for (id, expectedOwner) in zip(calls, expectedOwners) {
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(target))
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            #expect(symbol.fqName.dropLast().map(ctx.interner.resolve).joined(separator: ".") == expectedOwner)
        }
        let nullableString = sema.types.makeNullable(sema.types.stringType)
        for id in calls.dropFirst().prefix(4) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(binding.substitutedTypeArguments == [nullableString])
        }
        let lexicalTarget = try #require(calls.last.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(sema.symbols.symbol(lexicalTarget)?.flags.contains(.localFunction) == true)
    }

    @Test
    func incompatibleReceiverAndAmbiguousNestedReceiverAreNotAccepted() throws {
        _ = try semaContext(from: """
        class Both : Iterable<Int>, Sequence<Int> {
            override fun iterator(): Iterator<Int> = listOf(1).iterator()
        }
        fun scalar(items: Sequence<Int>) = items.flatten()
        fun nullable(items: Sequence<Sequence<Int>?>) = items.flatten()
        fun ambiguous(items: Sequence<Both>) = items.flatten()
        fun extraArgument(items: Sequence<Sequence<Int>>) = items.flatten(1)
        """, expecting: [
            .anySeverity("KSWIFTK-SEMA-0002", atLeast: true),
            .anySeverity("KSWIFTK-SEMA-0003", atLeast: true),
        ], includeStdlib: true, allowDefaultStdlibLibrary: false)
    }
}

#if canImport(Testing)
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
    func sequenceOverloadSelectionDiagnosesIncompatibleLocalTransform() throws {
        let ctx = try semaContext(from: """
            package kotlin.sequences

            class Box<out T>
            fun <T, R> Sequence<T>.flatMap(transform: Int): Sequence<R> = null!!
            fun <T, R> Sequence<T>.flatMap(transform: (T) -> Box<R>): Sequence<R> = null!!
            fun wrong(values: Sequence<Int>): Sequence<Int> = values.flatMap { values }
            fun scalar(scalar: Sequence<Int>): Sequence<Int> = scalar.flatMap(7)
            fun transform(trailing: Sequence<Int>): Sequence<Int> = trailing.flatMap { Box<Int>() }
            fun named(named: Sequence<Int>): Sequence<Int> = named.flatMap(transform = { Box<Int>() })
            """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        #expect(ctx.errorDiagnostics.count == 1)
        let error = try #require(ctx.errorDiagnostics.first)
        let errorRange = try #require(error.primaryRange)
        #expect(error.code == "KSWIFTK-SEMA-0469")
        #expect(String(ctx.sourceManager.slice(errorRange)) == "values")

        let calls = memberCallExprIDs(named: "flatMap", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 4)
        var seen = Set<String>()
        for callID in calls {
            guard case let .memberCall(receiver, _, _, arguments, range) = ast.arena.expr(callID),
                  case let .nameRef(receiverName, _) = ast.arena.expr(receiver)
            else {
                Issue.record("Expected a named Sequence receiver")
                continue
            }
            let name = ctx.interner.resolve(receiverName)
            seen.insert(name)
            #expect(arguments.count == 1)
            #expect(range.contains(SourceRange(start: errorRange.start, end: errorRange.start)) == (name == "values"))
            let binding = try #require(sema.bindings.callBinding(for: callID))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "flatMap"])
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.intType])
            #expect(signature.parameterTypes.count == 1)
            let parameter = try #require(signature.parameterTypes.first)
            if name == "scalar" {
                #expect(parameter == sema.types.intType)
            } else {
                guard case let .functionType(callback) = sema.types.kind(of: parameter) else {
                    Issue.record("The local transform must not resolve to the scalar overload")
                    continue
                }
                #expect(callback.params.count == 1)
                let box = try #require(resolveClassTypeSymbol(callback.returnType, sema: sema))
                #expect(box.symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Box"])
            }
        }
        #expect(seen == ["values", "scalar", "trailing", "named"])
    }
}
#endif
