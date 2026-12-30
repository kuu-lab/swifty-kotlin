#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedConstructorsKeepKotlinParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture

            interface Qualifier
            class Item(val qualifiers: Set<Qualifier>, val path: String, vararg val tags: String)
            class Box<T>(val values: List<T>, val fallback: T?)
            """.write(to: root.appendingPathComponent("Item.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("item.jar")
            let compiled = try jvmTool("kotlinc", ["Item.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import fixture.Box
            import fixture.Item

            fun main() {
                val item = Item(setOf(), "path", "a", "b")
                val box = Box(listOf(1, 2), null)
                println(item.path + item.qualifiers.size + item.tags.size + box.values.size)
            }
            """
            let classpath = [library.path, own.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "path022\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathNonInlineContextLambdaParameterKeepsItsContext() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            class Token(val value: String)
            context(token: Token)
            fun read(): String = token.value
            fun <A, R> runWith(value: A, action: context(A) () -> R): R = action(value)
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import api.Token
            import api.read
            import api.runWith
            fun main() {
                println(runWith(Token("plain")) { read() })
            }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "plain\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedCoroutineSingletonUsesDependencyInstance() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package kotlinx.coroutines
            import kotlin.coroutines.AbstractCoroutineContextElement
            import kotlin.coroutines.CoroutineContext
            object FixtureKey : CoroutineContext.Key<NonCancellable>
            object NonCancellable : AbstractCoroutineContextElement(FixtureKey) {
                override fun toString(): String = "dependency instance"
            }
            open class FixtureLoop : AbstractCoroutineContextElement(FixtureKey) {
                val isActive: Boolean get() = false
            }
            val CoroutineContext.isActive: Boolean get() = true
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let index = try JVMClasspathIndex.load([library.path])
            let getter = try #require(CoroutineClasspathLibrary.contextIsActive.select(in: index))
            #expect(getter.owner == "kotlinx/coroutines/ProviderKt")
            #expect(getter.descriptor == "(Lkotlin/coroutines/CoroutineContext;)Z")
            let classpath = [library.path, own.path]
            let source = """
            import kotlin.coroutines.CoroutineContext
            import kotlinx.coroutines.FixtureLoop
            import kotlinx.coroutines.NonCancellable
            import kotlinx.coroutines.isActive
            fun main() {
                val context: CoroutineContext = NonCancellable
                println(context.toString())
                println(context.isActive)
                println(FixtureLoop().isActive)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "dependency instance\ntrue\nfalse\n")
        }
    }
}
#endif
