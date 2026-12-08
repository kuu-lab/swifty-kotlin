#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func concreteJavaMapDefaultUsesItsKotlinExtensionContract() throws {
        let source = """
        import java.util.HashMap
        fun main() {
            val map = HashMap<Int, String>()
            map.put(1, "stored")
            println(map.getOrElse(1, { "unexpected" }))
            println(map.getOrElse(2, { "missing" }))
        }
        """
        try assertJVMOutput(source, expected: "stored\nmissing\n", moduleName: "M22", inputName: "Main.kt", mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}
#endif
