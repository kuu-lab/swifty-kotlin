@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IterableRunningReduceDeclarationTests {
    @Test
    func ordinaryBindingUsesDeclaredGenericReducerSignatures() throws {
        let context = try kirContext(from: """
        import kotlin.collections.runningReduceIndexed as indexedHistory
        import kotlin.collections.runningReduceIndexed
        fun ordinary(values: Iterable<Int>): List<Number> =
            values.runningReduce(operation = { acc: Number, x: Int -> acc.toDouble() + x })
        fun explicit(values: Iterable<Int>, operation: (Number, Int) -> Number): List<Number> =
            values.runningReduce<Number, Int>(operation = operation)
        fun nullable(values: Iterable<Int?>, operation: (Int, Int?, Int?) -> Int?): List<Int?> =
            values.indexedHistory<Int?, Int?>(operation = operation)
        fun safe(values: Iterable<Int>?, operation: (Int, Number, Int) -> Number): List<Number>? =
            values?.runningReduceIndexed(operation = operation)
        fun Iterable<Int>.runningReduce(sentinel: String): String = sentinel
        fun lexical(values: Iterable<Int>): String = values.runningReduce(sentinel = "local")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let iterable = try #require(context.symbol("kotlin.collections.Iterable"))
        var declarationCalls = 0
        var lexicalCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let arguments: [CallArgument]
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, args, site), let .safeMemberCall(_, member, _, args, site):
                (name, arguments, range) = (member, args, site)
            default:
                continue
            }
            guard ["runningReduce", "runningReduceIndexed", "indexedHistory"].contains(context.interner.resolve(name)),
                  context.sourceManager.origin(of: range.start.file) == .user else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(binding.parameterMapping == [0: 0])
            if arguments[0].label.map(context.interner.resolve) == "sentinel" {
                #expect(callee.fqName.map(context.interner.resolve) == ["runningReduce"])
                lexicalCalls += 1
                continue
            }
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a declared Iterable receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == iterable)
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(callee.fqName.dropLast().map(context.interner.resolve) == ["kotlin", "collections"])
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arguments[0].expr))
            declarationCalls += 1
        }
        #expect(declarationCalls == 4)
        #expect(lexicalCalls == 1)
    }

    @Test
    func rejectsWrongLabelInsteadOfFabricatingBinding() throws {
        _ = try semaContext(from: """
        fun invalid(values: Iterable<Int>) =
            values.runningReduce(other = { acc: Int, x: Int -> acc + x })
        """, expecting: [.error("KSWIFTK-SEMA-0002", containing: "overload", count: 1)],
        includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func noStdlibDoesNotFabricateRunningReducers() throws {
        _ = try semaContext(from: """
        fun plain(values: Iterable<Int>) =
            values.runningReduce { acc: Int, x: Int -> acc + x }
        fun indexed(values: Iterable<Int>) =
            values.runningReduceIndexed { i: Int, acc: Int, x: Int -> i + acc + x }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member", count: 2)])
    }
}

@Suite
struct ListRunningReduceGenericDeclarationTests {
    @Test
    func declaredListReducersSeparateTheAccumulatorFromTheElement() throws {
        let context = try kirContext(from: """
        import kotlin.collections.runningReduce as reduceWithHistory
        import kotlin.collections.runningReduceIndexed as reduceIndexedWithHistory

        fun widened(values: List<Int>): List<Number> =
            values.reduceWithHistory { acc: Number, value: Int -> acc.toDouble() + value }

        fun direct(values: List<Int>): List<Number> =
            values.runningReduce(operation = { acc: Number, value: Int -> acc.toDouble() + value })

        fun indexed(values: List<Int>, operation: (Int, Number, Int) -> Number): List<Number> =
            values.reduceIndexedWithHistory(operation = operation)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ["reduceWithHistory", "reduceIndexedWithHistory", "runningReduce"].contains(context.interner.resolve(name))
        }
        #expect(calls.count == 3)
        let list = try #require(context.symbol("kotlin.collections.List"))
        let number = try #require(context.symbol("kotlin.Number"))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the declared List receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == list)
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
            let accumulator = try #require(binding.substitutedTypeArguments.first)
            guard case let .classType(nominalAccumulator) = sema.types.kind(of: accumulator) else {
                Issue.record("Expected the widened Number accumulator"); continue
            }
            #expect(nominalAccumulator.classSymbol == number)
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}
