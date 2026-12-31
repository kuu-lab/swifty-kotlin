@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StdlibArtifactRegressionTests {

    private static let sharedArtifactLock = NSLock()

    nonisolated(unsafe) private static var sharedArtifactPath: String?

    static func buildStdlibArtifact() throws -> String {
        sharedArtifactLock.lock()
        defer { sharedArtifactLock.unlock() }

        if let cached = sharedArtifactPath {
            return cached
        }

        let artifactBase = try stdlibArtifactFixtureTemporaryRoot()
            .appendingPathComponent(UUID().uuidString)
            .path
        if ProcessInfo.processInfo.environment["KSWIFTK_TEST_ARTIFACT_TMPDIR"] == nil {
            TestProcessArtifacts.shared.removeAtExit(artifactBase + ".kklib")
        }
        let ctx = CompilerTestSupport.makeCompilationContext(
            inputs: [],
            moduleName: "KSwiftKStdlib",
            emit: .library,
            outputPath: artifactBase,
            includeStdlib: true,
            stdlibOnly: true,
            allowDefaultStdlibLibrary: false
        )
        do {
            try runToKIR(ctx)
            try assertNoDiagnosticErrors(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "Fresh stdlib artifact build failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)"
            )
        }

        let artifactPath = artifactBase + ".kklib"
        #expect(FileManager.default.fileExists(atPath: artifactPath), "stdlib artifact directory should be emitted")
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/manifest.json"), "stdlib artifact should contain manifest.json")
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/metadata.bin"), "stdlib artifact should contain metadata.bin")
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/objects"), "stdlib artifact should contain objects directory")
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/inline-kir"), "stdlib artifact should contain inline-kir directory")

        sharedArtifactPath = artifactPath
        return artifactPath
    }

    func runStdlibArtifact(
        source: String,
        moduleName: String = "TestModule",
        useArtifact: Bool = true,
        stdlibLibraryPath: String? = nil,
        optLevel: OptimizationLevel = .O0,
        useDriver: Bool = false,
        frontendFlags: [String] = [],
        arguments: [String] = [],
        timeout: TimeInterval? = nil,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws -> CommandResult {
        let artifactPath = try stdlibLibraryPath ?? (useArtifact ? Self.buildStdlibArtifact() : nil)
        let usesArtifact = artifactPath != nil
        var commandResult: CommandResult?
        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }

            if useDriver {
                let options = CompilerOptions(
                    moduleName: moduleName,
                    inputs: [inputPath],
                    outputPath: outputBase,
                    emit: .executable,
                    target: defaultTargetTriple(),
                    optLevel: optLevel,
                    frontendFlags: frontendFlags,
                    includeStdlib: !usesArtifact,
                    stdlibLibraryPath: artifactPath,
                    allowDefaultStdlibLibrary: false
                )
                let driverResult = makeTestDriver().runForTesting(options: options)
                try assertCompilationSucceeded(driverResult)
            } else {
                let context = try runCodegenPipeline(
                    inputPath: inputPath,
                    moduleName: moduleName,
                    outputPath: outputBase,
                    optLevel: optLevel,
                    allowDefaultStdlibLibrary: false,
                    stdlibLibraryPath: artifactPath,
                    includeStdlib: !usesArtifact,
                    frontendFlags: frontendFlags
                )
                try assertNoDiagnosticErrors(context)
                try LinkPhase().run(context)
            }

            if let timeout {
                commandResult = try CommandRunner.run(
                    executable: outputBase,
                    arguments: arguments,
                    timeout: timeout
                )
            } else {
                commandResult = try CommandRunner.run(
                    executable: outputBase,
                    arguments: arguments
                )
            }
        }
        return try #require(commandResult, sourceLocation: sourceLocation)
    }

    func assertStdlibArtifactOutput(
        _ source: String,
        moduleName: String = "TestModule",
        expected: String,
        useArtifact: Bool = true,
        optLevel: OptimizationLevel = .O0,
        useDriver: Bool = false,
        checkEmptyStderr: Bool = false,
        frontendFlags: [String] = [],
        arguments: [String] = [],
        timeout: TimeInterval? = nil,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let result = try runStdlibArtifact(
            source: source,
            moduleName: moduleName,
            useArtifact: useArtifact,
            optLevel: optLevel,
            useDriver: useDriver,
            frontendFlags: frontendFlags,
            arguments: arguments,
            timeout: timeout,
            sourceLocation: sourceLocation
        )
        let route = "\(useArtifact ? "fresh .kklib" : "source"), O\(optLevel.rawValue)"
        #expect(result.exitCode == 0, "\(route): \(result.stderr)", sourceLocation: sourceLocation)
        if checkEmptyStderr {
            #expect(result.stderr.isEmpty, "\(route): \(result.stderr)", sourceLocation: sourceLocation)
        }
        let normalizedStdout = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        #expect(normalizedStdout == expected, "\(route): \(String(reflecting: result.stdout))", sourceLocation: sourceLocation)
    }

    func assertStdlibArtifactDiffCase(
        _ caseName: String,
        moduleName: String = "TestModule",
        expected: String,
        useArtifact: Bool = true,
        optimization: Int = 0,
        useDriver: Bool = false,
        checkEmptyStderr: Bool = false,
        frontendFlags: [String] = [],
        file: StaticString = #filePath,
        sourceLocation: Testing.SourceLocation = #_sourceLocation
    ) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization), sourceLocation: sourceLocation)
        let source = try diffCaseSource(caseName, file: file)
        try assertStdlibArtifactOutput(
            source,
            moduleName: moduleName,
            expected: expected,
            useArtifact: useArtifact,
            optLevel: optLevel,
            useDriver: useDriver,
            checkEmptyStderr: checkEmptyStderr,
            frontendFlags: frontendFlags,
            sourceLocation: sourceLocation
        )
    }

    @Test
    func testRemovedSystemTimeFunctionsAreUnresolvedThroughStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlin.system.*
        fun main() { println(getTimeMillis() > 0); println(getTimeNanos() > 0) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            do {
                try runSema(ctx)
            } catch {
            }
            let sema = try #require(ctx.sema)
            for name in ["getTimeMillis", "getTimeNanos"] {
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.severity == .error && $0.message.contains("Unresolved function '\(name)'")
                }, "Expected unresolved removed API, got: \(ctx.diagnostics.diagnostics)")
                let fq = ["kotlin", "system", name].map { ctx.interner.intern($0) }
                #expect(sema.symbols.lookupAll(fqName: fq).isEmpty)
            }
        }
    }

    @Test
    func testBase64NamedCompanionTypeThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlin.io.encoding.Base64
        import kotlin.io.encoding.ExperimentalEncodingApi

        @OptIn(ExperimentalEncodingApi::class)
        fun main() {
            val default: Base64.Default = Base64.Default
            val padding: Base64.PaddingOption = Base64.PaddingOption.ABSENT
        }
        """
        let ctx = try kirContext(from: source, moduleName: "Base64NestedArtifact", emit: .kirDump, includeStdlib: false, stdlibLibraryPath: artifactPath)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testRegularNestedObjectDoesNotUseParentCompanionInitializerForGlobalLinkage() throws {
        let source = """
        open class Base {
            open fun value(): Int = 0
        }

        class ContainerWithNestedObject {
            companion object {
                val companionMarker: Int = 1
            }

            object Nested : Base() {
                override fun value(): Int = 42
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let nestedFQName = [
            "ContainerWithNestedObject", "Nested"
        ].map(ctx.interner.intern)
        let parentFQName = ["ContainerWithNestedObject"].map(ctx.interner.intern)
        let nestedSymbol = try #require(sema.symbols.lookup(fqName: nestedFQName))
        let parentSymbol = try #require(sema.symbols.lookup(fqName: parentFQName))
        let nestedLayout = try #require(sema.symbols.nominalLayout(for: nestedSymbol))
        #expect(nestedLayout.vtableSize > 0)
        #expect(sema.symbols.companionObjectSymbol(for: parentSymbol) != nestedSymbol)

        let initializerName = ctx.interner.intern("__test_companion_init")
        let initializer = sema.symbols.define(
            kind: .function,
            name: initializerName,
            fqName: parentFQName + [initializerName],
            declSite: nil,
            visibility: .public
        )
        sema.symbols.setCompanionObjectInitializerSymbol(initializer, for: parentSymbol)

        #expect(
            NativeEmitter.shouldUseWeakImportedObjectGlobalReference(
                for: nestedSymbol,
                symbols: sema.symbols
            )
        )

        let objectInitializerName = ctx.interner.intern("__test_object_init")
        let objectInitializer = sema.symbols.define(
            kind: .function,
            name: objectInitializerName,
            fqName: nestedFQName + [objectInitializerName],
            declSite: nil,
            visibility: .public
        )
        sema.symbols.setObjectInitializerSymbol(objectInitializer, for: nestedSymbol)
        #expect(
            !NativeEmitter.shouldUseWeakImportedObjectGlobalReference(
                for: nestedSymbol,
                symbols: sema.symbols
            )
        )

        let companionSymbol = try #require(
            sema.symbols.companionObjectSymbol(for: parentSymbol)
        )
        #expect(
            !NativeEmitter.shouldUseWeakImportedObjectGlobalReference(
                for: companionSymbol,
                symbols: sema.symbols
            )
        )
    }

    @Test
    func testUuidBasicSharedPathPrintsOk() throws {
        let artifactPath = try Self.buildStdlibArtifact()

        let source = """
        @file:OptIn(kotlin.uuid.ExperimentalUuidApi::class, kotlin.ExperimentalUnsignedTypes::class)

        import kotlin.uuid.Uuid
        import kotlin.uuid.putUuid
        import java.nio.ByteBuffer

        fun main() {
            val uuidStr = "550e8400-e29b-41d4-a716-446655440000"
            val nilStr = "00000000-0000-0000-0000-000000000000"

            val parsed = Uuid.parse(uuidStr)
            println("parse roundtrip: ${parsed.toString() == uuidStr}")

            val nil = Uuid.NIL
            println("nil string: ${nil.toString() == nilStr}")

            val short = "bad"
            val misplaced = "550e840-0e29b-41d4-a716-446655440000"
            val nonHex = "g50e8400e29b41d4a716446655440000"
            println(Uuid.parseOrNull(short) == null)
            println(Uuid.parseHexDashOrNull(misplaced) == null)
            println(Uuid.parseHexOrNull(nonHex) == null)
            println(Uuid.parseHex("550E8400E29B41D4A716446655440000").toString() == uuidStr)
            try {
                Uuid.parse(short)
                println(false)
            } catch (failure: IllegalArgumentException) {
                println(failure.message == "Invalid UUID string: $short")
            }
            try {
                Uuid.parseHexDash(misplaced)
                println(false)
            } catch (failure: IllegalArgumentException) {
                println(failure.message == "Invalid UUID hex-and-dash string: $misplaced")
            }
            try {
                Uuid.parseHex(nonHex)
                println(false)
            } catch (failure: IllegalArgumentException) {
                println(failure.message == "Invalid UUID hex string: $nonHex")
            }

            val unsigned = UByteArray(16) { i -> (128 + i).toUByte() }
            val high = Uuid.fromUByteArray(unsigned)
            println(high.toHexString() == "808182838485868788898a8b8c8d8e8f")
            unsigned[0] = 0.toUByte()
            val copy = high.toUByteArray()
            copy[1] = 0.toUByte()
            println(high.toUByteArray()[0].toInt() == 128 && high.toUByteArray()[1].toInt() == 129)
            try {
                Uuid.fromUByteArray(UByteArray(1) { 0.toUByte() })
                println(false)
            } catch (failure: IllegalArgumentException) {
                println(failure.message == "ubyteArray.size must be 16, was 1")
            }

            val partial = ByteBuffer.wrap(ByteArray(8) { 0 })
            try {
                partial.putUuid(0, high)
                println(false)
            } catch (failure: IndexOutOfBoundsException) {
                println(partial.position() == 0 && (partial.get(0).toInt() and 255) == 128 &&
                    (partial.get(7).toInt() and 255) == 135)
            }
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "parse roundtrip: true\nnil string: true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testSyntheticSingletonObjectSharedPath() throws {
        let artifactPath = try Self.buildStdlibArtifact()

        let source = try diffCaseSource("system_current_time_millis.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "true\ntrue\ntrue\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testSyntheticEnumEntrySharedPathLinks() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val undispatched = launch(start = CoroutineStart.UNDISPATCHED) {
                println("undispatched1")
                yield()
                println("undispatched2")
            }
            println("after launch")
            undispatched.join()
            val lazy = launch(start = CoroutineStart.LAZY) { println("lazy body") }
            println("before join")
            lazy.join()
            println(LazyThreadSafetyMode.NONE.name)
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "TestModule",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let symbols = try #require(ctx.sema?.symbols)
            let syntheticEntry = try #require(symbols.lookup(fqName: [
                "kotlinx", "coroutines", "CoroutineStart", "UNDISPATCHED"
            ].map(ctx.interner.intern)))
            #expect(NativeEmitter.shouldUseWeakImportedEnumEntryGlobalReference(
                for: syntheticEntry,
                symbols: symbols
            ))
            let sourceEntry = try #require(symbols.lookup(fqName: [
                "kotlin", "LazyThreadSafetyMode", "NONE"
            ].map(ctx.interner.intern)))
            #expect(!NativeEmitter.shouldUseWeakImportedEnumEntryGlobalReference(
                for: sourceEntry,
                symbols: symbols
            ))

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let normalizedStdout = result.stdout
                .replacingOccurrences(of: "\r\n", with: "\n")
            #expect(normalizedStdout == """
            undispatched1
            after launch
            undispatched2
            before join
            lazy body
            NONE

            """)
        }
    }

    @Test
    func testStdlibArtifactImportDoesNotEmitLayoutOrStubOverlapWarnings() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        fun main() {
            println("ok")
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "CleanArtifactImport",
                emit: .kirDump,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            let codes = ctx.diagnostics.diagnostics.map(\.code)
            #expect(
                !codes.contains("KSWIFTK-LIB-0004"),
                "Imported layout should not warn about backingField entries: \(ctx.diagnostics.diagnostics)"
            )
            #expect(
                !codes.contains("KSWIFTK-SEMA-0102"),
                "Imported enum synthesis should not emit stub-overlap warnings: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func testWithContextBlockThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()

        let source = """
        import kotlinx.coroutines.*

        fun main() = runBlocking {
            val n = 41
            println(withContext(Dispatchers.Default) { "plain" })
            println(withContext(Dispatchers.Default) { n + 1 })
            val block: suspend CoroutineScope.() -> Int = { n * 2 }
            println(withContext(Dispatchers.Default, block))
        }
        """

        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "TestModule",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            #expect(
                !ctx.diagnostics.diagnostics.map(\.code).contains("KSWIFTK-CORO-0004"),
                "withContext block should lower through the launcher ABI: \(ctx.diagnostics.diagnostics)"
            )
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let normalizedStdout = result.stdout
                .replacingOccurrences(of: "\r\n", with: "\n")
            #expect(normalizedStdout == "plain\n42\n82\n")
        }
    }
}
