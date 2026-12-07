@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-1820: exercise the public kotlinx-io surface from an external consumer.
@Suite(.serialized)
struct KotlinxIOF01ContractTests {
    private func generatedConsumer(_ name: String) throws -> String {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: repository
                .appendingPathComponent("Scripts/io_api_inventory/f01_consumers")
                .appendingPathComponent(name),
            encoding: .utf8
        )
    }

    private func externalConsumer(_ source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let context = makeContextFromSource(
            source,
            moduleName: "KotlinxIoF01Consumer",
            emit: .executable,
            allowDefaultStdlibLibrary: true
        )
        #expect(context.options.stdlibLibraryPath != nil)
        try runSema(context)
        return context
    }

    private func probeSpans(_ source: String, prefix: String) -> [(start: Int, end: Int)] {
        let lines = source.components(separatedBy: "\n")
        return lines.enumerated().compactMap { index, line in
            guard line.contains("f01_\(prefix)_") else { return nil }
            let end = lines[(index + 1)...].firstIndex { $0.trimmingCharacters(in: .whitespaces) == "}" }
            return (index + 1, (end ?? index) + 1)
        }
    }

    private func diagnosticLines(_ diagnostics: [Diagnostic], in context: CompilationContext) -> Set<Int> {
        Set(
            diagnostics.compactMap { diagnostic in
                guard let range = diagnostic.primaryRange else { return nil }
                return context.sourceManager.lineColumn(of: range.start).line
            }
        )
    }

    @Test
    func everyCommonLedgerSignatureResolvesFromGeneratedConsumer() throws {
        let context = try externalConsumer(generatedConsumer("positive-common.kt"))
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "F01 public API consumer diagnostics: \(errors)")
    }

    @Test
    func publishedApiImplementationSignaturesStayInternal() throws {
        let source = try generatedConsumer("negative-internal.kt")
        #expect(source.components(separatedBy: "// Ledger internal-").count - 1 == 19)
        let context = try externalConsumer(source)
        let visibilityErrors = context.diagnostics.diagnostics.filter {
            $0.severity == .error
        }
        let spans = probeSpans(source, prefix: "internal")
        let errorLines = diagnosticLines(visibilityErrors, in: context)
        #expect(spans.count == 19, "Expected one generated user probe per @PublishedApi ledger row")
        #expect(
            spans.allSatisfy { span in errorLines.contains { span.start <= $0 && $0 <= span.end } },
            "Every @PublishedApi reference must fail in user scope: \(context.diagnostics.diagnostics)"
        )
    }

    @Test
    func ioOptInMarkersRetainWarningAndErrorLevels() throws {
        let negative = """
        import kotlinx.io.*
        import kotlinx.io.unsafe.UnsafeBufferOperations
        import kotlinx.io.bytestring.ByteString
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringApi
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringOperations

        fun withoutOptIn(source: Source, sink: Sink, bytes: ByteArray) {
            source.buffer
            sink.buffer
            sink.hintEmit()
            Buffer().hintEmit()
            sink.writeToInternalBuffer { it.writeByte(1) }
            UnsafeBufferOperations.maxSafeWriteCapacity
            UnsafeByteStringOperations.wrapUnsafe(bytes)
        }
        """
        let context = try externalConsumer(negative)
        let optInDiagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
        }
        #expect(optInDiagnostics.contains { $0.severity == .warning }, "Expected DelicateIoApi and UnsafeIoApi warnings: \(optInDiagnostics)")
        #expect(optInDiagnostics.contains { $0.severity == .error }, "Expected InternalIoApi and UnsafeByteStringApi errors: \(optInDiagnostics)")

        let ledgerContext = try externalConsumer(generatedConsumer("negative-opt-in.kt"))
        let ledgerOptInDiagnostics = ledgerContext.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
        }
        let ledgerSource = try generatedConsumer("negative-opt-in.kt")
        let optInSpans = probeSpans(ledgerSource, prefix: "opt_in")
        let optInLines = diagnosticLines(ledgerOptInDiagnostics, in: ledgerContext)
        #expect(ledgerOptInDiagnostics.contains { $0.severity == .warning }, "Generated ledger references should retain warning markers: \(ledgerOptInDiagnostics)")
        #expect(ledgerOptInDiagnostics.contains { $0.severity == .error }, "Generated ledger references should retain error markers: \(ledgerOptInDiagnostics)")
        #expect(optInSpans.count == 12, "Expected every annotated public ledger row in the opt-in consumer")
        #expect(
            optInSpans.allSatisfy { span in optInLines.contains { span.start <= $0 && $0 <= span.end } },
            "Every opt-in marker row must report a diagnostic without @OptIn: \(ledgerOptInDiagnostics)"
        )

        let warningSource = try generatedConsumer("negative-opt-in-warning.kt")
        let warningContext = try externalConsumer(warningSource)
        let warningDiagnostics = warningContext.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
        }
        let warningLines = diagnosticLines(warningDiagnostics, in: warningContext)
        let warningSpans = probeSpans(warningSource, prefix: "opt_in")
        #expect(!warningDiagnostics.isEmpty, "WARNING opt-in markers should report diagnostics")
        #expect(warningDiagnostics.allSatisfy { $0.severity == .warning }, "DelicateIoApi and UnsafeIoApi should warn")
        #expect(
            warningSpans.allSatisfy { span in warningLines.contains { span.start <= $0 && $0 <= span.end } },
            "Every warning-level ledger row should report an opt-in warning"
        )

        let errorSource = try generatedConsumer("negative-opt-in-error.kt")
        let errorContext = try externalConsumer(errorSource)
        let errorDiagnostics = errorContext.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
        }
        let errorLines = diagnosticLines(errorDiagnostics, in: errorContext)
        let errorSpans = probeSpans(errorSource, prefix: "opt_in")
        #expect(!errorDiagnostics.isEmpty, "ERROR opt-in markers should report diagnostics")
        #expect(errorDiagnostics.allSatisfy { $0.severity == .error }, "InternalIoApi and UnsafeByteStringApi should fail")
        #expect(
            errorSpans.allSatisfy { span in errorLines.contains { span.start <= $0 && $0 <= span.end } },
            "Every error-level ledger row should report an opt-in error"
        )

        let positive = """
        import kotlinx.io.*
        import kotlinx.io.unsafe.UnsafeBufferOperations
        import kotlinx.io.bytestring.ByteString
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringApi
        import kotlinx.io.bytestring.unsafe.UnsafeByteStringOperations

        @OptIn(DelicateIoApi::class, InternalIoApi::class, UnsafeIoApi::class, UnsafeByteStringApi::class)
        fun withOptIn(source: Source, sink: Sink, bytes: ByteArray): ByteString {
            source.buffer
            sink.buffer
            sink.hintEmit()
            sink.writeToInternalBuffer { it.writeByte(1) }
            UnsafeBufferOperations.maxSafeWriteCapacity
            return UnsafeByteStringOperations.wrapUnsafe(bytes)
        }
        """
        let positiveContext = try externalConsumer(positive)
        #expect(
            !positiveContext.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" },
            "Explicit opt-in should accept the four IO marker families: \(positiveContext.diagnostics.diagnostics)"
        )
    }

    @Test
    func deprecatedPathExtensionsKeepErrorDiagnostics() throws {
        let source = try generatedConsumer("negative-deprecated.kt")
        let context = try externalConsumer(source)
        let diagnostics = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-DEPRECATED"
        }
        let diagnosticLines = diagnosticLines(diagnostics, in: context)
        let expectedCalls = ["target.sink()", "target.source()"]
        let callLines = expectedCalls.compactMap { call in
            source.components(separatedBy: "\n").firstIndex { $0.contains(call) }.map { $0 + 1 }
        }
        #expect(diagnostics.count == 2, "Expected one error diagnostic per deprecated Path extension: \(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .error }, "Path.source/sink deprecation is an error-level contract: \(diagnostics)")
        #expect(diagnostics.contains { $0.message.contains("Use FileSystem.sink instead") })
        #expect(diagnostics.contains { $0.message.contains("Use FileSystem.source instead") })
        #expect(callLines.count == expectedCalls.count)
        #expect(callLines.allSatisfy { diagnosticLines.contains($0) }, "Each deprecated call must own its error location: \(diagnostics)")
    }

    @Test(arguments: [false, true])
    func deprecatedPathAnnotationsAndJvmNamesSurviveSourceAndKlib(library: Bool) throws {
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        import kotlinx.io.Sink
        import kotlinx.io.Source
        import kotlinx.io.files.Path
        import kotlinx.io.files.sink
        import kotlinx.io.files.source

        fun legacySource(path: Path): Source = path.source()
        fun legacySink(path: Path): Sink = path.sink()
        """
        if library { TestStdlibCache.shared.prepare() }
        let artifact = library ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let inputPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [inputPath],
            moduleName: "KotlinxIoPathJvmNameProbe",
            emit: .executable,
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false
        )
        _ = context.sourceManager.addFile(path: inputPath, contents: Data(source.utf8))
        #expect(context.options.stdlibLibraryPath == artifact)
        #expect(context.options.includeStdlib == !library)
        try runSema(context)
        #expect(context.diagnostics.diagnostics.isEmpty, "\(context.diagnostics.diagnostics)")

        let sema = try #require(context.sema)
        let declarations: [(name: String, jvmName: String, receiver: String, result: String, replacement: String)] = [
            ("source", "sourceDeprecated", "Lkotlinx.io.files.Path;", "Lkotlinx.io.Source;", "SystemFileSystem.source(this).buffered()"),
            ("sink", "sinkDeprecated", "Lkotlinx.io.files.Path;", "Lkotlinx.io.Sink;", "SystemFileSystem.sink(this).buffered()"),
        ]
        let records: [MetadataRecord]
        if let artifact {
            let metadataURL = URL(fileURLWithPath: artifact, isDirectory: true)
                .appendingPathComponent("metadata.bin")
            records = MetadataDecoder().decode(try Data(contentsOf: metadataURL))
        } else {
            records = []
        }

        for declaration in declarations {
            let fqName = "kotlinx.io.files.\(declaration.name)"
            let symbols = sema.symbols.lookupAll(
                fqName: fqName.split(separator: ".").map { context.interner.intern(String($0)) }
            ).compactMap { sema.symbols.symbol($0) }.filter { $0.kind == .function }
            try #require(symbols.count == 1, "Expected one public Path.\(declaration.name) extension")
            let symbol = try #require(symbols.first)
            #expect(symbol.visibility == .public)
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            #expect(signature.receiverType != nil)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.valueParameterHasDefaultValues.isEmpty)
            #expect(!signature.isSuspend)
            let encodedType = { (type: TypeID) in
                NameMangler().encodeType(
                    type,
                    symbols: sema.symbols,
                    types: sema.types,
                    nameResolver: context.interner.resolve,
                    unboxValueClasses: false
                )
            }
            if let receiverType = signature.receiverType {
                #expect(encodedType(receiverType).contains(declaration.receiver))
            }
            #expect(encodedType(signature.returnType).contains(declaration.result))

            let annotations = sema.symbols.annotations(for: symbol.id)
            #expect(Set(annotations.map(\.annotationFQName)) == ["kotlin.Deprecated", "kotlin.jvm.JvmName"])
            let deprecated = try #require(annotations.first { $0.annotationFQName == "kotlin.Deprecated" })
            let deprecatedArguments = deprecated.arguments.joined(separator: " ")
            #expect(deprecatedArguments.contains("DeprecationLevel.ERROR"))
            #expect(deprecatedArguments.contains("Use FileSystem.\(declaration.name) instead"))
            #expect(deprecatedArguments.contains(declaration.replacement))
            #expect(deprecatedArguments.contains("kotlinx.io.files.FileSystem"))
            let jvmName = try #require(annotations.first { $0.annotationFQName == "kotlin.jvm.JvmName" })
            #expect(jvmName.arguments == ["\"\(declaration.jvmName)\""])

            if library {
                let record = try #require(records.first {
                    $0.kind == .function && $0.fqName == fqName
                }, "Missing KLIB record for \(fqName)")
                #expect(record.visibility == .public)
                #expect(record.valueParameterHasDefaultValues.isEmpty)
                #expect(record.annotations.contains { annotation in
                    annotation.annotationFQName == "kotlin.jvm.JvmName"
                        && annotation.arguments == ["\"\(declaration.jvmName)\""]
                })
                #expect(record.annotations.contains { annotation in
                    annotation.annotationFQName == "kotlin.Deprecated"
                        && annotation.arguments.joined(separator: " ").contains("DeprecationLevel.ERROR")
                })
            }
        }
    }

    @Test
    func generatedInvalidApiConsumerPreservesRejectedSurface() throws {
        let source = try generatedConsumer("negative-invalid.kt")
        let context = try externalConsumer(source)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        let errorLines = diagnosticLines(errors, in: context)
        let invalidCalls = [
            "bytes.hex()",
            "bytes.utf8()",
            "encodeToByteString()",
            "buffer.snapshot(2)",
            "select { }",
        ]
        let invalidCallLines = invalidCalls.compactMap { call in
            source.components(separatedBy: "\n").firstIndex { $0.contains(call) }.map { $0 + 1 }
        }
        #expect(invalidCallLines.count == invalidCalls.count)
        #expect(invalidCallLines.allSatisfy(errorLines.contains))
    }

    @Test
    func sourceAndSinkRemainSealedAtTheExternalLibraryBoundary() throws {
        let source = """
        package f01external
        import kotlinx.io.Source
        import kotlinx.io.Sink

        class ExternalSource : Source
        class ExternalSink : Sink
        """
        let context = try externalConsumer(source)
        let sealedErrors = context.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0070" && $0.message.contains("same module")
        }
        #expect(sealedErrors.count == 2, "Source and Sink are sealed upstream interfaces: \\(context.diagnostics.diagnostics)")
    }

    @Test
    func aliasesAndPackageImportsResolveByteStringExtensionAlongsideBufferMembers() throws {
        let source = """
        import kotlinx.io.*
        import kotlinx.io.bytestring.ByteString
        import kotlinx.io.bytestring.toHexString
        import kotlinx.io.write as writeByteString

        fun use(buffer: Buffer, bytes: ByteString): Int {
            buffer.write(bytes)
            buffer.writeByteString(bytes)
            val member = buffer.snapshot()
            val extension = bytes.toHexString()
            val extensionIndex = bytes.indexOf(byteArrayOf(1))
            return member.size + extension.length + extensionIndex
        }
        """
        let context = try externalConsumer(source)
        let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Star, explicit, and alias imports should resolve the intended overloads: \(errors)")
    }
}

/// KUU-1367: the bundled `kotlinx.io` surface mirrors upstream kotlinx-io 0.9.1,
/// where `ByteString.hex()`, `ByteString.utf8()`,
/// `ByteArray.encodeToByteString()`, `Buffer.snapshot(byteCount)`, and
/// `ByteString` iteration do not exist — they are okio APIs, not kotlinx-io.
/// Real kotlinc + kotlinx-io 0.9.1 rejects every one of them, so the bundled
/// surface must keep rejecting them too. The real kotlinx-io members
/// (`snapshot()`, `toHexString()`, `decodeToString()`, `encodeToByteString()`
/// on `String`) must keep resolving.
@Suite
struct KotlinxIOByteStringSurfaceTests {
    @Test
    func realKotlinxIoByteStringSurfaceResolves() throws {
        let source = """
        import kotlinx.io.*
        import kotlinx.io.bytestring.*

        fun use(buffer: Buffer, bytes: ByteString): Int {
            val full = buffer.snapshot()
            val hex = bytes.toHexString()
            val text = bytes.decodeToString()
            val roundtrip = "hi".encodeToByteString()
            val parsed = "00ff".hexToByteString()
            val first = bytes[0]
            val range = bytes.indices
            return full.size + hex.length + text.length + roundtrip.size +
                parsed.size + first + range.count
        }
        """
        let ctx = try semaContext(from: source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func okioOnlyByteStringMembersStayRejected() throws {
        let source = """
        import kotlinx.io.*
        import kotlinx.io.bytestring.*

        fun use(buffer: Buffer, bytes: ByteString) {
            bytes.hex()
            bytes.utf8()
            byteArrayOf(1).encodeToByteString()
            buffer.snapshot(2)
            for (b in bytes) { println(b) }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(count: 5)])
        let codes = ctx.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map(\.code)
            .sorted()
        #expect(codes == [
            "KSWIFTK-SEMA-0002",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0172",
        ], "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct KotlinxIOPathSourceTests {
    @Test
    func testPathFactoriesPropertiesAndFileExceptionResolveFromBundledSource() throws {
        let source = """
        import kotlinx.io.files.Path
        import kotlinx.io.files.SystemPathSeparator
        import kotlinx.io.files.SystemTemporaryDirectory
        import kotlinx.io.files.FileNotFoundException

        fun simple(): Path = Path("/tmp/test")
        fun child(): Path = Path(Path("/tmp"), "a", "b")
        fun parentOf(path: Path): Path? = path.parent
        fun baseName(path: Path): String = path.name
        fun rooted(path: Path): Boolean = path.isAbsolute
        fun separator(): Char = SystemPathSeparator
        fun temporary(): Path = SystemTemporaryDirectory
        fun missing(): FileNotFoundException = FileNotFoundException("missing")
        """
        let ctx = try semaContext(from: source)
        #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        for name in ["Path", "FileNotFoundException"] {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["kotlinx", "io", "files", name].map { interner.intern($0) }
            ))
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
        }
    }
}
