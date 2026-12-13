#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedJavaEnumUsesPhysicalValuesAndValueOf() throws {
        try withWorkspace { root in
            try """
            package fixture;
            enum Topic { NONE, HARDWARE }
            """.write(to: root.appendingPathComponent("Topic.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Topic.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            package fixture
                            fun main() {
                                println(Topic.values().size)
                                println(Topic.valueOf("HARDWARE") == Topic.HARDWARE)
                                println(Topic.values()[0] == Topic.NONE)
                            }
                            """,
                root: root,
                expected: "2\ntrue\ntrue\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [classes],
                mainClass: "fixture.MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}
#endif
