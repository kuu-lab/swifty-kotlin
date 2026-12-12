#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func implicitMemberExtensionPrefersTheBoundReceiverOverTheFunctionReceiver(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Receiver(val rank: Int)
            class Owner(val base: Int) {
                fun Receiver.mark(): Int = rank * 10 + base
                fun Receiver.nested(): Int = with(Receiver(3)) { mark() }
                fun Receiver.direct(): Int = mark()
                fun run(other: Receiver) {
                    println(other.nested())
                    println(other.direct())
                }
            }
            fun main() { Owner(1).run(Receiver(2)) }
            """, expected: "31\n21\n", mode: mode, root: root)
        }
    }
}
#endif
