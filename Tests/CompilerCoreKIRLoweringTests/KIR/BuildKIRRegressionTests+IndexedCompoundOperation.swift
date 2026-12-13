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
        let conversion = try #require(customCallees.firstIndex(of: "__kk_float_to_double_bits"))
        let multiply = try #require(customCallees.firstIndex(of: "kk_op_dmul"))
        let setter = try #require(customCallees.firstIndex(of: "set"))
        #expect(conversion < multiply && multiply < setter)

        let mixed = try findKIRFunctionBody(named: "mixedArray", in: module, interner: ctx.interner)
        let mixedCallees = extractCallees(from: mixed, interner: ctx.interner)
        let intToDouble = try #require(mixedCallees.firstIndex(of: "kk_int_to_double_bits"))
        let doubleAdd = try #require(mixedCallees.firstIndex(of: "kk_op_dadd"))
        let longToFloat = try #require(mixedCallees.firstIndex(of: "kk_long_to_float"))
        let floatMultiply = try #require(mixedCallees.firstIndex(of: "kk_op_fmul"))
        #expect(intToDouble < doubleAdd && longToFloat < floatMultiply)
        #expect(mixedCallees.count(where: { $0 == "kk_int_to_double_bits" }) == 1)

        let arrays = try findKIRFunctionBody(named: "arrayOps", in: module, interner: ctx.interner)
        let arrayCallees = extractCallees(from: arrays, interner: ctx.interner)
        #expect(arrayCallees.contains("kk_op_udiv"))
        #expect(arrayCallees.contains("kk_op_urem"))
        let add = try #require(arrayCallees.lastIndex(of: "kk_op_add"))
        let wrap = try #require(arrayCallees.lastIndex(of: "kk_int_to_byte"))
        let store = try #require(arrayCallees.lastIndex(of: "kk_array_set"))
        #expect(add < wrap && wrap < store)
    }
}
#endif
