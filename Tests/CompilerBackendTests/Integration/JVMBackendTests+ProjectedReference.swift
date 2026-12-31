#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func directProjectedGenericCallableReferences(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
                class Box<T>(val value: T) { fun get(): T = value }
                fun main() {
                    val star = Box<*>::get
                    val projected = Box<out CharSequence>::get
                    val box = Box<String>("x")
                    println(star(box))
                    println(projected(box))
                }
                """, expected: "x\nx\n", mode: mode, root: root, useOfficialClasspath: true)
        }
    }
}
#endif
