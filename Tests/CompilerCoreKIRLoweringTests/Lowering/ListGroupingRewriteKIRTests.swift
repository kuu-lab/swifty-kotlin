#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ListGroupingRewriteKIRTests {
    private static let source = """
    fun main() {
        val values = listOf(1, 2, 3, 4, 5)
        val modulus = 2
        val offset = 100
        val groupedSingleNoCapture = values.groupBy { it % 2 }
        val groupedSingleCapture = values.groupBy { it % modulus }
        val groupedDualNoCapture = values.groupBy({ it % 2 }, { it * 10 })
        val groupedDualCapture = values.groupBy({ it % modulus }, { it + offset })
        val associatedSingleNoCapture = values.associateBy { it % 2 }
        val associatedSingleCapture = values.associateBy { it % modulus }
        val associatedDualNoCapture = values.associateBy({ it % 2 }, { it * 10 })
        val associatedDualCapture = values.associateBy({ it % modulus }, { it + offset })
        val empty = emptyList<Int>()
        val emptyGroupedSingle = empty.groupBy { it % 2 }
        val emptyGroupedDual = empty.groupBy({ it % modulus }, { it + offset })
        val emptyAssociatedSingle = empty.associateBy { it % 2 }
        val emptyAssociatedDual = empty.associateBy({ it % modulus }, { it + offset })
    }
    """

    private static let sourceCallees = [
        "groupBy", "groupBy", "groupBy", "groupBy",
        "associateBy", "associateBy", "associateBy", "associateBy",
        "groupBy", "groupBy", "associateBy", "associateBy",
    ]

    private static let argumentCounts = [
        2, 2, 3, 3,
        2, 2, 3, 3,
        2, 3, 2, 3,
    ]

    private static func calls(
        named names: Set<String>,
        in body: [KIRInstruction],
        interner: StringInterner
    ) -> [(name: String, symbol: SymbolID?, arguments: [KIRExprID], result: KIRExprID?, index: Int)] {
        body.enumerated().compactMap { index, instruction in
            guard case let .call(symbol, callee, arguments, result, _, _, _, _) = instruction else { return nil }
            let name = interner.resolve(callee)
            guard names.contains(name) else { return nil }
            return (name, symbol, arguments, result, index)
        }
    }

    @Test
    func preservesSingleAndDualSourceSelectorsWithAndWithoutCapture() throws {
        let ctx = try kirContext(from: Self.source, moduleName: "ListGroupingRewriteKIR", includeStdlib: true)
        let initialModule = try #require(ctx.kir)
        let initialBody = try findKIRFunctionBody(named: "main", in: initialModule, interner: ctx.interner)
        let sourceCalls = Self.calls(named: Set(Self.sourceCallees), in: initialBody, interner: ctx.interner)
        #expect(sourceCalls.map(\.name) == Self.sourceCallees)

        #expect(sourceCalls.map(\.arguments.count) == Self.argumentCounts)
        let sema = try #require(ctx.sema)
        for index in sourceCalls.indices {
            let call = sourceCalls[index]
            let symbol = try #require(call.symbol)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            let dualSelector = call.arguments.count == 3
            let selectorPositions = dualSelector ? [1, 2] : [1]
            let captures = index % 2 == 1
            for position in selectorPositions {
                let callable = initialModule.arena.callableValueInfo(for: call.arguments[position])
                #expect((callable?.captureArguments.isEmpty ?? true) == !captures)
            }
        }

        let module = try runCollectionLiteralPassOnly(ctx)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let loweredCalls = Self.calls(named: Set(Self.sourceCallees), in: body, interner: ctx.interner)
        #expect(loweredCalls.map(\.name) == Self.sourceCallees)
        #expect(loweredCalls.map(\.arguments) == sourceCalls.map(\.arguments))
    }
}
#endif
