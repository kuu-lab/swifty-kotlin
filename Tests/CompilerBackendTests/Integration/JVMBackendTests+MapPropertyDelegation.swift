#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func mapPropertyDelegationUsesBundledAccessors(mode: EmitMode) throws {
        let source = """
        fun main() {
            val values = mapOf("x" to 7)
            val x: Int by values
            println(x)

            val nullableKeys = mapOf<String?, String>("name" to "Ada")
            val name: String by nullableKeys
            println(name)

            val mutableValues = mutableMapOf("count" to 1)
            var count: Int by mutableValues
            println(count)
            count = 2
            println(mutableValues["count"])
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let result = try compile(source, root: root, mode: mode, classpath: runtime.components(separatedBy: ":"))
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(["-Xverify:all", "-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "7\nAda\n1\n2\n")
            #expect(execution.stderr.isEmpty)
            _ = try jvmTool("kotlinc", ["-cp", runtime, "hello.kt", "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(reference.stdout == execution.stdout)
            #expect(reference.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func propertyDelegateProviderSamAndTypedDelegatesCompileWithoutClasspath(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.properties.PropertyDelegateProvider
            import kotlin.properties.ReadOnlyProperty
            import kotlin.reflect.KProperty

            interface Holder

            class ReadOnly(private val value: String) : ReadOnlyProperty<Holder, String> {
                override fun getValue(thisRef: Holder, property: KProperty<*>): String = value
            }

            class Provider : PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> {
                override fun provideDelegate(thisRef: Holder, property: KProperty<*>): ReadOnlyProperty<Holder, String> = ReadOnly("typed")
            }

            fun provider(): PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> = Provider()

            class Command : Holder {
                val sam: String by PropertyDelegateProvider<Holder, ReadOnlyProperty<Holder, String>> { _, _ -> ReadOnly("sam") }
                val typed: String by provider()
            }

            fun main() {
                val command = Command()
                println(command.sam)
                println(command.typed)
            }
            """
            let result = try compile(source, root: root, mode: mode)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(["-cp", artifact + ":" + library.path, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "sam\ntyped\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func propertyDelegateRoutesPreserveJvmCallABIs(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.properties.ReadOnlyProperty
            import kotlin.properties.ReadWriteProperty
            import kotlin.reflect.KProperty

            class StandardDelegate : ReadWriteProperty<Any?, Int> {
                private var stored = 4
                override fun getValue(thisRef: Any?, property: KProperty<*>): Int = stored
                override fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) { stored = value }
            }

            fun standardDelegate(): ReadWriteProperty<Any?, Int> = StandardDelegate()

            class ReadOnlyDelegate : ReadOnlyProperty<Any?, String> {
                override fun getValue(thisRef: Any?, property: KProperty<*>): String = "read only"
            }

            fun readOnlyDelegate(): ReadOnlyProperty<Any?, String> = ReadOnlyDelegate()
            class Box {
                val label: String by readOnlyDelegate()
                var value: Int by standardDelegate()
            }

            class ExtensionDelegate<T>(var stored: T)
            operator fun <T> ExtensionDelegate<T>.getValue(thisRef: Any?, property: KProperty<*>): T = stored
            operator fun <T> ExtensionDelegate<T>.setValue(thisRef: Any?, property: KProperty<*>, value: T) { stored = value }

            fun main() {
                val values = mapOf("present" to 7)
                val present: Int by values
                println(present)
                try {
                    val absent: Int by values
                    println(absent)
                } catch (error: NoSuchElementException) {
                    println(error.message)
                }

                val mutable = mutableMapOf("count" to 1)
                var count: Int by mutable
                println(count)
                count = 2
                println(mutable["count"])

                val box = Box()
                println(box.label)
                println(box.value)
                box.value = 8
                println(box.value)

                var extension: Int by ExtensionDelegate(3)
                extension += 5
                println(extension)
            }
            """
            let result = try compile(
                source, root: root, mode: mode,
                classpath: runtime.components(separatedBy: ":")
            )
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(execution.exitCode == 0)
            #expect(execution.stdout == "7\nKey absent is missing in the map.\n1\n2\nread only\n4\n8\n8\n")
            #expect(execution.stderr.isEmpty)

            _ = try jvmTool("kotlinc", ["-cp", runtime, "hello.kt", "-d", "reference.jar"], root: root)
            let reference = try java([
                "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"
            ])
            #expect(reference.stdout == execution.stdout)
            #expect(reference.stderr.isEmpty)

            let facade = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            try #require(facade.exitCode == 0, "\(facade.stderr)")
            #expect(facade.stdout.contains("kotlin/collections/MapsKt.getOrImplicitDefaultNullable"))
            #expect(facade.stdout.contains("java/util/Map.put"))
            #expect(facade.stdout.contains("Method getValue:(LExtensionDelegate;"))
            #expect(!facade.stdout.contains("MapAccessorsKt"))

            let box = try javap(["-c", "-p", "-classpath", artifact, "Box"])
            try #require(box.exitCode == 0, "\(box.stderr)")
            #expect(box.stdout.contains("kotlin/properties/ReadOnlyProperty.getValue"))
            #expect(box.stdout.contains("kotlin/properties/ReadWriteProperty.getValue"))
            #expect(box.stdout.contains("kotlin/properties/ReadWriteProperty.setValue"))
        }
    }
}
#endif
