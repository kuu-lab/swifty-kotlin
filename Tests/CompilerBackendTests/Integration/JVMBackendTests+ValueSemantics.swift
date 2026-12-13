#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func valueClassGeneratedSemanticsUseCarrierPolicies(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            @JvmInline value class F(val value: Float)
            @JvmInline value class D(val value: Double)
            @JvmInline value class Items(val value: Array<String>)
            @JvmInline value class Numbers(val value: IntArray)
            @JvmInline value class Custom(val value: Int) {
                override fun toString(): String = "custom(" + value + ")"
            }
            fun main() {
                val negativeFloat: Any = F(-0.0f)
                val negativeDouble: Any = D(-0.0)
                val floatBox: Any = F(1.5f)
                val items: Any = Items(arrayOf("a", "b"))
                val numbers: Any = Numbers(intArrayOf(1, 2))
                val custom: Any = Custom(3)
                println(negativeFloat == F(0.0f))
                println(negativeDouble == D(0.0))
                println(floatBox.hashCode())
                println(items)
                println(items.hashCode())
                println(numbers)
                println(numbers.hashCode())
                println(custom)
            }
            """, expected: "false\nfalse\n1069547520\nItems(value=[a, b])\n4066\nNumbers(value=[1, 2])\n994\ncustom(3)\n", mode: mode, root: root)
        }
    }
}
#endif
