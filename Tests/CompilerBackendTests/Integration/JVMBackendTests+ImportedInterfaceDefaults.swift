#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func implementsImportedKotlinInterfaceDefaults() throws {
        try withWorkspace { root in
            try """
            package dependency

            interface Options {
                val label: String get() = "option"
                fun describe(value: String): String = label + " " + value
            }

            interface Detailed : Options
            """.write(to: root.appendingPathComponent("Defaults.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-jvm-default=disable", "Defaults.kt", "-d", "defaults.jar"], root: root)
            let dependency = root.appendingPathComponent("defaults.jar").path
            try assertJVMOutputInWorkspace(
                """
            import dependency.Detailed
            import dependency.Options

            interface Local : Detailed
            class Inherited : Local
            class Customized : Local {
                override val label = "custom"
                override fun describe(value: String): String = label + "=" + value
            }

            fun main() {
                val inherited: Options = Inherited()
                println(inherited.label)
                println(inherited.describe("value"))
                val customized: Options = Customized()
                println(customized.describe("value"))
            }
            """,
                root: root,
                expected: "option\noption value\ncustom=value\n",
                classpath: [dependency],
                runtimeClasspath: m11Runtime().components(separatedBy: ":"),
                useJarLauncher: false
            )
        }
    }
}
#endif
