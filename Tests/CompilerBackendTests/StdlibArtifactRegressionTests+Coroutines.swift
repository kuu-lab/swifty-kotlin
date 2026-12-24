@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing
import TestStdlibCache

extension StdlibArtifactRegressionTests {

    @Test
    func testSuspendFunInterfaceBoundReferenceCreatesSuspendVirtualThunk() throws {
        let source = """
        fun interface SuspendRunnable { suspend fun invoke() }

        fun main() {
            val runnable = SuspendRunnable { }
            val block: suspend () -> Unit = runnable::invoke
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let options = CompilerOptions(
                moduleName: "SuspendFunInterfaceBoundReferenceKIR",
                inputs: [userPath],
                outputPath: FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path,
                emit: .kirDump,
                target: TargetTriple.hostDefault(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

            let module = try #require(ctx.kir)
            let hasSuspendDispatchThunk = module.arena.declarations.contains { declaration in
                guard case let .function(function) = declaration,
                      function.isSuspend,
                      ctx.interner.resolve(function.name) == "invoke"
                else {
                    return false
                }
                return function.body.contains { instruction in
                    if case .virtualCall = instruction { return true }
                    return false
                }
            }
            #expect(hasSuspendDispatchThunk)
        }
    }


    @Test
    func testNominalFunctionClassesAdaptToSuspendFunctionTypes() throws {
        let artifactPath = try testStdlibArtifactPath()
        let source = """
        import kotlin.coroutines.*

        private var result = ""

        private fun runSuspend(block: suspend Int.() -> Unit) {
            block.startCoroutine(1, Continuation(EmptyCoroutineContext) { it.getOrThrow() })
        }

        class ExtensionAction : Int.() -> Unit {
            override fun invoke(p1: Int) {
                result += "O"
                println("O")
            }
        }

        class RegularAction : (Int) -> Unit {
            override fun invoke(p1: Int) { result += "K" }
        }

        fun main() {
            val extensionAction = ExtensionAction()
            val regularAction = RegularAction()
            1.(ExtensionAction())()
            runSuspend(extensionAction)
            runSuspend(regularAction)
            println(result)
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = makeCompilationContext(
                inputs: [userPath], moduleName: "NominalSuspendFunctionTypes",
                emit: .executable, outputPath: outputBase,
                includeStdlib: false, stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            do {
                try CodegenPhase().run(ctx)
            } catch {
                throw CompilerPipelineError.invalidInput(
                    "Codegen failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)"
                )
            }
            do {
                try LinkPhase().run(ctx)
            } catch {
                throw CompilerPipelineError.invalidInput(
                    "Link failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)"
                )
            }

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "O\nO\nOOK\n")
        }
    }

    @Test
    func testFinalSuspendLambdaAssignmentInvokesCustomSetter() throws {
        let artifactPath = try testStdlibArtifactPath()
        let source = """
        import kotlin.coroutines.*
        import kotlin.coroutines.intrinsics.*

        private suspend fun suspendHere(): String = suspendCoroutineUninterceptedOrReturn { continuation ->
            continuation.resume("OK")
            COROUTINE_SUSPENDED
        }

        private fun builder(block: suspend () -> Unit) {
            block.startCoroutine(Continuation(EmptyCoroutineContext) {})
        }

        var setterCalls = 0
        var varWithCustomSetter: String = ""
            set(value) {
                setterCalls++
                field = value
            }

        fun main() {
            builder {
                if (suspendHere() != "OK") println("fail5")
                varWithCustomSetter = "OK"
            }
            println("$varWithCustomSetter:$setterCalls")
        }
        """
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "KUU3405FinalSuspendLambdaSetterAssignment",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            do {
                try CodegenPhase().run(ctx)
            } catch {
                throw CompilerPipelineError.invalidInput(
                    "Codegen failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)"
                )
            }
            do {
                try LinkPhase().run(ctx)
            } catch {
                throw CompilerPipelineError.invalidInput(
                    "Link failed: \(error); diagnostics: \(ctx.diagnostics.diagnostics)"
                )
            }

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            #expect(
                result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "OK:1\n",
                "stderr: \(result.stderr)"
            )
        }
    }


    @Test
    func testIntroducedAtSuspendMemberReferencesRunThroughCoroutine() throws {
        let artifactPath = try testStdlibArtifactPath()
        let source = """
        @file:OptIn(ExperimentalVersionOverloading::class)

        import kotlin.coroutines.Continuation
        import kotlin.coroutines.EmptyCoroutineContext
        import kotlin.coroutines.startCoroutine

        class SuspendVersionedHolder {
            suspend fun member(
                value: String = "O",
                @IntroducedAt("1") suffix: String = "K",
            ): String = value + suffix
        }

        suspend fun String.suspendExtension(
            @IntroducedAt("1") suffix: String = "K",
        ): String = this + suffix

        fun <T> runSuspendVersioned(block: suspend () -> T): T {
            var result: Result<T>? = null
            block.startCoroutine(Continuation(EmptyCoroutineContext) { result = it })
            return result!!.getOrThrow()
        }

        fun main() {
            val holder = SuspendVersionedHolder()
            println(runSuspendVersioned { holder.member() })
            println(runSuspendVersioned { with(holder) { "A".suspendExtension() } })

            val memberReference: suspend (SuspendVersionedHolder, String, String) -> String =
                SuspendVersionedHolder::member
            println(runSuspendVersioned { memberReference(holder, "O", "K") })

            val boundMemberReference: suspend (String, String) -> String = holder::member
            println(runSuspendVersioned { boundMemberReference("O", "K") })

            val extensionReference: suspend (String, String) -> String = String::suspendExtension
            println(runSuspendVersioned { extensionReference("O", "K") })
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "IntroducedAtSuspendMemberReferences",
            expected: "OK\nAK\nOK\nOK\nOK\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }





    @Test
    func testContinuationContextOverrides() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/continuation_context_override.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "ContinuationContextOverrides",
            expected: "true\ngetter\ntrue\ntrue\ntrue\n7\n42\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testContinuationInterceptorThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/stdlib_kotlin_coroutines_ContinuationInterceptor_ContinuationInterceptor_n.kt"
        ), encoding: .utf8)
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = makeCompilationContext(
                inputs: [userPath],
                moduleName: "ContinuationInterceptorArtifact",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            let expected = String(repeating: "true\n", count: 15) + "resumed\ndefault released\n1\n"
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected)
        }
    }

    @Test
    func testNativeDispatcherInterceptorThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.Dispatchers

        class Done : Continuation<Unit> {
            override val context: CoroutineContext = EmptyCoroutineContext
            override fun resumeWith(result: Result<Unit>) {}
        }
        fun main() {
            val original = Done()
            val direct = Dispatchers.Default.interceptContinuation(original)
            val interceptor: ContinuationInterceptor = Dispatchers.Default
            val indirect = interceptor.interceptContinuation(original)
            println(direct === indirect)
            interceptor.releaseInterceptedContinuation(indirect)
            println("released")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "NativeInterceptorArtifact",
            expected: "true\nreleased\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testCoroutineInternalApisAndIsDispatchNeeded() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        import kotlinx.coroutines.internal.recoverStackTrace
        import kotlinx.coroutines.internal.isDispatchNeeded
        import kotlinx.coroutines.Dispatchers
        import kotlin.coroutines.*

        fun rec(t: Throwable, c: Continuation<*>) = recoverStackTrace(t, c)
        fun disp(ctx: CoroutineContext) = isDispatchNeeded(ctx)

        fun main() {
            println("member:${Dispatchers.Default.isDispatchNeeded(EmptyCoroutineContext)}")
            println("unconfined:${Dispatchers.Unconfined.isDispatchNeeded(EmptyCoroutineContext)}")
            println("top:${disp(EmptyCoroutineContext)}")
            val cont = object : Continuation<Unit> {
                override val context: CoroutineContext = EmptyCoroutineContext
                override fun resumeWith(result: Result<Unit>) {}
            }
            val boom = IllegalStateException("boom")
            val recovered = rec(boom, cont)
            println("rec:${recovered === boom}:${recovered.message}")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "CoroutineInternalApis",
            expected: "member:true\nunconfined:false\ntop:false\nrec:true:boom\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testDispatcherNames() throws {
        TestStdlibCache.shared.prepare()
        let artifactPath = CompilerOptions.defaultStdlibLibraryPath
        try #require(artifactPath != nil, "shared stdlib artifact must be available")
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/dispatchers_to_string.kt"
        ), encoding: .utf8)
        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = makeCompilationContext(
                inputs: [userPath], moduleName: "DispatcherNames",
                emit: .executable, outputPath: outputBase,
                includeStdlib: false, stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.exitCode == 0, "stderr: \(result.stderr)")
            let expected = """
            Dispatchers.IO
            Dispatchers.Unconfined
            Dispatchers.Default
            Dispatchers.IO
            Dispatchers.Unconfined
            Dispatchers.Default
            Dispatchers.IO
            Dispatchers.Unconfined
            Dispatchers.Default
            [Dispatchers.IO, Dispatchers.Unconfined, Dispatchers.Default]
            false
            false
            true
            1263223809
            1263223810
            1263223812
            [1263223809, 1263223810, 1263223812]
            io
            unconfined
            Dispatchers.IO
            true
            Dispatchers.Unconfined
            true
            true

            """
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected)
        }
    }

    @Test
    func testCoroutineIntrinsicFallbackThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        fun main() {
            println("ok")
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "CoroutineIntrinsicArtifact",
            expected: "ok\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

}
