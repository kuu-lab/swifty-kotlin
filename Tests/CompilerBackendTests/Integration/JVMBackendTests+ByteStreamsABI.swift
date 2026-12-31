#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func byteArrayInputStreamCatalogUsesOnlySelectedJDKClassfiles() throws {
        let input = "/virtual/ByteArrayStream.kt"
        let required: Set<String> = ["java/io/ByteArrayInputStream", "java/io/InputStream"]
        for (text, selected, authored) in [
            ("fun main() {}", false, true),
            ("// inputStream is not a reference\nfun main() {}", false, true),
            ("import kotlin.io.inputStream as stream\nfun main() { byteArrayOf().stream() }", true, true),
            ("import kotlin.io.inputStream", false, false),
        ] {
            let sources = SourceManager()
            _ = sources.addFile(path: input, contents: Data(text.utf8),
                                origin: authored ? .user : .residualStdlib)
            let options = CompilerOptions(moduleName: "ByteArrayStream", inputs: [input],
                outputPath: "/virtual/bytearray-stream", emit: .jvmClass, target: .hostDefault(),
                includeStdlib: false)
            let ctx = CompilationContext(options: options, sourceManager: sources,
                diagnostics: DiagnosticEngine(), interner: StringInterner())
            let declarations = try JVMStdlibCatalog.selectedDeclarations(in: ctx)
            let roots = Set(declarations.flatMap { $0.requiredJDKClasses ?? [] })
            #expect(roots == (selected ? required : []))
            #expect(declarations.contains { $0.virtualPath == "<kswiftk-jvm>/bytearray-inputstream-inline.kt" } == selected)
            let base = JVMJDKClasspath.extractionPlan(for: sources)
            let demanded = JVMJDKClasspath.extractionPlan(for: sources, requiredClasses: roots)
            #expect(demanded.patterns == base.patterns + (selected ? required.sorted().map { "glob:**/\($0).class" } : []))
            #expect(demanded.requiredLazyClassNames == base.requiredLazyClassNames.union(roots))
        }
        // Do not add redundant exact patterns when the user's ordinary import
        // already covers the requested classes.
        let explicit = ["import java.io.ByteArrayInputStream"]
        let base = JVMJDKClasspath.extractionPlan(for: explicit)
        let demanded = JVMJDKClasspath.extractionPlan(for: explicit, requiredClasses: required)
        #expect(demanded.patterns == base.patterns)
        #expect(demanded.requiredLazyClassNames == base.requiredLazyClassNames.union(required))
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func byteArrayInputStreamInlinesOrdinaryJDKConstructors(mode: EmitMode) throws {
        let source = """
            import kotlin.io.inputStream as stream

            fun bytes(): ByteArray {
                println("receiver")
                return byteArrayOf(10, 20, 30)
            }
            fun count(label: String, value: Int): Int {
                println(label)
                return value
            }
            fun String.stream(): String = "name:" + this

            fun main() {
                val data = byteArrayOf(10, 20, 30)
                val whole = data.stream()
                data[0] = 11
                println(whole.read())
                println(whole.available())
                val ranged = bytes().stream(length = count("length", 2), offset = count("offset", 1))
                println(ranged.read())
                println(ranged.read())
                println(ranged.read())
                println(data.stream(1, 99).available())
                println(byteArrayOf().stream().read())
                println("ok".stream())
            }
            """
        let expected = "11\n2\nreceiver\nlength\noffset\n20\n30\n-1\n2\n-1\nname:ok\n"
        try withWorkspace { root in
            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: mode,
                classpath: runtime.components(separatedBy: ":"))
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let disassembly = try javap(["-p", "-c", "-classpath", artifact.path, "HelloKt"])
            try #require(disassembly.exitCode == 0, "\(disassembly.stderr)")
            #expect(disassembly.stdout.contains(#"java/io/ByteArrayInputStream."<init>":([B)V"#))
            #expect(disassembly.stdout.contains(#"java/io/ByteArrayInputStream."<init>":([BII)V"#))
            #expect(!disassembly.stdout.contains("ByteStreamsKt.inputStream"))
        }
    }

    @Test(arguments: ["offset", "length"])
    func byteArrayInputStreamRangeRequiresBothNamedArguments(supplied: String) throws {
        let missing = supplied == "offset" ? "length" : "offset"
        _ = try assertJVMDiagnostics("""
            import kotlin.io.inputStream
            fun main() { byteArrayOf(1).inputStream(\(supplied) = 1) }
            """, messageContains: "No value passed for parameter '\(missing)'.", expectedExitCode: 1,
            outputShouldBeAbsent: true, classpath: try m11Runtime().components(separatedBy: ":"))
    }

    @Test
    func inputStreamReadBytesLinksAndLeavesStreamOpen() throws {
        let own = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let file = "ByteStreamsProbe.kt"
            let source = """
            import java.io.ByteArrayInputStream
            import java.io.InputStream

            class TrackingStream(bytes: ByteArray) : ByteArrayInputStream(bytes) {
                var closed = false
                override fun close() { closed = true }
            }

            fun read(stream: InputStream): ByteArray = stream.readBytes()

            fun main() {
                val input = TrackingStream(ByteArray(16401) { (it and 255).toByte() })
                val bytes = read(input)
                println(bytes.size)
                println(bytes[8191].toInt())
                println(bytes[8192].toInt())
                println(bytes[16400].toInt())
                println(read(input).size)
                println(input.closed)
            }
            """
            try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            let artifact = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", [file, "-d", artifact.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let reference = try java(["-Xverify:all", "-cp", artifact.path + ":" + official, "ByteStreamsProbeKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stdout == "16401\n-1\n0\n16\n0\nfalse\n")
            let precompiled = try java(["-Xverify:all", "-cp", artifact.path + ":" + own.path, "ByteStreamsProbeKt"])
            #expect(precompiled.exitCode == 0, "\(precompiled.stderr)")
            #expect(precompiled.stdout == reference.stdout)

            let candidateSource = """
            import java.io.InputStream
            fun readCandidate(stream: InputStream): ByteArray = stream.readBytes()
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Candidate.kt", candidateSource)], name: "candidate.jar", classpath: [own.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let driver = source.replacingOccurrences(of: "stream.readBytes()", with: "readCandidate(stream)")
            try driver.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            let driverJar = root.appendingPathComponent("driver.jar")
            let compiledDriver = try jvmTool("kotlinc", [file, "-cp", app.path, "-d", driverJar.path], root: root)
            try #require(compiledDriver.exitCode == 0, "\(compiledDriver.stderr)")
            let candidate = try java(["-Xverify:all", "-cp", driverJar.path + ":" + app.path + ":" + own.path, "ByteStreamsProbeKt"])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stdout == reference.stdout)
        }
    }
}
#endif
