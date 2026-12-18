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
        #expect(rangeToCalls.count == 1)
        let rangeTo = try #require(rangeToCalls.first)
        let range = try #require(rangeTo.result)
        let boundReads = kirCalls(in: body).filter { call in
            call.index > rangeTo.index && call.arguments == [range] && call.result != nil
        }
        #expect(boundReads.count == 2)
        #expect(Set(boundReads.compactMap(\.result)).count == 2)
    }
}
#endif
