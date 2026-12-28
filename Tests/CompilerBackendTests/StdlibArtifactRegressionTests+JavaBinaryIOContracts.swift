@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testJavaIOStringAndDataStreamsAcrossStdlibSurfaces() throws {
        let source = """
        import java.io.BufferedWriter
        import java.io.ByteArrayInputStream
        import java.io.ByteArrayOutputStream
        import java.io.DataInputStream
        import java.io.DataOutputStream
        import java.io.PrintWriter
        import java.io.StringReader
        import java.io.StringWriter

        fun main() {
            val reader = StringReader("abc")
            println(reader.ready())
            println(reader.read())
            println(reader.read())
            println(reader.read())
            println(reader.read())
            val writer = StringWriter()
            writer.write("x")
            println(writer)
            val buffered = BufferedWriter(writer)
            buffered.write("y")
            buffered.newLine()
            buffered.flush()
            val printer = PrintWriter(writer)
            printer.print("z")
            printer.println(42)
            println(printer.checkError())
            printer.close()
            println(printer.checkError())
            println(printer.checkError())
            println(writer.toString())
            printer.print("ignored after close")
            println(printer.checkError())

            val bytes = ByteArrayOutputStream()
            val dataOutput = DataOutputStream(bytes)
            dataOutput.writeInt(5)
            dataOutput.writeShort(0x1234)
            dataOutput.writeBoolean(true)
            val dataInput = DataInputStream(ByteArrayInputStream(bytes.toByteArray()))
            println(dataInput.readInt())
            println(dataInput.readUnsignedShort())
            println(dataInput.readBoolean())
        }
        """
        let expected = """
        true
        97
        98
        99
        -1
        x
        false
        false
        false
        xy
        z42

        true
        5
        4660
        true

        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            try withTemporaryFile(contents: source) { inputPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: outputPath) }
                let context = try runCodegenPipeline(
                    inputPath: inputPath,
                    moduleName: "JavaIODataStreams",
                    outputPath: outputPath,
                    optLevel: OptimizationLevel.O0,
                    allowDefaultStdlibLibrary: false,
                    stdlibLibraryPath: library
                )
                try assertNoDiagnosticErrors(context)
                let sema = try #require(context.sema)
                for name in ["StringReader", "StringWriter", "BufferedWriter", "PrintWriter", "DataInputStream", "DataOutputStream"] {
                    let fqName = ["java", "io", name].map(context.interner.intern)
                    let owners = sema.symbols.lookupAll(fqName: fqName).filter {
                        sema.symbols.symbol($0)?.kind == .class
                    }
                    #expect(owners.count == 1)
                    if library == nil, let owner = owners.first {
                        if name == "BufferedWriter" {
                            let constructors = sema.symbols.children(of: owner).filter {
                                sema.symbols.symbol($0)?.kind == .constructor
                            }
                            #expect(constructors.count == 2)
                            #expect(constructors.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
                        } else {
                            let isSourceBacked = sema.symbols.isSourceBackedSymbol(owner)
                            #expect(isSourceBacked, "\(name) must resolve to bundled Kotlin source")
                        }
                    }
                }
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == expected)
            }
        }
    }

    @Test func testJavaIOStreamBaseDispatchAndCloseableConformance() throws {
        let source = """
        import java.io.BufferedReader
        import java.io.ByteArrayOutputStream
        import java.io.DataInputStream
        import java.io.DataOutputStream
        import java.io.InputStream
        import java.io.InputStreamReader
        import java.io.OutputStream

        fun useJavaCloseable(value: java.io.Closeable) {
            value.close()
            println("java.io.Closeable")
        }

        fun useJavaAutoCloseable(value: java.lang.AutoCloseable) {
            value.close()
            println("java.lang.AutoCloseable")
        }

        fun main() {
            val dataInput = DataInputStream("abc".byteInputStream())
            val input: InputStream = dataInput
            println(input.read())
            println(input.read())
            println(input.read())

            val bytes = ByteArrayOutputStream()
            val dataOutput = DataOutputStream(bytes)
            val output: OutputStream = dataOutput
            output.write(65)
            output.write(byteArrayOf(66, 67))
            output.flush()
            val result = bytes.toByteArray()
            println(result.size)
            println(result[0])
            println(result[1])
            println(result[2])

            useJavaCloseable("io".byteInputStream())
            useJavaAutoCloseable("auto".byteInputStream())
            useJavaCloseable("reader".byteInputStream().bufferedReader())
            useJavaAutoCloseable(ByteArrayOutputStream().bufferedWriter())
            useJavaCloseable(InputStreamReader("reader".byteInputStream()))
            useJavaAutoCloseable(BufferedReader(InputStreamReader("nested".byteInputStream())))
        }
        """
        let expected = """
        97
        98
        99
        3
        65
        66
        67
        java.io.Closeable
        java.lang.AutoCloseable
        java.io.Closeable
        java.lang.AutoCloseable
        java.io.Closeable
        java.lang.AutoCloseable

        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JavaIOStreamDispatch",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: OptimizationLevel.O0,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaNioByteBufferTypedAccessorsAcrossSourceAndFreshLibrary() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-bytebuffer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = """
        import java.nio.ByteBuffer
        import java.nio.ByteOrder

        fun main() {
            val relative = ByteBuffer.allocate(28)
            println(relative.order() == ByteOrder.BIG_ENDIAN)
            println(ByteOrder.nativeOrder() == ByteOrder.LITTLE_ENDIAN)
            relative.putChar('A')
                .putShort((-1234).toShort())
                .putInt(0x12345678)
                .putLong(0x0102030405060708L)
                .putFloat(1.5f)
                .putDouble(-2.25)
            println(relative.position())
            relative.flip()
            println(relative.getChar().code)
            println(relative.getShort())
            println(relative.getInt())
            println(relative.getLong())
            println(relative.getFloat())
            println(relative.getDouble())

            val little = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN)
            little.putInt(0x01020304)
            println(little.array().joinToString(","))
            little.flip()
            println(little.getInt())
            little.putInt(0, 0x0a0b0c0d)
            println(little.getInt(0))
            println(little.position())

            val ordered = ByteBuffer.allocate(4).order(ByteOrder.LITTLE_ENDIAN)
            println(ordered.duplicate().order() == ByteOrder.BIG_ENDIAN)
            println(ordered.slice().order() == ByteOrder.BIG_ENDIAN)
            println(ordered.asReadOnlyBuffer().order() == ByteOrder.BIG_ENDIAN)

            val absolute = ByteBuffer.allocate(28)
            absolute.putChar(0, 'Z')
            absolute.putShort(2, (-2).toShort())
            absolute.putInt(4, 0x01020304)
            absolute.putLong(8, 0x0102030405060708L)
            absolute.putFloat(16, 3.25f)
            absolute.putDouble(20, -5.5)
            println(absolute.position())
            println(absolute.getChar(0).code)
            println(absolute.getShort(2))
            println(absolute.getInt(4))
            println(absolute.getLong(8))
            println(absolute.getFloat(16))
            println(absolute.getDouble(20))

            val copied = ByteBuffer.allocate(3).put(byteArrayOf(1, 2, 3)).flip()
            val destination = ByteArray(3)
            copied.get(destination)
            println(destination.joinToString(","))

            val valueBuffer = ByteBuffer.wrap(byteArrayOf(99, -1, 2, -128, 88)).position(1).limit(4).mark()
            val readOnlyValue = ByteBuffer.wrap(byteArrayOf(-1, 2, -128)).asReadOnlyBuffer().order(ByteOrder.LITTLE_ENDIAN).mark()
            val directValue = ByteBuffer.allocateDirect(3).put(byteArrayOf(-1, 2, -128)).flip().mark()
            println("buffer-value:${valueBuffer.equals(readOnlyValue)}:${readOnlyValue.equals(directValue)}:${valueBuffer.hashCode()}:${readOnlyValue.hashCode()}:${directValue.hashCode()}")
            println("buffer-state:${valueBuffer.position()}:${valueBuffer.limit()}:${valueBuffer.reset().position()}:${readOnlyValue.position()}:${readOnlyValue.reset().position()}")
            println("buffer-distinct:${valueBuffer.equals(ByteBuffer.wrap(byteArrayOf(-1, 2, 127)))}:${valueBuffer.equals(ByteBuffer.wrap(byteArrayOf(-1, 2)))}:${valueBuffer.equals(null)}:${valueBuffer.equals("x")}")
            println("buffer-empty:${ByteBuffer.allocate(0).equals(ByteBuffer.allocateDirect(3).position(3))}:${ByteBuffer.allocate(0).hashCode()}")
            val slicedValue = valueBuffer.slice()
            valueBuffer.put(2, 7.toByte())
            println("buffer-live:${slicedValue.equals(valueBuffer)}:${valueBuffer.equals(readOnlyValue)}:${slicedValue.hashCode()}")
        }
        """
        let input = directory.appendingPathComponent("Main.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let expected = """
        true
        true
        28
        65
        -1234
        305419896
        72623859790382856
        1.5
        -2.25
        4,3,2,1
        16909060
        168496141
        4
        true
        true
        true
        0
        90
        -2
        16909060
        72623859790382856
        3.25
        -5.5
        1,2,3
        buffer-value:true:true:-93156:-93156:-93156
        buffer-state:1:4:1:0:0
        buffer-distinct:false:false:false:false
        buffer-empty:true:1
        buffer-live:true:false:-93001
        """ + "\n"

        let artifactPath = try Self.buildStdlibArtifact()
        for (surface, library) in [("Source", nil as String?), ("Library", artifactPath)] {
            let output = directory.appendingPathComponent("bytebuffer-\(surface)-\(OptimizationLevel.O0)").path
            let context = try runCodegenPipeline(
                inputPath: input.path,
                moduleName: "JavaNioByteBuffer\(surface)\(OptimizationLevel.O0)",
                outputPath: output,
                optLevel: OptimizationLevel.O0,
                allowDefaultStdlibLibrary: false,
                stdlibLibraryPath: library
            )
            try assertNoDiagnosticErrors(context)
            try LinkPhase().run(context)
            let result = try CommandRunner.run(
                executable: output,
                arguments: [],
                currentDirectoryPath: directory.path
            )
            #expect(result.exitCode == 0, "\(surface) \(OptimizationLevel.O0): \(result.stderr)")
            #expect(result.stderr.isEmpty)
            #expect(result.stdout == expected, "\(surface) \(OptimizationLevel.O0)")
        }
    }
}
