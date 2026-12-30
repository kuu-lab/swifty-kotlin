@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testJavaIOReaderBulkReadCharArray() throws {
        let source = """
        import java.io.BufferedReader
        import java.io.IOException
        import java.io.InputStreamReader
        import java.io.Reader
        import java.io.StringReader

        class CountingReader(private val source: String) : Reader() {
            private var index = 0
            private var closed = false

            override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                if (closed) throw IOException("closed")
                if (offset < 0 || length < 0 || offset > buffer.size - length) {
                    throw IndexOutOfBoundsException()
                }
                if (length == 0) return 0
                if (index >= source.length) return -1
                var copied = 0
                while (copied < length && index < source.length) {
                    buffer[offset + copied] = source[index]
                    copied += 1
                    index += 1
                }
                return copied
            }

            override fun close() {
                closed = true
            }
        }

        class BoundsFilter(out: java.io.Writer) : java.io.FilterWriter(out)

        fun expectBounds(block: () -> Unit) {
            try {
                block()
                error("invalid range accepted")
            } catch (_: IndexOutOfBoundsException) {}
        }

        fun main() {
            // Ticket MRE: StringReader.read(CharArray) — SEMA-0002 before.
            val sr = StringReader("line1\\nline2")
            val buf = CharArray(4)
            println(sr.read(buf))
            println(String(buf))
            println(sr.read(buf))
            println(String(buf))
            println(sr.read(buf))

            // BufferedReader box and InputStreamReader inherit the overload.
            val br = BufferedReader(StringReader("Hello"))
            val bbuf = CharArray(8)
            println(br.read(bbuf))
            println(String(bbuf))
            println(br.read(bbuf))

            val isr = InputStreamReader("ios".byteInputStream())
            val ibuf = CharArray(5)
            println(isr.read(ibuf))
            println(String(ibuf))

            // Reader-typed receivers: chained bulk reads must not drop the
            // chars past `length` that a transient charSource over-read.
            val kotlinReader: Reader = StringReader("wxyz")
            val kbuf = CharArray(2)
            println(kotlinReader.read(kbuf))
            println(String(kbuf))
            println(kotlinReader.read(kbuf))
            println(kotlinReader.read(kbuf))

            val boxedReader: Reader = BufferedReader(StringReader("abcdef"))
            val rbuf = CharArray(3)
            println(boxedReader.read(rbuf))
            println(String(rbuf))
            println(boxedReader.read(rbuf))
            println(boxedReader.read(rbuf))

            // 3-arg reads on Reader-typed receivers chain identically.
            val chained: Reader = StringReader("123456789")
            val cbuf = CharArray(6)
            println(chained.read(cbuf, 0, 4))
            println(chained.read(cbuf, 4, 2))
            println(String(cbuf))
            println(chained.read(cbuf))
            println(chained.read(cbuf))

            // User-defined Reader subclass through both receiver shapes.
            val custom = CountingReader("qwer")
            val ubuf = CharArray(3)
            println(custom.read(ubuf))
            println(String(ubuf))
            val customRef: Reader = CountingReader("asdf")
            println(customRef.read(ubuf))
            println(String(ubuf))
            println(customRef.read(ubuf))

            // JVM bounds contract: IndexOutOfBoundsException before any read.
            val bounds = StringReader("abc")
            try { bounds.read(buf, -1, 2); println("no-throw") } catch (e: IndexOutOfBoundsException) { println("ioobe-neg-off") }
            try { bounds.read(buf, 0, -1); println("no-throw") } catch (e: IndexOutOfBoundsException) { println("ioobe-neg-len") }
            try { bounds.read(buf, 3, 2); println("no-throw") } catch (e: IndexOutOfBoundsException) { println("ioobe-overrun") }
            try { bounds.read(buf, 5, 0); println("no-throw") } catch (e: IndexOutOfBoundsException) { println("ioobe-past-end") }
            val boxBounds = BufferedReader(StringReader("abc"))
            try { boxBounds.read(buf, 2, 3); println("no-throw") } catch (e: IndexOutOfBoundsException) { println("ioobe-box") }

            // Shared bounds guard: concrete CharArray and String paths, no state changes.
            val chars = charArrayOf('a', 'b')
            for ((offset, length) in listOf(-1 to 1, 0 to -1, 3 to 0, 1 to Int.MAX_VALUE)) {
                try {
                    java.io.CharArrayReader(chars, offset, length)
                    error("invalid constructor range accepted")
                } catch (_: IllegalArgumentException) {}
            }
            val clipped = java.io.CharArrayReader(chars, 1, 3)
            check(clipped.ready())
            check(clipped.read(buf, 0, buf.size) == 1 && buf[0] == 'b')
            check(clipped.read() == -1)
            clipped.reset()
            check(clipped.read() == 'b'.code)
            val endReader = java.io.CharArrayReader(chars, chars.size, 1)
            check(!endReader.ready() && endReader.read() == -1)
            val zeroLength = java.io.CharArrayReader(chars, 1, 0)
            check(!zeroLength.ready() && zeroLength.read() == -1)
            val safeLargeLength = java.io.CharArrayReader(chars, 0, Int.MAX_VALUE)
            check(safeLargeLength.read(buf, 0, buf.size) == chars.size)
            check(safeLargeLength.read() == -1)
            val car = java.io.CharArrayReader(chars)
            expectBounds { car.read(buf, 0, Int.MAX_VALUE) }
            check(car.read() == 'a'.code)
            val lineReader = java.io.LineNumberReader(StringReader("xy"))
            expectBounds { lineReader.read(buf, Int.MAX_VALUE, 0) }
            check(lineReader.read() == 'x'.code)
            val push = java.io.PushbackReader(StringReader("xy"), 4)
            expectBounds { push.unread(chars, 1, 2) }
            expectBounds { push.unread("ab", 1, 2) }
            expectBounds { push.read(buf, -1, 0) }
            check(push.read() == 'x'.code)

            val cw = java.io.CharArrayWriter()
            expectBounds { cw.write(chars, 0, Int.MAX_VALUE) }
            expectBounds { cw.write("ab", 2, 1) }
            check(cw.size() == 0)
            // CharArrayWriter close and flush are no-ops, including through
            // Writer; content and range validation remain usable afterwards.
            cw.write("a")
            cw.close()
            cw.write('b'.code)
            cw.write(chars, 1, 1)
            cw.write("ef", 0, 1)
            cw.append('f').append(null as CharSequence?).append("gh", 1, 2)
            val cwBase: java.io.Writer = cw
            cwBase.write("i")
            cwBase.flush()
            cwBase.close()
            check(cw.toString() == "abbefnullhi")
            check(cw.size() == 11)
            expectBounds { cw.write(chars, -1, 1) }
            expectBounds { cw.write("ab", 2, 1) }
            cw.reset()
            cw.close()
            cw.flush()
            cw.write("z")
            check(cw.toString() == "z" && cw.toCharArray().size == 1)
            val sw = java.io.StringWriter()
            expectBounds { sw.write(chars, -1, 0) }
            expectBounds { sw.write("ab", 1, Int.MAX_VALUE) }
            val fw = BoundsFilter(sw)
            expectBounds { fw.write(chars, Int.MAX_VALUE, 0) }
            expectBounds { fw.write("ab", 0, -1) }
            check(sw.toString() == "")
            val byteSink = java.io.ByteArrayOutputStream()
            val ow = java.io.OutputStreamWriter(byteSink)
            expectBounds { ow.write(chars, 1, 2) }
            expectBounds { ow.write("ab", -1, 0) }
            check(byteSink.size() == 0)

            // len == 0 returns 0 without consuming.
            println(bounds.read(buf, 0, 0))
            println(bounds.read(CharArray(0)))
            println(bounds.read(buf))

            // Closed Kotlin reader surfaces IOException through both overloads.
            val closed = StringReader("abc")
            closed.close()
            try { closed.read(buf) } catch (e: IOException) { println("ioe-1arg") }
            try { closed.read(buf, 0, 2) } catch (e: IOException) { println("ioe-3arg") }
        }
        """
        let expected = """
        4
        line
        4
        1\nli
        3
        5
        Hello\u{0}\u{0}\u{0}
        -1
        3
        ios\u{0}\u{0}
        2
        wx
        2
        -1
        3
        abc
        3
        -1
        4
        2
        123456
        3
        -1
        3
        qwe
        3
        asd
        1
        ioobe-neg-off
        ioobe-neg-len
        ioobe-overrun
        ioobe-past-end
        ioobe-box
        0
        0
        3
        ioe-1arg
        ioe-3arg

        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JavaIOReaderBulkRead",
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
    @Test func testJavaIOBufferedReaderWrapsKotlinReaders() throws {
        let source = """
        import java.io.BufferedReader
        import java.io.IOException
        import java.io.InputStreamReader
        import java.io.Reader
        import java.io.StringReader
        import java.io.StringWriter

        class PrefixReader(private val source: String) : Reader() {
            private var index = 0
            private var closed = false

            override fun read(buffer: CharArray, offset: Int, length: Int): Int {
                if (closed) throw IOException("closed")
                if (offset < 0 || length < 0 || offset > buffer.size - length) {
                    throw IndexOutOfBoundsException()
                }
                if (length == 0) return 0
                if (index >= source.length) return -1
                var copied = 0
                while (copied < length && index < source.length) {
                    buffer[offset + copied] = source[index]
                    copied += 1
                    index += 1
                }
                return copied
            }

            override fun close() {
                closed = true
                println("prefix close")
            }
        }

        fun main() {
            // Ticket MRE: BufferedReader over a Kotlin-source StringReader.
            val lines = BufferedReader(StringReader("l1\\nl2"))
            println(lines.readLine())
            println(lines.readLine())
            println(lines.readLine())

            // read()/ready() reach the same Kotlin reader state.
            val chars = BufferedReader(StringReader("x\\ny"))
            println(chars.ready())
            println(chars.read())
            println(chars.readLine())
            println(chars.readLine())

            // A user-defined Reader subclass dispatches identically.
            val custom = BufferedReader(PrefixReader("c1\\nc2"))
            println(custom.readLine())
            println(custom.readLine())
            custom.close()

            // Reader-typed receivers: readText / copyTo / virtual read range.
            val textReader: Reader = StringReader("tail")
            println(textReader.readText())

            val sink = StringWriter()
            StringReader("copied").copyTo(sink)
            println(sink.toString())

            val rangeReader: Reader = BufferedReader(StringReader("abcdef"))
            val buffer = CharArray(4)
            buffer[0] = ' '
            println(rangeReader.read(buffer, 1, 3))
            println(String(buffer))

            // Nested wraps and nominal identity checks.
            println(BufferedReader(BufferedReader(StringReader("deep"))).readLine())
            val any: Reader = BufferedReader(StringReader("k"))
            println(any is BufferedReader)
            println(any is Reader)
            println((any as BufferedReader).readLine())
        }
        """
        let expected = """
        l1
        l2
        null
        true
        120

        y
        c1
        c2
        prefix close
        tail
        copied
        3
         abc
        deep
        true
        true
        k

        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JavaIOReaderWrap",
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
    @Test func testJavaReaderConstructorsAcrossStdlibSurfaces() throws {
        let minimal = """
        import java.io.InputStreamReader
        import java.io.BufferedReader
        fun wrap(input: java.io.InputStream): BufferedReader = BufferedReader(InputStreamReader(input))
        fun main() { println("ok") }
        """
        let source = """
        import java.io.BufferedReader
        import java.io.InputStreamReader
        import java.io.IOException
        import java.io.SequenceInputStream

        fun closeFromInterface(reader: AutoCloseable) { reader.close() }

        fun main() {
            val stream = "!hello\\n日本語\\rα\\r\\nlast".byteInputStream()
            val decoder: java.io.Reader = InputStreamReader(stream)
            println(stream.read())
            val reader = BufferedReader(decoder)
            println(reader.readLine())
            println(reader.readLine())
            println(reader.readLine())
            println(reader.readLine())
            println(reader.readLine())
            reader.close()
            reader.close()

            val empty = BufferedReader(InputStreamReader("".byteInputStream()))
            println(empty.readLine())
            empty.close()

            val nested = BufferedReader(BufferedReader(InputStreamReader("ab\\ntail".byteInputStream())))
            println(nested.read())
            println(nested.readLine())
            println(nested.readText())
            nested.close()

            val control = "control\\n".byteInputStream().bufferedReader()
            println(control.readLine())
            println(control.readLine())
            control.close()
            println("control use\\n".byteInputStream().bufferedReader().use { it.readLine() })

            println(BufferedReader(InputStreamReader("use\\n".byteInputStream())).use { it.readLine() })
            closeFromInterface(InputStreamReader("unread".byteInputStream()))
            println("erased")
            try {
                BufferedReader(InputStreamReader("unread".byteInputStream())).use {
                    throw IllegalStateException("block")
                }
            } catch (_: IllegalStateException) {
                println("use exception")
            }

            val chained = BufferedReader(InputStreamReader(SequenceInputStream(
                "a".byteInputStream(), "b\\n日本語\\n".byteInputStream()
            )))
            println(chained.readLine())
            println(chained.readLine())
            println(chained.readLine())
            chained.close()

            val availability = SequenceInputStream("a".byteInputStream(), "bc".byteInputStream())
            availability.read()
            availability.read()
            println(availability.available())
            availability.close()

            // Keep the existing InputStream exception contract intact.
            try {
                "x".byteInputStream().reset()
            } catch (_: IOException) {
                println("IOException")
            }
        }
        """
        let artifact = try Self.buildStdlibArtifact()
        for library in [nil, artifact] as [String?] {
            for (consumer, expected) in [
                (minimal, "ok\n"),
                (source, "33\nhello\n日本語\nα\nlast\nnull\nnull\n97\nb\ntail\ncontrol\nnull\ncontrol use\nuse\nerased\nuse exception\nab\n日本語\nnull\n1\nIOException\n"),
            ] {
                try withTemporaryFile(contents: consumer) { path in
                    let output = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).path
                    defer { try? FileManager.default.removeItem(atPath: output) }
                    let context = try runCodegenPipeline(
                        inputPath: path,
                        moduleName: "JavaReaderConstructors",
                        outputPath: output,
                        optLevel: OptimizationLevel.O0,
                        allowDefaultStdlibLibrary: false,
                        stdlibLibraryPath: library
                    )
                    try assertNoDiagnosticErrors(context)
                    let sema = try #require(context.sema)
                    for name in ["InputStreamReader", "BufferedReader"] {
                        let fqName = ["java", "io", name].map(context.interner.intern)
                        let owners = sema.symbols.lookupAll(fqName: fqName).filter {
                            sema.symbols.symbol($0)?.kind == .class
                        }
                        #expect(owners.count == 1)
                        let owner = try #require(owners.first)
                        #expect(sema.symbols.isSourceBackedSymbol(owner))
                        let constructors = sema.symbols.children(of: owner).filter {
                            sema.symbols.symbol($0)?.kind == .constructor
                        }
                        #expect(constructors.count == 1)
                        for constructor in constructors {
                            #expect(sema.symbols.isSourceBackedSymbol(constructor))
                        }
                        if name == "BufferedReader" {
                            let closeMembers = sema.symbols.children(of: owner).filter {
                                guard let symbol = sema.symbols.symbol($0) else { return false }
                                return symbol.kind == .function
                                    && context.interner.resolve(symbol.name) == "close"
                            }
                            #expect(closeMembers.count == 1)
                            #expect(closeMembers.allSatisfy(sema.symbols.isSourceBackedSymbol))
                        }
                    }
                    try LinkPhase().run(context)
                    let result = try CommandRunner.run(executable: output, arguments: [])
                    #expect(result.exitCode == 0)
                    #expect(result.stderr.isEmpty)
                    #expect(result.stdout == expected)
                }
            }
        }
    }
}
