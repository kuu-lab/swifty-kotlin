#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativePlatformFallbackCodegenTests {
    @Test
    func noStdlibPlatformReadsEmitValidLLVMAndObject() throws {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.Platform

        fun main() {
            val unaligned = Platform.canAccessUnaligned
            val little = Platform.isLittleEndian
            val family = Platform.osFamily
            val architecture = Platform.cpuArchitecture
            val memory = Platform.memoryModel
        }
        """
        try expectPlatformBridgeCalls(in: source, [
            "kk_platform_canAccessUnaligned", "kk_platform_isLittleEndian",
            "kk_platform_osFamily", "kk_platform_cpuArchitecture", "kk_platform_memoryModel",
        ])
        try expectPlatformBridgeCalls(in: "fun main() {}\n", [])
    }

    private func expectPlatformBridgeCalls(in source: String, _ expected: Set<String>) throws {
        try withTemporaryFile(contents: source) { path in
            for emit in [EmitMode.llvmIR, .object] {
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent("no-stdlib-empty-\(UUID().uuidString)").path
                defer {
                    try? FileManager.default.removeItem(atPath: outputPath)
                    try? FileManager.default.removeItem(atPath: outputPath + ".ll")
                    try? FileManager.default.removeItem(atPath: outputPath + ".o")
                }
                let context = makeContext(
                    path: path, outputPath: outputPath, emit: emit,
                    optimization: 0, mode: "none"
                )
                try runToKIR(context)
                try LoweringPhase().run(context)
                let kir = try #require(context.kir)
                var seen = Set<String>()
                for declaration in kir.arena.declarations {
                    guard case let .function(function) = declaration else { continue }
                    for instruction in function.body {
                        guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                              context.interner.resolve(callee).hasPrefix("kk_platform_") else { continue }
                        seen.insert(context.interner.resolve(callee))
                        #expect(arguments.count == 1, "Platform bridges require their singleton receiver")
                    }
                }
                #expect(seen == expected)
                try CodegenPhase().run(context)
                #expect(!context.diagnostics.hasError)
            }
        }
    }

    @Test
    func programReadingNoExternalPropertyCallsNoGetter() throws {
        let context = makeContextFromSource("fun main() {}\n")
        try runToLowering(context)
        let kir = try #require(context.kir)
        var getterCalls: [String] = []
        for declaration in kir.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            getterCalls += extractCallees(from: function.body, interner: context.interner).filter {
                $0.hasPrefix("kk_platform_") || $0.hasPrefix("kk_coroutine_") || $0 == "kk_native_heap_get"
            }
        }
        #expect(getterCalls == [])
    }

    @Test
    func externalPropertiesReadTheSameValuesThroughEveryPath() throws {
        let source = """
        @file:OptIn(
            kotlin.experimental.ExperimentalNativeApi::class,
            kotlinx.cinterop.ExperimentalForeignApi::class
        )

        import kotlin.coroutines.coroutineContext
        import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
        import kotlin.native.Platform
        import kotlinx.cinterop.IntVar
        import kotlinx.cinterop.alloc
        import kotlinx.cinterop.free
        import kotlinx.cinterop.nativeHeap
        import kotlinx.coroutines.Job
        import kotlinx.coroutines.isActive
        import kotlinx.coroutines.runBlocking

        inline fun inlineFamily() = Platform.osFamily.name
        inline fun inlineLittleEndian() = Platform.isLittleEndian
        inline fun inlineMarker() = COROUTINE_SUSPENDED
        inline fun inlineHeap() = nativeHeap
        suspend inline fun inlineJob() = coroutineContext[Job] != null

        fun main() {
            println(Platform.osFamily.name != "UNKNOWN")
            println(Platform.isLittleEndian)
            println(Platform.getAvailableProcessors() > 0)
            val family = Platform::osFamily
            println(family.get() == Platform.osFamily)
            println(inlineFamily() == Platform.osFamily.name)
            println(inlineLittleEndian())

            println(COROUTINE_SUSPENDED)
            println(COROUTINE_SUSPENDED === inlineMarker())
            val marker = ::COROUTINE_SUSPENDED
            println(marker.get() === COROUTINE_SUSPENDED)

            for (heap in listOf(nativeHeap, inlineHeap(), ::nativeHeap.get())) {
                val cell = heap.alloc<IntVar>()
                cell.value = 41
                println(cell.value)
                heap.free(cell.ptr)
            }

            runBlocking {
                println(coroutineContext[Job] != null)
                println(inlineJob())
                println(isActive)
                val active = this::isActive
                println(active.get())
            }
        }
        """
        try assertKotlinOutput(
            source, moduleName: "ExternalPropertyReads",
            expected: "true\ntrue\ntrue\ntrue\ntrue\ntrue\nCOROUTINE_SUSPENDED\ntrue\ntrue\n41\n41\n41\ntrue\ntrue\ntrue\ntrue\n"
        )
    }

    @Test(arguments: ["none", "source", "artifact"])
    func platformPropertiesExecuteWithEachStdlibMode(mode: String) throws {
        let headers = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.Platform
        import kotlin.native.Platform.isLittleEndian
        import kotlin.native.OsFamily
        import kotlin.native.CpuArchitecture
        import kotlin.native.MemoryModel
        """
        let body: String
        if mode == "none" {
            body = """
            fun main() {
                val platform = Platform
                val unaligned = Platform.canAccessUnaligned
                val little = isLittleEndian
                val family = kotlin.native.Platform.osFamily
                val architecture = platform.cpuArchitecture
                val memory = Platform.memoryModel
                val processors = Platform.getAvailableProcessors()
            }
            """
        } else {
            body = """
            fun main() {
                val platform = Platform
                println(Platform.canAccessUnaligned)
                println(isLittleEndian)
                println(kotlin.native.Platform.osFamily == OsFamily.UNKNOWN)
                println(platform.cpuArchitecture == CpuArchitecture.UNKNOWN)
                println(Platform.memoryModel == MemoryModel.EXPERIMENTAL)
                try {
                    println(Platform.getAvailableProcessors() > 0)
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
            }
            """
        }
        try withTemporaryFile(contents: headers + "\n" + body) { path in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("platform-stdlib-mode-\(UUID().uuidString)").path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }
            let context = makeContext(
                path: path, outputPath: outputPath, emit: .executable,
                optimization: 0, mode: mode,
                stdlibPath: mode == "artifact" ? try testStdlibArtifactPath() : nil
            )
            try runToKIR(context)
            let userFile = try #require(context.sourceManager.fileID(forPath: path))
            let userErrors = context.diagnostics.diagnostics.filter {
                $0.severity == .error && $0.primaryRange?.start.file == userFile
            }
            #expect(userErrors.isEmpty)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try LinkPhase().run(context)
            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0, "\(result.stderr)")
#if arch(arm64) || arch(x86_64)
            let expected = mode == "none" ? "" : "true\ntrue\nfalse\nfalse\ntrue\ntrue\n"
            #expect(result.stdout == expected)
            if mode != "none" {
                let prefix = "true\ntrue\nfalse\nfalse\ntrue\n"
                for (value, suffix) in [
                    ("7", "true"),
                    ("0", "Available processors has incorrect environment override: 0"),
                    ("-1", "Available processors has incorrect environment override: -1"),
                    ("invalid", "Available processors has incorrect environment override: invalid"),
                    ("2147483648", "Available processors has incorrect environment override: 2147483648"),
                ] {
                    let overridden = try CommandRunner.run(
                        executable: outputPath, arguments: [],
                        environmentOverrides: ["KOTLIN_NATIVE_AVAILABLE_PROCESSORS": value]
                    )
                    #expect(overridden.exitCode == 0, "\(overridden.stderr)")
                    #expect(overridden.stdout == prefix + suffix + "\n")
                }
            }
#else
            Issue.record("Add host expectations for this architecture")
#endif
        }
    }

    private func makeContext(
        path: String, outputPath: String, emit: EmitMode,
        optimization: Int, mode: String, stdlibPath: String? = nil
    ) -> CompilationContext {
        CompilationContext(
            options: CompilerOptions(
                moduleName: "NativePlatformFallback", inputs: [path], outputPath: outputPath,
                emit: emit, target: defaultTargetTriple(),
                optLevel: optimization == 0 ? .O0 : .O2,
                includeStdlib: mode != "none", stdlibLibraryPath: stdlibPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
    }
}
#endif
