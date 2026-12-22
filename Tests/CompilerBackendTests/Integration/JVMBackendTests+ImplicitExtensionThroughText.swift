#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func implicitJavaClassUsesTheActiveReceiver() throws {
        let source = """
        class Inspector {
            fun direct() = javaClass.simpleName
            fun sameClass() = javaClass == this.javaClass
            fun String.extension() = javaClass.simpleName
            fun wrapped() = "text".extension()
            fun shadowed(): String {
                val javaClass = "local"
                return javaClass
            }
        }
        fun main() {
            val inspector = Inspector()
            println(inspector.direct())
            println(inspector.sameClass())
            println(inspector.wrapped())
            println(inspector.shadowed())
        }
        """
        try assertJVMOutput(source, expected: "Inspector\ntrue\nString\nlocal\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
}
#endif
