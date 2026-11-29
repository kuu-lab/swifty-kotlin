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
    func innerClassReadsInheritedOuterPropertyReceiver() throws {
        try assertJVM("""
        open class Base(val count: Int)

        class Outer : Base(7) {
            inner class Inner {
                fun read(): Int = count
            }
        }

        fun main() {
            println(Outer().Inner().read())
        }
        """, "7\n")
    }
}
#endif
