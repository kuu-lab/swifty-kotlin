#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func explicitBackingFieldKeepsStorageTypeBehindPublicProperty() throws {
        let mode: EmitMode = .jvmClass
        let source = #"""
        class Holder {
            val values: List<Int>
                field = mutableListOf<Int>()
            val arrayValues: List<Int>
                field: ArrayList<Int> = arrayListOf<Int>()

            fun add(value: Int) {
                values.add(value)
                this.arrayValues.add(value)
            }
        }
        fun main() {
            val holder = Holder()
            holder.add(3)
            println(holder.values.size)
            println(holder.arrayValues.size)
        }
        """#
        try withWorkspace { root in
            try runM11(source, expected: "1\n1\n", mode: .jvmClass, root: root)

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let inspection = try javap(["-v", "-p", "-classpath", artifact, "Holder"])
            #expect(inspection.stdout.contains("private final java.util.ArrayList<java.lang.Integer> arrayValues;"))
            #expect(inspection.stdout.contains("Ljava/util/ArrayList<Ljava/lang/Integer;>;"))
            #expect(inspection.stdout.contains("public final java.util.List<java.lang.Integer> getArrayValues();"))
            #expect(inspection.stdout.contains("descriptor: ()Ljava/util/List;"))
            #expect(inspection.stderr.isEmpty)
        }
    }

    @Test
    func explicitBackingFieldInitializesTopLevelAndObjectStorage() throws {
        let source = """
        val names: List<String>
            field = mutableListOf("a")

        object Registry {
            val ids: List<Int>
                field = mutableListOf(1)

            fun add(id: Int) {
                ids.add(id)
            }
        }

        fun main() {
            names.add("b")
            Registry.add(2)
            println(names)
            println(Registry.ids)
        }
        """
        try withWorkspace { root in
            try runM11(source, expected: "[a, b]\n[1, 2]\n", mode: .jvmClass, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func companionFinalJvmFieldInitUsesPhysicalClassInitializer(mode: EmitMode) throws {
        let source = """
        class FinalHolder {
            @JvmField val x: Int
            init { x = 3 }
        }
        object FinalObject {
            @JvmField val x: Int
            init { x = 5 }
        }
        class FinalCompanion {
            companion object {
                @JvmField val x: Int
                val ordinary: Int = 11
                init { x = ordinary - 4 }
            }
        }
        interface FinalInterface {
            companion object {
                @JvmField val x: Int
                init { x = 9 }
            }
        }
        fun main() {
            println(FinalHolder().x)
            println(FinalObject.x)
            println(FinalCompanion.x)
            println(FinalCompanion.ordinary)
            println(FinalInterface.x)
        }
        """
        try withWorkspace { root in
            let runtime = try m11Runtime()
            let result = try compile(source, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            _ = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            let actual = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(actual.stdout == "3\n5\n7\n11\n9\n")
            #expect(actual.stdout == reference.stdout)
            #expect(actual.stderr.isEmpty)
            let physical = try javap(["-c", "-p", "-classpath", artifact, "FinalCompanion"])
            let logical = try javap(["-c", "-p", "-classpath", artifact, "FinalCompanion$Companion"])
            #expect(physical.stdout.contains("public static final int x;"))
            #expect(physical.stdout.contains("static {};"))
            #expect(physical.stdout.split(separator: "\n").contains { $0.contains("putstatic") && $0.contains("Field x:I") })
            #expect(!logical.stdout.split(separator: "\n").contains { $0.contains("putstatic") && $0.contains("Field FinalCompanion.x:I") })
        }
    }

    @Test
    func companionFinalJvmFieldRejectsWritesOutsideInitializer() throws {
        let source = """
        class Host {
            companion object {
                @JvmField val x: Int = 7
                fun overwrite() { x = 9 }
            }
        }
        fun main() {}
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 1)
            #expect(result.1.contains { $0.severity == .error })
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("hello.jar").path))
        }
    }

    @Test
    func invalidExplicitBackingFieldTypesAreRejected() throws {
        let invalidSources = [
            """
            class Holder {
                val values: List<Int>
                    field: MutableList<Int> = mutableListOf<String>()
            }
            fun main() {}
            """,
            """
            class Holder {
                val values: List<Int>
                    field: String = "bad"
            }
            fun main() {}
            """,
            """
            class Holder {
                val values: List<Int>
                    field = mutableListOf<Int>()
            }
            fun main() {
                val holder = Holder()
                holder.values.add(4)
            }
            """,
        ]
        try withWorkspace { root in
            for (index, source) in invalidSources.enumerated() {
                let caseRoot = root.appendingPathComponent("invalid-\(index)", isDirectory: true)
                try FileManager.default.createDirectory(at: caseRoot, withIntermediateDirectories: true)
                let result = try compile(source, root: caseRoot, mode: .jvmJar)
                let diagnostics = result.1.map { "\($0.severity) \($0.code): \($0.message)" }
                #expect(result.0 == 1, "case \(index): \(diagnostics)")
                #expect(result.1.contains { $0.severity == .error }, "case \(index): \(diagnostics)")
                #expect(!result.1.contains { $0.code == "KSWIFTK-JVM-0001" }, "case \(index): \(diagnostics)")
                #expect(!FileManager.default.fileExists(atPath: caseRoot.appendingPathComponent("hello.jar").path))

                try source.write(to: caseRoot.appendingPathComponent("Invalid.kt"), atomically: true, encoding: .utf8)
                do {
                    _ = try jvmTool("kotlinc", ["Invalid.kt", "-d", "reference.jar"], root: caseRoot)
                    Issue.record("kotlinc accepted invalid explicit backing field case \(index)")
                } catch CommandRunnerError.nonZeroExit(let error) {
                    #expect(error.exitCode != 0, "case \(index)")
                }
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func covariantAbstractInterfaceBridgeDispatchesForExternalImplementor() throws {
        let declarations = """
        interface BridgeRoot { fun produce(): Any }
        interface BridgeChild : BridgeRoot { override fun produce(): String }
        """
        let consumer = """
        import java.lang.invoke.MethodHandles
        import java.lang.invoke.MethodType

        class ExternalBridge : BridgeChild { override fun produce(): String = "covariant" }

        fun main() {
            val bridge = MethodHandles.privateLookupIn(BridgeChild::class.java, MethodHandles.lookup()).findSpecial(
                BridgeChild::class.java, "produce", MethodType.methodType(Any::class.java), BridgeChild::class.java
            )
            println(bridge.bindTo(ExternalBridge()).invokeWithArguments())
        }
        """
        try withWorkspace { root in
            let compiled = try compile(declarations, root: root, mode: .jvmClass)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            try consumer.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let official = try m11Runtime()
            let reference = try jvmTool("kotlinc", ["hello.kt", "consumer.kt", "-cp", official, "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let artifact = root.appendingPathComponent("reference.jar").path
            let classes = root.appendingPathComponent("classes").path
            for classpath in [artifact + ":" + official, classes + ":" + artifact + ":" + official] {
                let execution = try java(["-cp", classpath, "ConsumerKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "covariant\n")
                #expect(execution.stderr.isEmpty)
            }
        }
    }

    @Test
    func officialPropertyAccessorConsumerRunsWithOwnStdlib() throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlibInterop/kuu3699PrecompiledConsumer.kt")
        try withWorkspace { root in
            try FileManager.default.copyItem(at: fixture, to: root.appendingPathComponent("hello.kt"))
            let official = try m11Runtime()
            let library = try ownStdlibLibrary()
            _ = try jvmTool("kotlinc", ["hello.kt", "-cp", official, "-d", "reference.jar"], root: root)
            let consumer = root.appendingPathComponent("reference.jar").path
            let expected = "base-get=3\nzero-get=4\nfinal=5\ninterface-default-getter=5\ninterface-default-setter=6\n"
            for runtime in [official, library.path] {
                let execution = try java(["-cp", consumer + ":" + runtime, "HelloKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}
#endif
