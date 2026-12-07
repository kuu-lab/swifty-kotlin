#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaGenericOverloadsContextualizeEmptyCollectionFactories() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Tools {
                public static <T> T copy(T value) { return value; }
                public static <T> T copy(Class<T> token) { return null; }
            }
            """.write(to: root.appendingPathComponent("Tools.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let result = try jvmTool("javac", ["--release", "8", "-d", classes, "Tools.java"], root: root)
            try #require(result.exitCode == 0, "\(result.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Tools.*
                            fun main() {
                                val map: Map<Int, String> = copy(mutableMapOf())
                                val list: List<String> = copy(listOf())
                                val type: String? = copy(String::class.java)
                                println(map.size)
                                println(list.size)
                                println(type)
                            }
                            """,
                root: root,
                expected: "0\n0\nnull\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}
#endif
