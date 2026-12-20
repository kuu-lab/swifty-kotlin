#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension BuildKIRRegressionTests {
    @Test func testIndexedBuiltinCompoundOperationsEmitPlannedCalls() throws {
        let ctx = try kirContext(from: """
        class Slots {
            operator fun get(index: Int): Double = 2.5
            operator fun set(index: Int, value: Double) {}
        }

        fun custom(slots: Slots, value: Float) {
            slots[0] *= value
        }

        fun mixedArray(doubles: DoubleArray, floats: Array<Float>, int: Int, long: Long) {
            doubles[0] += int
            floats[0] *= long
            doubles[0]++
        }

        fun arrayOps(unsigned: UIntArray, bytes: ByteArray) {
            unsigned[0] /= 2u
            unsigned[0] %= 3u
            bytes[0]++
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let custom = try findKIRFunctionBody(named: "custom", in: module, interner: ctx.interner)
        let customCallees = extractCallees(from: custom, interner: ctx.interner)
        let getter = try #require(customCallees.firstIndex(of: "get"))
        let setter = try #require(customCallees.firstIndex(of: "set"))
        #expect(getter < setter)
        #expect(customCallees.count(where: { $0 == "get" }) == 1)
        #expect(customCallees.count(where: { $0 == "set" }) == 1)
        _ = try findKIRFunctionBody(named: "mixedArray", in: module, interner: ctx.interner)
        _ = try findKIRFunctionBody(named: "arrayOps", in: module, interner: ctx.interner)
    }
}
#endif
