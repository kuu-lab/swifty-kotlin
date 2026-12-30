@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallSupportConstantEmissionTests {
    @Test
    func defaultAndSpreadCallsRetainTheExpectedInstructions() throws {
        let context = try kirContext(from: """
        fun defaults(a: Int = 1, b: String = "b"): String = "$a:$b"
        fun defaultCall(): String = defaults(b = "x")
        fun local(n: Int): Int {
            fun captured(x: Int = n): Int = x + n
            return captured()
        }
        inline fun <reified T> reifiedDefault(x: Int = 2): Int = x
        fun reifiedCall(): Int = reifiedDefault<String>()
        open class Base {
            open fun choose(x: Int = 3): Int = x
        }
        class Child : Base() {
            override fun choose(x: Int): Int = x + 1
            fun explicitSuper(): Int = super.choose(5)
        }
        fun virtualCall(x: Base): Int = x.choose()
        fun words(vararg x: String): Int = x.size
        fun ints(vararg x: Int): Int = x.size
        fun packed(): Int = words("a", "b")
        fun empty(): Int = words()
        fun spread(a: Array<String>): Int = words("a", *a, "z")
        fun allSpread(a: IntArray,b: IntArray): Int = ints(*a,*b)
        fun packedInts(): Int = ints(1, 2, 3)
        fun mixedInts(a: IntArray): Int = ints(1,*a,2)
        context(prefix: String)
        fun contextual(x: Int = 1): String = "$prefix:$x"
        context(prefix: String)
        fun callContext(): String = contextual()
        """, includeStdlib: false)
        let module = try #require(context.kir)
        func calls(_ name: String) throws -> [String] {
            extractCallees(
                from: try findKIRFunctionBody(named: name, in: module, interner: context.interner),
                interner: context.interner
            )
        }
        for (name, masks) in [
            ("defaults$default", 2), ("captured$default", 1),
            ("reifiedDefault$default", 1), ("choose$default", 2),
            ("contextual$default", 1)
        ] {
            #expect(try calls(name).filter { $0 == "kk_bitwise_and" }.count == masks)
        }
        for (name, stores, concat) in [
            ("packed", 2, 0), ("empty", 0, 0), ("packedInts", 3, 0),
            ("spread", 6, 1), ("allSpread", 4, 1), ("mixedInts", 6, 1)
        ] {
            let callees = try calls(name)
            #expect(callees.filter { $0 == "kk_array_new" }.count == 1)
            #expect(callees.filter { $0 == "kk_array_set" }.count == stores)
            #expect(callees.filter { $0 == "kk_vararg_spread_concat" }.count == concat)
        }
    }
}
