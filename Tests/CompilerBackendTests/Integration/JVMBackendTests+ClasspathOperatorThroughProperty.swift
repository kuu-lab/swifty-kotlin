#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedKotlinOperatorGetKeepsSingleModifier() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            class Indexed<T>(val value: T) {
                operator fun get(index: Int): T = value
            }

            interface IndexedView<T> {
                operator fun get(index: Int): T
            }

            class IndexedImpl<T>(val value: T) : IndexedView<T> {
                override operator fun get(index: Int): T = value
            }

            fun makeIndexed(): Indexed<String> = Indexed("class")
            fun makeView(): IndexedView<String> = IndexedImpl("interface")
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.makeIndexed
            import fixture.makeView
            fun main() {
                println(makeIndexed()[0])
                println(makeView()[0])
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "class\ninterface\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinOperatorIteratorKeepsSingleModifier() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            class Bag<T>(private val items: List<T>) : Iterable<T> {
                override operator fun iterator(): Iterator<T> = items.iterator()
            }

            class MutableBag<T>(private val items: MutableList<T>) : MutableIterable<T> {
                override operator fun iterator(): MutableIterator<T> = items.iterator()
            }

            fun makeBag(): Bag<String> = Bag(listOf("a", "b"))
            fun makeMutableBag(): MutableBag<String> = MutableBag(mutableListOf("c"))
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.makeBag
            import fixture.makeMutableBag
            fun main() {
                for (item in makeBag()) println(item)
                for (item in makeMutableBag()) println(item)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "a\nb\nc\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinInterfacePropertiesCanBeOverridden() throws {
        try withWorkspace { root in
            let provider = """
            package fixture
            interface BuildConfig {
                val debugBuild: Boolean
                val versionName: String
            }
            fun format(config: BuildConfig) = "${config.versionName}/${config.debugBuild}"
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let result = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(result.exitCode == 0, "\(result.stderr)")
            let source = """
            import fixture.BuildConfig
            import fixture.format
            class AppConfig : BuildConfig {
                override val debugBuild: Boolean = true
                override val versionName: String = "dev"
            }
            fun main() { println(format(AppConfig())) }
            """
            let stdlib = try ownStdlibLibrary()
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "dev/true\n")
        }
    }
}
#endif
