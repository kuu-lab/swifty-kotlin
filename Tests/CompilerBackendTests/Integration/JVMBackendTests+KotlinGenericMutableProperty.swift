#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kotlinClasspathRetainsGenericMutablePropertyAccessors() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let library = """
            package fixture
            fun group(): Group = Group(listOf("start"))
            class Group(var values: List<String>) {
                var readOnlyHere: List<String> = listOf("fixed")
                    private set
            }
            """
            try library.write(to: root.appendingPathComponent("Group.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["Group.kt", "-jvm-target", "1.8", "-d", "dependency.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let dependency = root.appendingPathComponent("dependency.jar")
            let main = """
            import fixture.group
            fun main() {
                val group = group()
                println(group.values.first().uppercase())
                group.values = listOf("next")
                println(group.values.first().uppercase())
                println(group.readOnlyHere.first().uppercase())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", main)], classpath: [dependency.path, stdlib.path], expected: "START\nNEXT\nFIXED\n")
        }
    }
}
#endif
