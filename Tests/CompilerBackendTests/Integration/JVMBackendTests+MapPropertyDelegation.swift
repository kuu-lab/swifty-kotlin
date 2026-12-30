#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {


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

            fun initializationSeed(): Int = 1
            object MergedInitializerProbe {
                val label: String by readOnlyDelegate()
                val guarded: Int = try {
                    if (initializationSeed() > 0) 7 else throw IllegalStateException()
                } catch (error: IllegalStateException) {
                    9
                }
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

                MergedInitializerProbe.label
                MergedInitializerProbe.guarded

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
            #expect(facade.stdout.contains("kotlin/collections/MapsKt.getOrImplicitDefaultNullable:(Ljava/util/Map;Ljava/lang/Object;)Ljava/lang/Object;"))
            #expect(facade.stdout.contains("java/util/Map.put:(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;"))
            #expect(facade.stdout.contains("kotlin/reflect/KCallable.getName:()Ljava/lang/String;"))
            #expect(facade.stdout.contains("Method getValue:(LExtensionDelegate;"))
            #expect(!facade.stdout.contains("MapAccessorsKt"))

            let merged = try javap(["-c", "-p", "-classpath", artifact, "MergedInitializerProbe"])
            try #require(merged.exitCode == 0, "\(merged.stderr)")
            #expect(merged.stdout.contains("static {};"))
            #expect(merged.stdout.contains("Field $property$label:Lkotlin/reflect/KProperty;"))
            #expect(merged.stdout.contains("Exception table:"))
            #expect(merged.stdout.contains("Field INSTANCE:LMergedInitializerProbe;"))

            let box = try javap(["-c", "-p", "-classpath", artifact, "Box"])
            try #require(box.exitCode == 0, "\(box.stderr)")
            #expect(box.stdout.contains("kotlin/properties/ReadOnlyProperty.getValue:(Ljava/lang/Object;Lkotlin/reflect/KProperty;)Ljava/lang/Object;"))
            #expect(box.stdout.contains("kotlin/properties/ReadWriteProperty.getValue:(Ljava/lang/Object;Lkotlin/reflect/KProperty;)Ljava/lang/Object;"))
            #expect(box.stdout.contains("kotlin/properties/ReadWriteProperty.setValue:(Ljava/lang/Object;Lkotlin/reflect/KProperty;Ljava/lang/Object;)V"))
        }
    }
}
#endif
