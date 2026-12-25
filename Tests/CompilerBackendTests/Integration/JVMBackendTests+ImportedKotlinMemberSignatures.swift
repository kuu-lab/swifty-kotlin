#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedMangledMembersKeepTheirValueParameterTypes() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline
            value class Size(val packed: Long)
            fun size(packed: Long): Size = Size(packed)
            interface Shape {
                fun outline(size: Size): String
            }
            class Box : Shape {
                override fun outline(size: Size): String = "packed:" + size.packed
                fun outline(size: Long): String = "raw:" + size
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() {
                val box = Box()
                val shape: Shape = box
                println(shape.outline(size(7L)))
                println(box.outline(size = size(8L)))
                println(box.outline(9L))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "packed:7\npacked:8\nraw:9\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedFinalKotlinMethodKeepsNamedArguments() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            enum class Day {
                Today;
                fun at(hour: Int, minute: Int): Int = hour * 60 + minute
                companion object {
                    @JvmStatic fun minutes(hours: Int, extra: Int): Int = hours * 60 + extra
                }
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Day
            fun main() {
                println(Day.Today.at(minute = 12, hour = 2))
                println(Day.minutes(extra = 30, hours = 2))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "132\n150\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedInfixMemberKeepsOwnerTypeParameter() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Provided<T>(val value: T)
            class Local<T> {
                infix fun provides(value: T): Provided<T> = Provided(value)
                fun providePlain(value: String): String = value
            }
            fun local(): Local<String> = Local()
            fun read(value: Provided<String>): String = value.value
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() { println(read(local() provides "DroidKaigi")) }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\n")

            let rejected = """
            import fixture.local
            fun reject() { local() providePlain "DroidKaigi" }
            """
            let (_, rejectExit, errors) = try m22Build(root: root, sources: [("Reject.kt", rejected)], name: "reject.jar", classpath: classpath)
            #expect(rejectExit == 1)
            #expect(errors.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-0307"])
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedInheritedClassifierShadowsDefaultImportInReturnType() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            abstract class Parent {
                class Result(val text: String)
                abstract fun work(): Result
            }
            abstract class Worker : Parent()
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Worker
            class Task : Worker() {
                override fun work(): Result = Result("worker")
                fun standard(): kotlin.Result<String> = kotlin.Result.success("standard")
            }
            fun main() {
                println(Task().work().text)
                println(Task().standard().getOrThrow())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "worker\nstandard\n")
        }
    }
}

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

extension JVMBackendTests {
    @Test
    func generatedJvmOverloadDoesNotShadowDeclaredMember() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            class Tracer {
                fun instant(name: String): String = name
                @JvmOverloads
                fun instant(name: String, callback: (String) -> Unit = {}) { callback(name) }
                @JvmOverloads
                fun other(name: String, suffix: String = "!"): String = name + suffix
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Tracer
            fun main() {
                val tracer = Tracer()
                println(tracer.instant("declared"))
                tracer.instant("callback") { println(it) }
                println(tracer.other("retained"))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "declared\ncallback\nretained!\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinFinalPropertiesRetainTypeAndBooleanName() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            data class Session(val title: String)
            data class Slot(val sessions: List<Session>, val isLive: Boolean, var label: String)
            fun slot(): Slot = Slot(listOf(Session("DroidKaigi")), true, "before")
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.slot
            fun main() {
                val slot = slot()
                println(slot.sessions.first().title)
                println(slot.isLive)
                slot.label = "after"
                println(slot.label)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "DroidKaigi\ntrue\nafter\n")
        }
    }
}
#endif
