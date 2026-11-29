#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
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
