#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    private func serializationStubClasspath(_ root: URL) throws -> String {
        let sources = [
            "kotlinx/serialization/KSerializer.java": "package kotlinx.serialization; public interface KSerializer<T> {}",
            "kotlinx/serialization/SerialName.java": """
            package kotlinx.serialization;
            import java.lang.annotation.*;
            @Retention(RetentionPolicy.RUNTIME)
            public @interface SerialName { String value(); }
            """,
            "kotlinx/serialization/Serializable.java": """
            package kotlinx.serialization;
            import java.lang.annotation.*;
            @Retention(RetentionPolicy.RUNTIME)
            public @interface Serializable { Class<? extends KSerializer> with() default KSerializer.class; }
            """,
        ]
        let classes = root.appendingPathComponent("serialization-stubs")
        try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
        var paths: [String] = []
        for (name, contents) in sources.sorted(by: { $0.key < $1.key }) {
            let file = root.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: file, atomically: true, encoding: .utf8)
            paths.append(name)
        }
        let result = try jvmTool("javac", ["--release", "8", "-d", "serialization-stubs"] + paths, root: root)
        try #require(result.exitCode == 0, "\(result.stderr)")
        return classes.path
    }

    private func jarEntries(_ root: URL, jar: String = "hello.jar") throws -> Set<String> {
        let result = try jvmTool("jar", ["tf", jar], root: root)
        try #require(result.exitCode == 0, "\(result.stderr)")
        return Set(result.stdout.split(separator: "\n").map(String.init))
    }

    private func members(_ root: URL, of name: String, jar: String = "hello.jar", code: Bool = false) throws -> String {
        let flags = code ? ["-p", "-c"] : ["-p"]
        let result = try jvmTool("javap", flags + ["-cp", jar, name], root: root)
        try #require(result.exitCode == 0, "\(result.stderr)")
        return result.stdout
    }

    @Test
    func serializablePrimaryConstructorClassGetsGeneratedSerializerAndCompanion() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let source = """
                import kotlinx.serialization.Serializable

                @Serializable
                class Model(val name: String, var count: Int = 2, val tag: String? = null)

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let entries = try jarEntries(root)
            #expect(entries.contains("Model.class"))
            #expect(entries.contains("Model$Companion.class"))
            #expect(entries.contains("Model$$serializer.class"))

            let model = try members(root, of: "Model")
            #expect(model.contains("public static final Model$Companion Companion;"))
            #expect(model.contains("write$Self(Model, kotlinx.serialization.encoding.CompositeEncoder, kotlinx.serialization.descriptors.SerialDescriptor)"))

            let companion = try members(root, of: "Model$Companion", code: true)
            #expect(companion.contains("public final kotlinx.serialization.KSerializer<Model> serializer();"))
            #expect(companion.split(separator: "\n").filter {
                $0.contains("getstatic") && $0.contains("INSTANCE:LModel$$serializer;")
            }.count == 1)

            let generated = try members(root, of: "Model$$serializer", code: true)
            let loads = generated.split(separator: "\n").filter { $0.contains("getstatic") }
            #expect(loads.filter { $0.contains("descriptor:Lkotlinx/serialization/descriptors/SerialDescriptor;") }.count == 3)
            #expect(loads.contains { $0.contains("StringSerializer.INSTANCE:Lkotlinx/serialization/internal/StringSerializer;") })
            #expect(loads.contains { $0.contains("IntSerializer.INSTANCE:Lkotlinx/serialization/internal/IntSerializer;") })
            #expect(generated.contains("implements kotlinx.serialization.internal.GeneratedSerializer<Model>"))
            #expect(generated.contains("public static final Model$$serializer INSTANCE;"))
            #expect(generated.contains("public final kotlinx.serialization.descriptors.SerialDescriptor getDescriptor();"))
            #expect(generated.contains("public final kotlinx.serialization.KSerializer<?>[] childSerializers();"))
            #expect(generated.contains("public final void serialize(kotlinx.serialization.encoding.Encoder, Model);"))
            #expect(generated.contains("public final Model deserialize(kotlinx.serialization.encoding.Decoder);"))
        }
    }

    @Test
    func generatedCompanionSerializerIsVisibleToSeparatelyCompiledConsumers() throws {
        try withWorkspace { modelRoot in
            let stubs = try serializationStubClasspath(modelRoot)
            let model = """
                package models

                import kotlinx.serialization.Serializable

                @Serializable
                class Model(var database: String? = null)
                """
            let (modelExit, modelDiagnostics) = try compile(model, root: modelRoot, mode: .jvmJar, classpath: [stubs])
            try #require(modelExit == 0, "\(modelDiagnostics.map(\.message))")
            let modelJar = modelRoot.appendingPathComponent("hello.jar")
            try withWorkspace { consumerRoot in
                let consumer = """
                    import kotlinx.serialization.KSerializer
                    import models.Model

                    fun pick(): KSerializer<Model> = Model.serializer()

                    fun main() { println("compiled") }
                    """
                let (exitCode, diagnostics) = try compile(consumer, root: consumerRoot, mode: .jvmJar, classpath: [stubs, modelJar.path])
                #expect(exitCode == 0, "\(diagnostics.map(\.message))")
            }
        }
    }

    @Test
    func serializableClassWithUserCompanionGetsSerializerFunction() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let source = """
                import kotlinx.serialization.Serializable

                @Serializable
                class Holder(val value: Int = 1) {
                    companion object {
                        val limit = 3
                    }
                }

                fun main() { println(Holder.limit) }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            #expect(try jarEntries(root).contains("Holder$$serializer.class"))
            let companion = try members(root, of: "Holder$Companion")
            #expect(companion.contains("serializer()"))
            #expect(companion.contains("getLimit()"))
        }
    }

    @Test
    func serializableClassWithThirtyOnePropertiesCompiles() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let parameters = (0..<31).map { "val p\($0): Int" }.joined(separator: ", ")
            let source = """
                import kotlinx.serialization.Serializable

                @Serializable
                class Wide(\(parameters))

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            #expect(try jarEntries(root).contains("Wide$$serializer.class"))
        }
    }

    @Test
    func classSerialNamesKeepLiteralTextAndRejectEscapedNames() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let source = """
                import kotlinx.serialization.SerialName
                import kotlinx.serialization.Serializable

                @Serializable
                @SerialName("value=class")
                class Literal(val enabled: Boolean, val count: Int = 2)

                @Serializable
                @SerialName("total$")
                class Dollar(val x: Int)

                const val PREFIX = "otp"

                @Serializable
                @SerialName("x$PREFIX")
                class Interpolated(val x: Int)

                @Serializable
                @SerialName("a\\nb")
                class Escaped(val x: Int)

                @Serializable
                @SerialName("a\\\\b")
                class Backslash(val x: Int)

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let entries = try jarEntries(root)
            #expect(entries.contains("Literal$$serializer.class"))
            #expect(entries.contains("Dollar$$serializer.class"))
            #expect(!entries.contains("Interpolated$$serializer.class"))
            #expect(!entries.contains("Escaped$$serializer.class"))
            #expect(!entries.contains("Backslash$$serializer.class"))
            let code = try jvmTool("javap", ["-p", "-c", "-constants", "-cp", "hello.jar", "Literal$$serializer"], root: root)
            try #require(code.exitCode == 0, "\(code.stderr)")
            #expect(code.stdout.contains("String value=class"))
            #expect(code.stdout.split(separator: "\n").contains {
                $0.contains("invokespecial") && $0.contains("(ZIILkotlin/jvm/internal/DefaultConstructorMarker;)V")
            })
            let dollar = try jvmTool("javap", ["-p", "-c", "-constants", "-cp", "hello.jar", "Dollar$$serializer"], root: root)
            #expect(dollar.stdout.contains("String total$"))
        }
    }

    @Test
    func nullablePropertiesWithNonNullLiteralDefaultsGetGeneratedSerializer() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let source = """
                import kotlinx.serialization.Serializable

                @Serializable
                class Defaults(val label: String? = "local", val count: Int? = 5, val flag: Boolean? = null)

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            #expect(try jarEntries(root).contains("Defaults$$serializer.class"))
        }
    }

    @Test
    func unsupportedSerializableShapesCompileWithoutGeneratedSerializer() throws {
        try withWorkspace { root in
            let stubs = try serializationStubClasspath(root)
            let source = """
                import kotlinx.serialization.Serializable

                @Serializable
                class Box<T>(val value: T)

                @Serializable
                class Names(val names: List<String>)

                @Serializable
                class Counter {
                    var count: Int = 0
                }

                @Serializable
                class Computed(val base: Int = 1 + 2)

                fun main() { println("compiled") }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: [stubs])
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let entries = try jarEntries(root)
            #expect(entries.contains("Box.class"))
            #expect(entries.contains("Names.class"))
            #expect(entries.contains("Counter.class"))
            #expect(entries.contains("Computed.class"))
            #expect(!entries.contains { $0.contains("$$serializer") })
        }
    }
}

private let serializationRuntimeClasspath: [String] = {
    let value = ProcessInfo.processInfo.environment["KSWIFTK_JVM_SERIALIZATION_CLASSPATH"] ?? ""
    return value.split(separator: ":").map(String.init).filter { FileManager.default.fileExists(atPath: $0) }
}()

extension JVMBackendTests {
    @Test(.enabled(if: serializationRuntimeClasspath.count >= 3))
    func generatedSerializerRoundTripsThroughKotlinxJson() throws {
        try withWorkspace { root in
            let source = """
                import kotlinx.serialization.Serializable
                import kotlinx.serialization.SerialName
                import kotlinx.serialization.SerializationException
                import kotlinx.serialization.json.Json

                @Serializable
                class MediawikiData(var database: String? = null)

                @Serializable
                @SerialName("custom.Settings")
                class Settings(
                    val id: Long,
                    val label: String = "none",
                    @SerialName("on") val enabled: Boolean = true,
                    val ratio: Double = -1.5,
                    val limit: Int? = null,
                )

                @Serializable
                class Tagged(
                    @SerialName("value=on") val on: Boolean,
                    val label: String? = "local",
                    val count: Int? = 5,
                )

                fun main() {
                    println(Json.encodeToString(Tagged.serializer(), Tagged(true)))
                    println(Json.encodeToString(Tagged.serializer(), Tagged(false, null, 6)))
                    println(Json.encodeToString(Tagged.serializer(), Json.decodeFromString(Tagged.serializer(), "{\\"value=on\\":true}")))
                    println(Json.encodeToString(MediawikiData.serializer(), MediawikiData("enwiki")))
                    println(Json.encodeToString(MediawikiData.serializer(), MediawikiData()))
                    println(Json.decodeFromString(MediawikiData.serializer(), "{\\"database\\":\\"x\\"}").database)
                    println(Json.decodeFromString(MediawikiData.serializer(), "{}").database)
                    println(Json.encodeToString(Settings.serializer(), Settings(4L)))
                    println(Json.encodeToString(Settings.serializer(), Settings(4L, "a", false, 2.0, 7)))
                    val decoded = Json.decodeFromString(Settings.serializer(), "{\\"id\\":9,\\"limit\\":null}")
                    println("${decoded.id} ${decoded.label} ${decoded.enabled} ${decoded.ratio} ${decoded.limit}")
                    println(Settings.serializer().descriptor.serialName)
                    println(Settings.serializer().descriptor.isElementOptional(0))
                    println(Settings.serializer().descriptor.isElementOptional(1))
                    try {
                        Json.decodeFromString(Settings.serializer(), "{}")
                    } catch (e: SerializationException) {
                        println("missing field")
                    }
                }
                """
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: serializationRuntimeClasspath)
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let classpath = ([root.appendingPathComponent("hello.jar").path] + serializationRuntimeClasspath).joined(separator: ":")
            let result = try java(["-cp", classpath, "HelloKt"])
            #expect(result.stdout == """
                {"value=on":true}
                {"value=on":false,"label":null,"count":6}
                {"value=on":true}
                {"database":"enwiki"}
                {}
                x
                null
                {"id":4}
                {"id":4,"label":"a","on":false,"ratio":2.0,"limit":7}
                9 none true -1.5 null
                custom.Settings
                false
                true
                missing field

                """)
        }
    }

    @Test(.enabled(if: serializationRuntimeClasspath.count >= 3))
    func generatedSerializerRoundTripsLiteralDefaultBoundaries() throws {
        try withWorkspace { root in
            let source = #"""
                import kotlinx.serialization.Serializable
                import kotlinx.serialization.json.Json

                @Serializable
                class Defaults(
                    val small: Byte = -128,
                    val medium: Short = 32767,
                    val low: Int = -2147483648,
                    val high: Int = 2147483647,
                    val wide: Long = 2147483648,
                    val negative: Long = -9223372036854775807L,
                    val single: Float = -1.5f,
                    val double: Double = -0.0,
                    val letter: Char = '界',
                    val label: String? = "local",
                    val absent: String? = null,
                    val enabled: Boolean = true,
                )

                @Serializable
                class UnsupportedType(val value: Any? = null)

                @Serializable
                class UnsupportedDefault(val value: Int = 1 + 2)

                fun main() {
                    val serializer = Defaults.serializer()
                    val defaults = Json.decodeFromString(serializer, "{}")
                    println("${defaults.small} ${defaults.medium} ${defaults.low} ${defaults.high}")
                    println("${defaults.wide} ${defaults.negative} ${defaults.single} ${defaults.double}")
                    println("${defaults.letter} ${defaults.label} ${defaults.absent} ${defaults.enabled}")
                    println(Json.encodeToString(serializer, defaults))
                    println(Json.encodeToString(serializer, Json.decodeFromString(serializer, "{\"low\":0,\"single\":1.5,\"absent\":\"x\"}")))
                }
                """#
            let (exitCode, diagnostics) = try compile(source, root: root, mode: .jvmJar, classpath: serializationRuntimeClasspath)
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar")
            let listed = try jvmTool("jar", ["tf", jar.path], root: root)
            try #require(listed.exitCode == 0, "\(listed.stderr)")
            let entries = Set(listed.stdout.split(separator: "\n"))
            #expect(entries.contains("Defaults$$serializer.class"))
            #expect(entries.contains("UnsupportedType.class"))
            #expect(entries.contains("UnsupportedDefault.class"))
            #expect(!entries.contains("UnsupportedType$$serializer.class"))
            #expect(!entries.contains("UnsupportedDefault$$serializer.class"))

            let classpath = ([jar.path] + serializationRuntimeClasspath).joined(separator: ":")
            let result = try java(["-cp", classpath, "HelloKt"])
            try #require(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == """
                -128 32767 -2147483648 2147483647
                2147483648 -9223372036854775807 -1.5 -0.0
                界 local null true
                {}
                {"low":0,"single":1.5,"absent":"x"}

                """)
        }
    }
}
#endif
