#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu4717PrimitiveCompanionFromBitsBuildAndRun() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let consumer = """
            fun companionWithEffect(): Float.Companion {
                println("receiver")
                return Float.Companion
            }
            fun Float.Companion.convert(bits: Int): Float = fromBits(bits)
            fun main() {
                println(Float.fromBits(1069547520))
                println(Float.Companion.fromBits(bits = 1069547520))
                println(Double.fromBits(4609434218613702656L))
                println(Double.Companion.fromBits(bits = 4609434218613702656L))
                println(companionWithEffect().fromBits(2))
                println(Float.convert(3))
                println(Float.fromBits(bits = 0x7FC00123).toRawBits())
                println(Double.fromBits(bits = 0x7FF8000000000123L).toRawBits())
            }
            """
            let app = try m22Build(root: root, sources: [("consumer.kt", consumer)], name: "app.jar", mode: .jvmJar)
            try #require(app.1 == 0, "\(app.2.map(\.message))")
            let run = try java(["-cp", app.0.path + ":" + library.path, "ConsumerKt"])
            #expect(run.stdout == "1.5\n1.5\n1.5\n1.5\nreceiver\n2.8E-45\n4.2E-45\n2143289635\n9221120237041090851\n")
            #expect(run.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedKotlinEnumStaticsMatchKotlinc() throws {
        try withWorkspace { root in
            try """
            package fixture
            enum class Plain { ALPHA, BETA }
            enum class WithCompanion {
                ONE, TWO;
                companion object { fun tag() = "tag" }
            }
            enum class WithOverload {
                FALLBACK, OTHER;
                companion object {
                    fun valueOf(name: String, fallback: WithOverload): WithOverload = fallback
                }
            }
            """.write(to: root.appendingPathComponent("Enums.kt"), atomically: true, encoding: .utf8)
            let enums = root.appendingPathComponent("enums.jar").path
            let compiled = try jvmTool("kotlinc", ["Enums.kt", "-d", enums], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")

            let source = """
            import fixture.Plain
            import fixture.WithCompanion
            import fixture.WithOverload
            fun main() {
                println(Plain.values().size)
                println(Plain.valueOf("BETA") == Plain.BETA)
                println(Plain.entries.size)
                println(WithCompanion.values().size)
                println(WithCompanion.valueOf("TWO") == WithCompanion.TWO)
                println(WithCompanion.entries.size)
                println(WithCompanion.tag())
                println(WithOverload.valueOf("missing", WithOverload.FALLBACK) == WithOverload.FALLBACK)
            }
            """
            try source.write(to: root.appendingPathComponent("Main.kt"), atomically: true, encoding: .utf8)
            let runtime = try m11Runtime()
            let (app, exit, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [enums])
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", ([app.path, enums, runtime]).joined(separator: ":"), "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "2\ntrue\n2\n2\ntrue\n2\ntag\ntrue\n")

            _ = try jvmTool("kotlinc", ["-cp", ([enums, runtime]).joined(separator: ":"), "Main.kt", "-d", "reference.jar"], root: root)
            let reference = try java(["-cp", ([root.appendingPathComponent("reference.jar").path, enums, runtime]).joined(separator: ":"), "MainKt"])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stdout == run.stdout)

            let fixture = "enumCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("enumCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let own = try ownStdlibLibrary().path
            let external = root.appendingPathComponent("enum-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", own, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let ownRun = try java(["-Xverify:all", "-cp", external + ":" + own, "EnumCoreMetadataKt"])
            #expect(ownRun.exitCode == 0, "\(ownRun.stderr)")
            #expect(ownRun.stderr.isEmpty)
            #expect(ownRun.stdout == expected)
        }
    }
}
#endif
