#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inheritedMultifileReownershipPreservesThePhysicalMethodRecord() throws {
        try withWorkspace { root in
            let header = "@file:JvmName(\"SharedFacade\")\n@file:JvmMultifileClass\npackage fixture\n"
            let first = """
            fun <T> List<T>.itemAt(index: Int = 0): T = this[index]
            suspend fun String.decorate(prefix: String = "[", suffix: String = "]"): String = prefix + this + suffix
            """
            let second = """
            fun String.appendLabel(label: String = "!"): String = this + label
            fun marker(): Int = 42
            """
            for (name, body) in [("First.kt", first), ("Second.kt", second)] {
                try (header + body).write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["-Xmultifile-parts-inherit", "First.kt", "Second.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let index = try JVMClasspathIndex.load([library.path])
            let facade = try #require(index.hierarchyClassInfo("fixture/SharedFacade"))
            func facts(_ method: JVMForeignMethod) -> [String] {
                Mirror(reflecting: method).children.compactMap { child in
                    guard let label = child.label, label != "owner" else { return nil }
                    return label + "=" + String(reflecting: child.value)
                }
            }
            for (part, methodNames, defaultNames) in [
                ("FirstKt", ["itemAt", "decorate"], ["itemAt$default", "decorate$default"]),
                ("SecondKt", ["appendLabel", "marker"], ["appendLabel$default"]),
            ] {
                let raw = try #require(index.hierarchyClassInfo("fixture/SharedFacade__" + part))
                for (names, original, imported) in [
                    (methodNames, raw.methods, facade.methods),
                    (defaultNames, raw.defaultArgumentMethods, facade.defaultArgumentMethods),
                ] {
                    for name in names {
                        let source = try #require(original.first { $0.name == name })
                        let copy = try #require(imported.first { $0.name == name && $0.descriptor == source.descriptor })
                        #expect(source.isStatic && !source.isConstructor)
                        #expect(!source.takesReceiverAsArgument && !source.isAccessorlessField && !source.isSubclassAccessibleConstructor)
                        #expect(source.owner == raw.name && copy.owner == facade.name)
                        #expect(facts(source) == facts(copy))
                    }
                }
            }

            // The neutral carrier copy must also preserve facts that are
            // deliberately absent on this physical static multifile route.
            var marked = try #require(facade.methods.first { $0.name == "itemAt" })
            marked.takesReceiverAsArgument = true
            marked.isAccessorlessField = true
            marked.isSubclassAccessibleConstructor = true
            let moved = marked.withOwner("fixture/Other")
            #expect(marked.owner == facade.name && moved.owner == "fixture/Other")
            #expect(facts(marked) == facts(moved))

            let source = """
            import fixture.*
            suspend fun main() {
                println(listOf("first", "second").itemAt())
                println(listOf("first", "second").itemAt(index = 1))
                println("hello".appendLabel())
                println("hello".decorate(suffix = "!"))
                println(marker())
            }
            """
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let result = try compile(source, root: root, mode: mode, classpath: [library.path] + runtime.split(separator: ":").map(String.init))
                try #require(result.0 == 0, "\(result.1.map(\.message))")
                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-Xverify:all", "-cp", artifact + ":" + library.path + ":" + runtime, "HelloKt"])
                #expect(execution.exitCode == 0)
                #expect(execution.stdout == "first\nsecond\nhello!\n[hello!\n42\n")
            }
        }
    }

    @Test
    func importedExtensionAndDefaultArgumentFromInheritedMultifilePartExecute() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            @file:JvmName("BufferUuidExtensions")
            @file:JvmMultifileClass
            package kotlin.uuid

            import java.nio.ByteBuffer

            class Uuid(val mostSignificantBits: Long, val leastSignificantBits: Long)

            fun ByteBuffer.putUuid(uuid: Uuid): ByteBuffer {
                putLong(uuid.mostSignificantBits)
                putLong(uuid.leastSignificantBits)
                return this
            }

            fun <T> List<T>.itemAt(index: Int = 0): T = this[index]
            """.write(to: root.appendingPathComponent("Uuid.kt"), atomically: true, encoding: .utf8)
            try """
            @file:JvmName("BufferUuidExtensions")
            @file:JvmMultifileClass
            package kotlin.uuid

            fun uuidSupportMarker(): Int = 1
            fun List<String>.secondPartDefault(label: String = "ok"): String = label + this[0]
            """.write(to: root.appendingPathComponent("UuidSupport.kt"), atomically: true, encoding: .utf8)

            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["-Xallow-kotlin-package", "-Xmultifile-parts-inherit", "Uuid.kt", "UuidSupport.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let facade = try jvmTool("javap", ["-p", "-classpath", library.path, "kotlin.uuid.BufferUuidExtensions"], root: root)
            #expect(facade.exitCode == 0, "\(facade.stderr)")
            #expect(facade.stdout.contains("extends kotlin.uuid.BufferUuidExtensions__"))
            #expect(!facade.stdout.contains("putUuid("))

            let classpath = [library.path, own.path]
            let source = """
            import kotlin.uuid.Uuid
            import kotlin.uuid.itemAt
            import kotlin.uuid.putUuid
            import kotlin.uuid.uuidSupportMarker
            import kotlin.uuid.secondPartDefault
            import java.nio.ByteBuffer

            fun main() {
                val buffer = ByteBuffer.allocate(16)
                buffer.putUuid(Uuid(7L, 9L))
                println(buffer.getLong(0))
                println(buffer.getLong(8))
                println(listOf("first").itemAt())
                uuidSupportMarker()
                listOf("second").secondPartDefault()
            }
            """
            let result = try compile(source, root: root, mode: .jvmJar, classpath: classpath)
            #expect(result.0 == 0, "\(result.1.map(\.message))")

            let app = root.appendingPathComponent("hello.jar")
            let bytecode = try jvmTool("javap", ["-c", "-classpath", app.path, "HelloKt"], root: root)
            #expect(bytecode.stdout.contains("kotlin/uuid/BufferUuidExtensions.putUuid:"))
            #expect(bytecode.stdout.contains("kotlin/uuid/BufferUuidExtensions.itemAt$default:"))
            #expect(bytecode.stdout.contains("kotlin/uuid/BufferUuidExtensions.uuidSupportMarker:()I"))
            #expect(bytecode.stdout.contains("kotlin/uuid/BufferUuidExtensions.secondPartDefault$default:(Ljava/util/List;Ljava/lang/String;ILjava/lang/Object;)Ljava/lang/String;"))

            let runtimeClasspath = ([app.path] + classpath)
                .joined(separator: ":")
            let execution = try java(["-cp", runtimeClasspath, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "7\n9\nfirst\n")
        }
    }
}
#endif
