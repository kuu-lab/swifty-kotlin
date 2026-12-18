#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing

extension JVMBackendTests {

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func localFunctionCapturesKeepReceiversAndSharedCell(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11(
                """
                class Base(val offset: Int)

                context(base: Base)
                fun Int.counter(): (Int) -> Int {
                    var total = 0
                    fun add(delta: Int): Int {
                        total += delta
                        return base.offset + this@counter + total
                    }
                    println(add(1))
                    return ::add
                }

                fun main() {
                    val count = with(Base(10)) { 20.counter() }
                    println(count(2))
                    println(count(3))
                }
                """,
                expected: "31\n33\n36\n",
                mode: mode,
                root: root
            )
        }
    }
}
#endif
