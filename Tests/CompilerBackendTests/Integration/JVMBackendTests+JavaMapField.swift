#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaMapFieldAcceptsReadOnlyAssignmentAndKeepsMutableReads() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Store {
                public java.util.Map<String, Integer> entries = new java.util.LinkedHashMap<>();
            }
            """.write(to: root.appendingPathComponent("Store.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Store.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Store
                            fun main() {
                                val store = Store()
                                val assigned: Map<String, Int> = mutableMapOf()
                                store.entries = assigned
                                store.entries.put("one", 1)
                                println(assigned["one"])
                            }
                            """,
                root: root,
                expected: "1\n",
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
