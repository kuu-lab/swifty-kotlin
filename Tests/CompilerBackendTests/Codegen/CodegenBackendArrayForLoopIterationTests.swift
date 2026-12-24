@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendArrayForLoopIterationTests {

    @Test
    func testByteArrayForLoopLowersToIndexBasedLoopNotRangeIterator() throws {
        let source = """
        fun main() {
            for (b in "HI".encodeToByteArray()) {
                println(b)
            }
        }
        """
        let ctx = try loweringContext(from: source, includeStdlib: true)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(!callees.contains(try runtimeABICallee("range_iterator")), "array for-loop must not use __kk_range_iterator, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_hasNext")), "array for-loop must not use __kk_range_hasNext, got: \(callees)")
        #expect(!callees.contains(try runtimeABICallee("range_next")), "array for-loop must not use __kk_range_next, got: \(callees)")
    }
}

#endif
