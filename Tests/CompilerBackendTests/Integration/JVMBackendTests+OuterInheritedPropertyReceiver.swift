#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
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
