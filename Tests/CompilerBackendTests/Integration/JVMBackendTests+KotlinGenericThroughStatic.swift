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

extension JVMBackendTests {
    @Test
    func importedKotlinObjectPropertiesUseTheirStaticGetterSignatures() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            object Dispatchers {
                @JvmStatic val IO: String get() = "io"
                @JvmStatic @get:JvmName("readDefault") val Default: String? get() = null
                @JvmStatic fun getLookalike(): String = "method"
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Dispatchers
            fun main() {
                println(Dispatchers.IO)
                println(Dispatchers.Default ?: "fallback")
                println(Dispatchers.getLookalike())
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "io\nfallback\nmethod\n")

            let (_, rejected, errors) = try m22Build(
                root: root, sources: [("Missing.kt", "import api.Dispatchers\nfun invalid() = Dispatchers.lookalike")],
                name: "missing.jar", classpath: classpath
            )
            #expect(rejected != 0)
            #expect(errors.contains { $0.message.contains("Unresolved member function 'lookalike'") })
        }
    }
}
#endif
