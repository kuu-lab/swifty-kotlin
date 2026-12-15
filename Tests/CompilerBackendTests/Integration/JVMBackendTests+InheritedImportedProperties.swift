#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedClassImplementsKotlinInterfaceProperties() throws {
        try withWorkspace { root in
            let dependency = root.appendingPathComponent("provider.jar")
            let source = """
            package fixture
            interface Properties { val text: String }
            class Implementation : Properties { override val text = "implementation" }
            """
            try source.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let built = try jvmTool("kotlinc", ["Provider.kt", "-d", dependency.path], root: root)
            try #require(built.exitCode == 0, "\(built.stderr)")
            let consumer = """
            import fixture.Implementation
            import fixture.Properties
            fun main() {
                val concrete = Implementation()
                val abstract: Properties = concrete
                println(concrete.text)
                println(abstract.text)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", consumer)], classpath: [dependency.path], expected: "implementation\nimplementation\n")
        }
    }
}
#endif
