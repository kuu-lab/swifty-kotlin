#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: ["composeCollectionABI", "coroutineInterceptionABI", "mutablePropertyReferenceABI"])
    func precompiledComposeRuntimeContractsUseRepositoryStdlib(_ name: String) throws {
        let library = try ownStdlibLibrary()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib/\(name).kt")
        try withWorkspace { root in
            let artifact = root.appendingPathComponent("app.jar")
            _ = try jvmTool("kotlinc", ["-no-reflect", "-Xjdk-release=8", "-jvm-default=disable", fixture.path, "-d", artifact.path], root: root)
            let facade = name.prefix(1).uppercased() + name.dropFirst() + "Kt"
            let result = try java(["-Xverify:all", "-cp", artifact.path + ":" + library.path, facade])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "ok\n")
        }
    }

    @Test
    func repositoryDequeIsAvailableToJVMSource() throws {
        let library = try ownStdlibLibrary()
        let source = """
            fun main() {
                val queue = ArrayDeque<String>()
                queue.addLast("right")
                queue.addFirst("left")
                val list: MutableList<String> = queue
                println(queue.removeFirst())
                println(list.removeAt(0))
            }
            """
        try assertJVMOutput(source, expected: "left\nright\n", moduleName: "M22", inputName: "Deque.kt", classpath: [library.path], mainClass: "DequeKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func composeViewContentIsDeclaredOnceWhenKotlinMetadataIsPresent() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let runtime = try composeJVMFixture(root, stdlib: own)
            let source = """
            package androidx.compose.ui.platform
            import androidx.compose.runtime.Composable
            import androidx.compose.runtime.Composer
            import fixture.Bridge

            class ComposeView {
                fun setContent(content: @Composable (Composer, Int) -> Unit) {
                    content(Bridge.COMPOSER, 0)
                }
            }
            """
            try source.write(to: root.appendingPathComponent("ComposeView.kt"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("view.jar").path
            let producer = try jvmTool(
                "kotlinc", ["ComposeView.kt", "-classpath", runtime.path, "-d", classes], root: root
            )
            try #require(producer.exitCode == 0, "\(producer.stderr)")
            let classpath = [classes, runtime.path, own.path]
            let consumer = """
            import androidx.compose.ui.platform.ComposeView

            fun main() { ComposeView().setContent { println("content") } }
            """
            let (_, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", consumer)], name: "app.jar", classpath: classpath
            )
            #expect(exit == 0, "\(diagnostics.map(\.message))")
        }
    }
}

extension JVMBackendTests {
    @Test
    func compoundAssignmentUsesNearestPropertyReceiverAndOuterOperatorReceiver() throws {
        try assertJVM("""
        class Bucket(var value: Int = 0)
        open class Base(val items: Bucket)

        class Outer : Base(Bucket()) {
            operator fun Bucket.plusAssign(amount: Int) { value += amount }

            inner class Inner : Base(Bucket()) {
                fun update() { items += 1 }
            }
        }

        fun main() {
            val outer = Outer()
            val inner = outer.Inner()
            inner.update()
            println(outer.items.value)
            println(inner.items.value)
        }
        """, "0\n1\n")
    }
}
#endif
