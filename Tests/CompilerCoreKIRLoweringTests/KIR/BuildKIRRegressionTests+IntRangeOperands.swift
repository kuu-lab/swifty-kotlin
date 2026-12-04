#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testBuildKIRKeepsCustomRangeToCallInIntRangeForLoop() throws {
        let ranges = """
        package kotlin.ranges

        class IntRange(val first: Int, val last: Int) {
            operator fun iterator(): RangeIterator = RangeIterator()
        }

        class RangeIterator {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 0
        }
        """
        let source = """
        import kotlin.ranges.IntRange

        operator fun Int.rangeTo(end: String): IntRange = IntRange(3, 5)

        fun iterate(start: Int, end: String) {
            for (item in start..end) {}
        }
        """
        let ctx = try kirContext(from: [ranges, source], includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "iterate", in: module, interner: ctx.interner)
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
