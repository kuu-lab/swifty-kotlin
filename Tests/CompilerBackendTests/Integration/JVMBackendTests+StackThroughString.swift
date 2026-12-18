#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stackTraceABIIncludesFramesCausesAndSuppressedExceptions() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let file = "StackTraceProbe.kt"
            let source = """
            fun main() {
                val error = IllegalStateException("primary", IllegalArgumentException("cause"))
                error.addSuppressed(IllegalStateException("suppressed"))
                val trace = error.stackTraceToString()
                println(trace.contains("java.lang.IllegalStateException: primary"))
                println(trace.contains("StackTraceProbeKt.main("))
                println(trace.contains("Suppressed: java.lang.IllegalStateException: suppressed"))
                println(trace.contains("Caused by: java.lang.IllegalArgumentException: cause"))
            }
            """
            try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", [file, "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "StackTraceProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stdout == "true\ntrue\ntrue\ntrue\n")
            let precompiled = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "StackTraceProbeKt"])
            #expect(precompiled.exitCode == 0, "\(precompiled.stderr)")
            #expect(precompiled.stdout == reference.stdout)

            try assertJVMAppOutput(root: root, sources: [(file, source)], name: "candidate.jar", mode: .jvmJar, classpath: [own.path], mainClass: "StackTraceProbeKt", expected: reference.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func inputStreamReaderUsesRequestedCharsetAndReadsToEnd() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package fixture;
            public class Streams {
                public static java.io.InputStream fromBytes(byte[] bytes) {
                    return new java.io.ByteArrayInputStream(bytes);
                }
            }
            """.write(to: root.appendingPathComponent("Streams.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("dependencies").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Streams.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            try assertJVMOutputInWorkspace(
                """
                            import fixture.Streams
                            import java.io.InputStreamReader

                            fun main() {
                                val utf8: InputStreamReader = Streams.fromBytes(byteArrayOf(-61, -87)).reader()
                                println(utf8.readText())
                                println(utf8.readText().length)
                                val latin1 = Streams.fromBytes(ByteArray(16401) { -23 }).reader(Charsets.ISO_8859_1)
                                val text = latin1.use { it.readText() }
                                println(text.length)
                                println(text[8192])
                            }
                            """,
                root: root,
                expected: "é\n0\n16401\né\n",
                moduleName: "M22",
                inputName: "Main.kt",
                classpath: [own.path, classes],
                mainClass: "MainKt",
useJarLauncher: false,
                                javaOptions: ["-Xverify:all"]
            )
        }
    }
}

extension JVMBackendTests {
    @Test
    func stringCompanionLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun describe(companion: String.Companion) = companion.javaClass.name
            fun main() {
                println(describe(String))
                println(String.Companion === String)
            }
            """
            try source.write(to: root.appendingPathComponent("StringProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["StringProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "StringProbeKt"])
            #expect(run.stdout == "kotlin.jvm.internal.StringCompanionObject\ntrue\n")
        }
    }
}
#endif
