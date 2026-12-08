#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibAnyConstructorBuildsJavaLangObject(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        class Holder(val owner: Any?) {
            fun ownedBy(candidate: Any): Boolean = owner == candidate
        }
        fun same(left: Any?, right: Any): Boolean = left == right
        fun main() {
            val first = Any()
            val second = Any()
            println(first == second)
            println(same(first, first))
            println(same(null, Any()))
            println(Holder(first).ownedBy(first))
            println(Holder(null).ownedBy(Any()))
            println(first.hashCode() == first.hashCode())
            println(listOf<Any>(Any(), "s").size)
        }
        """,
            expected: "false\ntrue\nfalse\ntrue\nfalse\ntrue\n2\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
