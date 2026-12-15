#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
