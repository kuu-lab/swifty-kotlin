#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinClassesRetainDeclarationSiteVariance() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture
            class Carrier<out T>(val value: T)
            interface Reads<out T> { fun read(): Carrier<T> }
            fun readString(): Reads<String> = object : Reads<String> {
                override fun read(): Carrier<String> = Carrier("value")
            }
            """.write(to: root.appendingPathComponent("Covariance.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar").path
            let compiled = try jvmTool("kotlinc", ["Covariance.kt", "-d", dependency], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Reads
            import fixture.readString
            fun main() {
                val reader: Reads<Any> = readString()
                println(reader.read().value)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "value\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedCompanionsKeepSuperclassAndNestedClass() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture
            open class Base { fun inherited(value: Int): Int = value + 1 }
            class Logger {
                companion object : Base() {
                    class Factory { fun label(): String = "nested" }
                }
            }
            """.write(to: root.appendingPathComponent("Companions.kt"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency.jar").path
            let compiled = try jvmTool("kotlinc", ["Companions.kt", "-d", dependency], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [dependency, library.path]
            let source = """
            import fixture.Logger
            import fixture.Logger.Companion.Factory
            fun main() {
                println(Logger.inherited(6))
                println(Factory().label())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "7\nnested\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedContextFunctionsKeepTopLevelAndFacadeCallsAligned() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            @file:JvmName("ContextApi")
            package fixture

            context(prefix: String)
            fun append(suffix: String): String = prefix + suffix

            context(prefix: String)
            fun Int.appendNumber(suffix: String): String = prefix + this.toString() + suffix
            """
            try provider.write(to: root.appendingPathComponent("ContextApi.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["-Xcontext-parameters", "ContextApi.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
                import fixture.ContextApi
                import fixture.append
                import fixture.appendNumber

                fun main() {
                    println(with("top-") { append("level") })
                    println(ContextApi.append("facade-", "member"))
                    println(with("extension-") { 7.appendNumber("-implicit") })
                    println(ContextApi.appendNumber("facade-", 8, "-explicit"))
                }
                """
            let classpath = [library.path, own.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "top-level\nfacade-member\nextension-7-implicit\nfacade-8-explicit\n")
        }
    }
}
#endif
