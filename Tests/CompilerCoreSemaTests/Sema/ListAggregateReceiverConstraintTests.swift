@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListAggregateReceiverConstraintTests {
    @Test
    func bareNumericListSumAndOrdinaryLexicalSumRemainAvailable() throws {
        let ctx = try semaContext(from: """
            package probe
            fun listInt(xs: List<Int>): Int = xs.sum()
            fun listLong(xs: List<Long>): Long = xs.sum()
            fun listDouble(xs: List<Double>): Double = xs.sum()
            fun safe(xs: List<Long>?): Long? = xs?.sum()
            fun List<String>.sum(): String = "own"
            fun own(xs: List<String>): String = xs.sum()
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            switch ast.arena.exprs[index] {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "sum" ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(calls.count == 5)
        #expect(calls.compactMap { sema.bindings.exprType(for: $0) } == [
            sema.types.intType, sema.types.longType, sema.types.doubleType,
            sema.types.makeNullable(sema.types.longType), sema.types.stringType,
        ])
        for id in calls.dropLast() {
            #expect(sema.bindings.callBinding(for: id) == nil)
        }
        let own = try #require(calls.last)
        let binding = try #require(sema.bindings.callBinding(for: own))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", "sum"])
        #expect(binding.parameterMapping.isEmpty)
    }

    @Test
    func bareListNumericAggregateValueArgumentsRequireAnApplicableDeclaration() throws {
        _ = try semaContext(from: """
        fun sumScalar(xs: List<Int>): Any? = xs.sum(1)
        fun sumMany(xs: List<Int>): Any? = xs.sum(1, 2)
        fun sumLambda(xs: List<Int>): Any? = xs.sum { value: Int -> value }
        fun sumSafe(xs: List<Int>?): Any? = xs?.sum(1)
        fun averageScalar(xs: List<Int>): Any? = xs.average(1)
        fun averageMany(xs: List<Int>): Any? = xs.average(1, 2)
        fun averageLambda(xs: List<Int>): Any? = xs.average { value: Int -> value }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member function", count: 7)])

        let accepted = try semaContext(from: """
        package probe
        fun List<Int>.sum(a: Int): Int = a
        fun List<Int>.sum(f: (Int) -> Int): Int = f(2)
        fun List<Int>.average(a: Int, b: Int): Int = a + b
        fun List<Int>.average(f: (Int) -> Int): Int = f(3)
        fun scalar(xs: List<Int>): Int = xs.sum(7)
        fun lambda(xs: List<Int>): Int = xs.sum { it + 1 }
        fun safe(xs: List<Int>?): Int? = xs?.sum(7)
        fun many(xs: List<Int>): Int = xs.average(1, 2)
        fun averageLambda(xs: List<Int>): Int = xs.average { it + 1 }
        """)
        let sema = try #require(accepted.sema)
        let chosen = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)?.fqName.map(accepted.interner.resolve)
        }.filter { $0 == ["probe", "sum"] || $0 == ["probe", "average"] }
        #expect(chosen.filter { $0.last == "sum" }.count == 3)
        #expect(chosen.filter { $0.last == "average" }.count == 2)
    }

    @Test(arguments: [
        "listOf(\"a\", \"b\").sum()",
        "listOf(true, false).sum()",
        "listOf(1, null).sum()",
        "listOf(\"a\", \"b\").average()",
        "listOf(true, false).average()",
        "listOf(1, null).average()",
    ])
    func requiresApplicableNumericDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func zeroArgumentAverageRejectsErasedAndUnsignedElementTypes() throws {
        let ctx = try semaContext(from: """
        fun anyList(xs: List<Any>) = xs.average()
        fun nullableAnyList(xs: List<Any?>) = xs.average()
        fun unsignedList(xs: List<UInt>) = xs.average()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let average = ["kotlin", "collections", "average"].map(ctx.interner.intern)
        #expect(!sema.bindings.callBindings.contains { expr, binding in
            guard let range = ast.arena.exprRange(expr) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
                && sema.symbols.symbol(binding.chosenCallee)?.fqName == average
        })
    }

    @Test func preservesNumericAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<String>.sum(): String = "sum:" + size
        fun List<Boolean>.average(): String = "avg:" + size
        fun ownSum(): String = listOf("a", "b").sum()
        fun ownAverage(): String = listOf(true, false).average()
        fun intSum(): Int = listOf(1, 2).sum()
        fun longSum(): Long = listOf(1L, 2L).sum()
        fun doubleAverage(): Double = listOf(1.0, 2.0).average()
        fun byteAverage(xs: List<Byte>): Double = xs.average()
        fun shortAverage(xs: List<Short>): Double = xs.average()
        fun intAverage(xs: List<Int>): Double = xs.average()
        fun longAverage(xs: List<Long>): Double = xs.average()
        fun floatAverage(xs: List<Float>): Double = xs.average()
        fun safeLongAverage(xs: List<Long>?): Double? = xs?.average()
        fun unsignedSum(): UInt = listOf(1u, 2u).sum()
        fun listReduction(values: List<Int>, operation: (Int, Int) -> Int): Int =
            values.reduce(operation = operation)
        fun collectionReduction(values: Collection<Int>): Int? =
            values.reduceOrNull(operation = { acc, x -> acc + x })
        fun iterableReduction(values: Iterable<Int>): Int =
            values.reduceIndexed(operation = { i, acc, x -> i + acc + x })
        fun setReduction(values: Set<Int>): Int? =
            values.reduceIndexedOrNull(operation = { i, acc, x -> i + acc + x })
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var reductionTargets: [String] = []
        var declaredAverageReceivers: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let args: [CallArgument]
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, member, _, arguments, sourceRange),
                 let .safeMemberCall(_, member, _, arguments, sourceRange):
                (name, args, range) = (member, arguments, sourceRange)
            default:
                continue
            }
            guard ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average", "reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"]
                    .contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let target = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            if ["sum", "average"].contains(ctx.interner.resolve(name)) {
                targets.append(target)
                if target == "kotlin.collections.average" {
                    #expect(sema.symbols.isSourceBackedSymbol(symbol.id))
                    let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                    let receiverType = try #require(signature.receiverType)
                    guard case let .classType(receiver) = sema.types.kind(of: receiverType),
                          let owner = sema.symbols.symbol(receiver.classSymbol),
                          case let .invariant(element)? = receiver.args.first
                    else {
                        Issue.record("Expected a concrete declared numeric receiver.")
                        continue
                    }
                    declaredAverageReceivers.append(ctx.interner.resolve(owner.name) + ":" + sema.types.renderType(element))
                }
            } else {
                reductionTargets.append(target)
                #expect(binding.parameterMapping == [0: 0])
                let argument = try #require(args.first?.expr)
                #expect(!sema.bindings.isCollectionHOFLambdaExpr(argument))
                let nullable = ctx.interner.resolve(name).hasSuffix("OrNull")
                let expectedType = nullable ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == expectedType)
            }
        }
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.average", "kotlin.collections.average",
            "kotlin.collections.average", "kotlin.collections.average", "kotlin.collections.average",
            "kotlin.collections.average", "kotlin.collections.sum",
            "kotlin.collections.sum", "kotlin.collections.sum",
            "probe.average", "probe.sum",
        ])
        #expect(declaredAverageReceivers.sorted() == [
            "Iterable:Byte", "Iterable:Float", "Iterable:Long", "Iterable:Long",
            "Iterable:Short", "List:Double", "List:Int",
        ])
        #expect(reductionTargets.sorted() == [
            "kotlin.collections.reduce", "kotlin.collections.reduceIndexed",
            "kotlin.collections.reduceIndexedOrNull", "kotlin.collections.reduceOrNull",
        ])
    }
}
