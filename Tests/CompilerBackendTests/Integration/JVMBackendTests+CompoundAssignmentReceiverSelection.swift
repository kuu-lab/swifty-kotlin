#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func localCompoundAssignmentShadowingPropertyUsesMemberExtensionReceiver() throws {
        try assertJVM("""
        class Bucket(var value: Int = 0)

        class Outer {
            operator fun Bucket.plusAssign(amount: Int) { value += amount }

            inner class Inner {
                val items = Bucket()

                fun run(): Int {
                    val items = Bucket()
                    items += 1
                    return items.value
                }

                fun runProperty(): Int {
                    items += 2
                    return items.value
                }
            }
        }

        fun main() {
            println(Outer().Inner().run())
            println(Outer().Inner().runProperty())
        }
        """, "1\n2\n")
    }

    @Test
    func nestedWithUsesOuterMemberExtensionOperatorReceiver() throws {
        try assertJVM("""
        class Bucket(var value: Int = 0)
        class Ops {
            operator fun Bucket.plusAssign(amount: Int) { value += amount }
            operator fun Bucket.inc(): Bucket { value += 1; return this }
        }
        class Other

        fun main() {
            with(Ops()) {
                with(Other()) {
                    var items = Bucket()
                    items += 1
                    items++
                    println(items.value)
                }
            }
        }
        """, "2\n")
    }

    @Test
    func compoundAssignmentUsesNearestPropertyReceiverAndOuterOperatorReceiver() throws {
        try assertJVM("""
        class Bucket(var value: Int = 0)
        open class Base(val items: Bucket)

        class Outer : Base(Bucket()) {
            operator fun Bucket.plusAssign(amount: Int) { value += amount }

            inner class Inner : Base(Bucket()) {
                fun update() { items += 1 }
            }
        }

        fun main() {
            val outer = Outer()
            val inner = outer.Inner()
            inner.update()
            println(outer.items.value)
            println(inner.items.value)
        }
        """, "0\n1\n")
    }
}
#endif
