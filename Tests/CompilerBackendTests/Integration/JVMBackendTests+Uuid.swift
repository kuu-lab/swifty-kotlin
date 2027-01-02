#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func uuidCoreHasOneJvmOwnerAndRunsPrecompiledConsumers() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let source = """
            import kotlin.uuid.Uuid

            fun main() {
                val x = Uuid.parse("01234567-89AB-CDEF-FEDC-BA9876543210")
                println(x)
                println(x.toHexString())
                println(x.toHexDashString())
                println(Uuid.parseHex(x.toHexString()) == x)
                println(Uuid.parseHexDash(x.toString()) == x)
                println(Uuid.fromByteArray(x.toByteArray()) == x)
                println(Uuid.parseOrNull("bad") == null)
                println(Uuid.parseHexOrNull(x.toString()) == null)
                println(Uuid.parseHexDashOrNull(x.toHexString()) == null)
                println(Uuid.fromLongs(-1L, Long.MIN_VALUE))
                println(Uuid.fromLongs(0L, 0L) === Uuid.NIL)
                println(Uuid.parse("00000000000000000000000000000000") === Uuid.NIL)
                println(Uuid.SIZE_BITS)
                println(Uuid.SIZE_BYTES)
                println(x.hashCode())
                println(x.compareTo(Uuid.NIL))
                try {
                    Uuid.parse("00000000-0000-0000-0000-00000000000x")
                } catch (e: IllegalArgumentException) {
                    println(e.message)
                }
            }
            """
            let expected = """
            01234567-89ab-cdef-fedc-ba9876543210
            0123456789abcdeffedcba9876543210
            01234567-89ab-cdef-fedc-ba9876543210
            true
            true
            true
            true
            true
            true
            ffffffff-ffff-ffff-8000-000000000000
            true
            true
            128
            16
            0
            1
            Expected a hexadecimal digit at index 35, but was 'x'
            """ + "\n"
            let probe = """
            import kotlin.uuid.Uuid;

            public class Probe {
                public static void main(String[] args) {
                    Uuid value = Uuid.Companion.fromLongs(Long.MIN_VALUE, -1L);
                    Comparable<Uuid> ordered = value;
                    System.out.println(value.getMostSignificantBits());
                    System.out.println(value.getLeastSignificantBits());
                    System.out.println(ordered.compareTo(Uuid.Companion.getNIL()));
                    System.out.println(Uuid.Companion.parse(value.toString()).equals(value));
                    try {
                        Uuid.Companion.fromByteArray(new byte[] {1, -1});
                    } catch (IllegalArgumentException e) {
                        System.out.println(e.getMessage());
                    }
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Client.kt"), atomically: true, encoding: .utf8)
            try probe.write(to: root.appendingPathComponent("Probe.java"), atomically: true, encoding: .utf8)
            let kotlin = try jvmTool("kotlinc", ["Client.kt", "-d", "reference.jar"], root: root)
            try #require(kotlin.exitCode == 0, "\(kotlin.stderr)")
            let javac = try jvmTool("javac", ["-cp", own.path, "-d", "java", "Probe.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            func verify(_ app: URL, _ name: String, _ output: String) throws {
                for provider in [official, own.path] {
                    let result = try java(["-cp", app.path + ":" + provider, name])
                    try #require(result.exitCode == 0, "\(result.stderr)")
                    #expect(result.stdout == output)
                }
            }
            try verify(root.appendingPathComponent("reference.jar"), "ClientKt", expected)
            let external = try jvmTool("kotlinc", [
                "-no-stdlib", "-no-reflect", "-cp", own.path, "Client.kt", "-d", "consumer.jar",
            ], root: root)
            try #require(external.exitCode == 0, "\(external.stderr)")
            let consumer = root.appendingPathComponent("consumer.jar")
            let direct = try java(["-cp", consumer.path + ":" + own.path, "ClientKt"])
            try #require(direct.exitCode == 0, "\(direct.stderr)")
            #expect(direct.stdout == expected)
            try verify(root.appendingPathComponent("java"), "Probe",
                       "-9223372036854775808\n-1\n1\ntrue\nExpected exactly 16 bytes, but was [1, -1] of size 2\n")
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let (app, status, diagnostics) = try m22Build(
                    root: root, sources: [("Client.kt", source)], name: mode == .jvmClass ? "classes" : "app.jar",
                    mode: mode, classpath: mode == .jvmClass ? [] : [own.path]
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                if mode == .jvmJar {
                    let archive = try ZipArchive(data: Data(contentsOf: app))
                    #expect(!archive.entries.contains { $0.name.hasPrefix("kotlin/uuid/") })
                } else {
                    #expect(!FileManager.default.fileExists(atPath: app.appendingPathComponent("kotlin/uuid").path))
                }
                let bytecode = try javap(["-c", "-classpath", app.path, "ClientKt"])
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                #expect(!bytecode.stdout.contains("getSIZE_BITS"))
                #expect(!bytecode.stdout.contains("getSIZE_BYTES"))
                try verify(app, "ClientKt", expected)
            }
        }
    }
}
#endif
