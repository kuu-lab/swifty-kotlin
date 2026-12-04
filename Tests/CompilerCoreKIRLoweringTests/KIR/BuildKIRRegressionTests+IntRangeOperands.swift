#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testBuildKIRKeepsCustomRangeToCallInIntRangeForLoop() throws {
        let ctx = try kirContext(from: """
        operator fun Int.rangeTo(end: String): IntRange = 3..5

        fun sum(start: Int, end: String): Int {
            var total = 0
            for (item in start..end) { total += item }
            return total
        }
        """)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "sum", in: module, interner: ctx.interner)
        let rangeToCalls = kirCalls(in: body).filter { $0.callee == ctx.interner.intern("rangeTo") }
        let startCalls = kirCalls(to: .rangeFirst, in: body, interner: ctx.interner)
        let endCalls = kirCalls(to: .rangeLast, in: body, interner: ctx.interner)
        #expect(rangeToCalls.count == 1)
        #expect(startCalls.count == 1)
        #expect(endCalls.count == 1)
        let rangeTo = try #require(rangeToCalls.first)
        let start = try #require(startCalls.first)
        let end = try #require(endCalls.first)
        let range = try #require(rangeTo.result)

        #expect(start.arguments == [range])
        #expect(end.arguments == [range])
        #expect(rangeTo.index < start.index)
        #expect(rangeTo.index < end.index)
        #expect(extractCallees(from: body, interner: ctx.interner).contains(runtimeCallee(.intRangeInductionLe)))
    }
}
#endif
