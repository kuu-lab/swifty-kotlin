@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport
import RuntimeABI

@Suite
struct CoroutineJvmApisTests {
    @Test
    func testJvmCoroutineApis() throws {
        let source = """
        import java.util.concurrent.Executor
        import java.util.concurrent.ExecutorService
        import java.util.concurrent.CompletableFuture
        import java.util.concurrent.CompletionStage
        import kotlinx.coroutines.*
        import kotlinx.coroutines.debug.DebugProbes
        import kotlinx.coroutines.future.*

        class CustomDispatcher(override val executor: Executor) : ExecutorCoroutineDispatcher() {
            override fun close() {}
        }

        fun testExecutors(e: Executor, es: ExecutorService, d: CoroutineDispatcher) {
            val d1: CoroutineDispatcher = e.asCoroutineDispatcher()
            val d2: ExecutorCoroutineDispatcher = es.asCoroutineDispatcher()
            val exec: Executor = d.asExecutor()
            val custom = CustomDispatcher(e)
            custom.close()
        }

        fun testBlockingEventLoop() {
            val loop = BlockingEventLoop()
            val loopWithThread = BlockingEventLoop("main")
        }

        fun testDebugProbes() {
            DebugProbes.install()
            DebugProbes.enableCreationStackTraces = true
            DebugProbes.sanitizeStackTraces = true
            val installed: Boolean = DebugProbes.isInstalled
            DebugProbes.dumpCoroutines()
            val list = DebugProbes.dumpCoroutinesInfo()
            val res = DebugProbes.withDebugProbes { 123 }
            DebugProbes.uninstall()
        }

        suspend fun testFutureInterop(d: Deferred<Any?>, j: Job, cs: CompletionStage<String>, cf: CompletableFuture<Int>) {
            val f1: CompletableFuture<Any?> = d.asCompletableFuture()
            val f2: CompletableFuture<Unit> = j.asCompletableFuture()
            val def: Deferred<String> = cs.asDeferred()
            val s: String = cs.await()
            val f3: CompletableFuture<Int> = future { 10 }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "JVM coroutine APIs must type-check: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func testWildcardImportTypeResolutionDisambiguatesSameNameAcrossPackages() throws {
        let source = """
        package test
        import kotlin.native.concurrent.*
        fun preserveFuture(value: Future<Int>): Future<Int> = value
        """
        TestStdlibCache.shared.prepare()
        try withTemporaryFile(contents: source) { path in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let options = CompilerOptions(
                moduleName: "TestModule",
                inputs: [path],
                outputPath: destination,
                emit: .kirDump,
                target: TargetTriple.hostDefault(),
                includeStdlib: true,
                stdlibLibraryPath: CompilerOptions.defaultStdlibLibraryPath
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try SemaPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError, "preserveFuture must type-check without error: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let syms = sema.symbols.lookupByShortName(ctx.interner.intern("preserveFuture"))
            let fnSymbol = try #require(syms.first)
            let sig = try #require(sema.symbols.functionSignature(for: fnSymbol))
            let paramType = sig.parameterTypes[0]
            guard case let .classType(ct) = sema.types.kind(of: paramType), let cInfo = sema.symbols.symbol(ct.classSymbol) else {
                Issue.record("Expected class type for parameter")
                return
            }
            let fq = cInfo.fqName.map { ctx.interner.resolve($0) }.joined(separator: ".")
            #expect(fq == "kotlin.native.concurrent.Future")
        }
    }
}

@Suite
struct CoroutineDispatcherSourceMigrationTests {
    @Test
    func dispatcherSurfaceIsSourceBacked() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*
        import java.util.concurrent.Executor
        import java.util.concurrent.ExecutorService

        fun views(dispatcher: CoroutineDispatcher, executor: Executor, service: ExecutorService) {
            val io: CoroutineDispatcher = Dispatchers.IO
            val unconfined: CoroutineDispatcher = Dispatchers.Unconfined
            val main: CoroutineDispatcher = Dispatchers.Main.immediate
            val limited: CoroutineDispatcher = dispatcher.limitedParallelism(parallelism = 2)
            val single: CoroutineDispatcher = newSingleThreadContext(name = "single")
            val fixed: CoroutineDispatcher = newFixedThreadPoolContext(nThreads = 2, name = "fixed")
            val scheduled: CoroutineDispatcher = newScheduledThreadPoolContext(nThreads = 2, name = "scheduled")
            val adapted: CoroutineDispatcher = executor.asCoroutineDispatcher()
            val adaptedService: CoroutineDispatcher = service.asCoroutineDispatcher()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let package = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        struct DeclarationExpectation {
            let name: String
            let parentName: String?
            let fileName: String
            let expectedSymbolCount: Int
            init(_ name: String, parent: String? = nil, fileName: String, expectedSymbolCount: Int) {
                self.name = name
                self.parentName = parent
                self.fileName = fileName
                self.expectedSymbolCount = expectedSymbolCount
            }
        }
        let declarations: [DeclarationExpectation] = [
            DeclarationExpectation("Dispatchers", fileName: "Dispatchers.kt", expectedSymbolCount: 1),
            DeclarationExpectation("immediate", parent: "MainCoroutineDispatcher", fileName: "MainCoroutineDispatcher.kt", expectedSymbolCount: 1),
            DeclarationExpectation("limitedParallelism", fileName: "CoroutineDispatcher.kt", expectedSymbolCount: 1),
            DeclarationExpectation("newSingleThreadContext", fileName: "ThreadPoolDispatcher.kt", expectedSymbolCount: 1),
            DeclarationExpectation("newFixedThreadPoolContext", fileName: "ThreadPoolDispatcher.kt", expectedSymbolCount: 1),
            DeclarationExpectation("newScheduledThreadPoolContext", fileName: "ThreadPoolDispatcher.kt", expectedSymbolCount: 1),
            DeclarationExpectation("asCoroutineDispatcher", fileName: "Executors.kt", expectedSymbolCount: 2),
        ]
        for declaration in declarations {
            let fqName = package
                + (declaration.parentName.map { [ctx.interner.intern($0)] } ?? [])
                + [ctx.interner.intern(declaration.name)]
            let symbols = sema.symbols.lookupAll(fqName: fqName)
            #expect(symbols.count == declaration.expectedSymbolCount)
            for symbol in symbols {
                let info = try #require(sema.symbols.symbol(symbol))
                #expect(!info.flags.contains(.synthetic))
                let file = try #require(sema.symbols.sourceFileID(for: symbol))
                #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlinx/coroutines/\(declaration.fileName)")
            }
        }
        for name in ["Default", "IO", "Unconfined", "Main"] {
            let symbols = sema.symbols.lookupAll(fqName: package + ["Dispatchers", name].map(ctx.interner.intern))
            #expect(symbols.count == 1)
            let symbol = try #require(symbols.first)
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.synthetic) == false)
        }
    }
}

@Suite
struct CoroutineExceptionHandlerSourceTests {
    @Test
    func nominalIsInterfaceSupportingDelegationFactoryAndLookup() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.AbstractCoroutineContextElement
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.CoroutineExceptionHandler
        import kotlin.coroutines.EmptyCoroutineContext

        class Collector : AbstractCoroutineContextElement(CoroutineExceptionHandler.Key), CoroutineExceptionHandler {
            override fun handleException(context: CoroutineContext, exception: Throwable) {}
        }

        class Delegating(inner: CoroutineExceptionHandler) : CoroutineExceptionHandler by inner

        fun probe() {
            val collector = Collector()
            val delegating = Delegating(collector)
            delegating.handleException(EmptyCoroutineContext, RuntimeException("delegated"))
            val factory = CoroutineExceptionHandler { _, _ -> }
            factory.handleException(EmptyCoroutineContext, RuntimeException("factory"))
            val combined: CoroutineContext = collector + EmptyCoroutineContext
            combined[CoroutineExceptionHandler]
            combined[CoroutineExceptionHandler.Key]
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineExceptionHandler"].map(ctx.interner.intern)
        let nominals = sema.symbols.lookupAll(fqName: fqName).filter { id in
            let kind = sema.symbols.symbol(id)?.kind
            return kind == .interface || kind == .class
        }
        let handlerSymbol = try #require(nominals.first)
        #expect(
            sema.symbols.symbol(handlerSymbol)?.kind == .interface,
            "Expected CoroutineExceptionHandler to be an interface so `by`-delegation and `object :` implementations resolve (KUU-4361)"
        )
        #expect(
            sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")]).isEmpty,
            "Interfaces must not carry the synthetic runtime-box constructor"
        )

        let companion = try #require(sema.symbols.companionObjectSymbol(for: handlerSymbol))
        #expect(sema.symbols.externalLinkName(for: companion) == runtimeABIName(.exceptionHandlerKey))
        let handleException = try #require(sema.symbols.lookup(
            fqName: fqName + [ctx.interner.intern("handleException")]
        ))
        #expect(sema.symbols.externalLinkName(for: handleException) == "kk_exception_handler_invoke")
    }
}

@Suite
struct RunBlockingContextSourceTests {
    private func fixture(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return String(decoding: try Data(contentsOf: root.appendingPathComponent(
            "Tests/CompilerBackendTests/Fixtures/RunBlockingContext/" + name
        )), as: UTF8.self)
    }

    @Test func canonicalSourceHasDefaultContextAndGenericSuspendReceiverBlock() throws {
        let ctx = try semaContext(from: "import kotlinx.coroutines.*\nfun f(): Int = runBlocking { 1 }", includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owners = sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "runBlocking"].map(ctx.interner.intern))
        let owner = try #require(owners.count == 1 ? owners.first : nil)
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        #expect(sema.symbols.externalLinkName(for: owner) == nil)
        let signature = try #require(sema.symbols.functionSignature(for: owner))
        #expect(signature.parameterTypes.count == 2 && signature.typeParameterSymbols.count == 1)
        #expect(signature.valueParameterHasDefaultValues == [true, false])
        guard case let .classType(context) = sema.types.kind(of: signature.parameterTypes[0]),
              case let .functionType(block) = sema.types.kind(of: signature.parameterTypes[1]) else {
            Issue.record("runBlocking must expose CoroutineContext + suspend receiver block")
            return
        }
        #expect(sema.symbols.symbol(context.classSymbol)?.fqName.map(ctx.interner.resolve)
                == ["kotlin", "coroutines", "CoroutineContext"])
        #expect(block.isSuspend && block.params.isEmpty && block.receiver != nil)
        #expect(block.returnType == signature.returnType)
        let file = try #require(sema.symbols.sourceFileID(for: owner))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlinx/coroutines/Builders.kt")
    }

    @Test(arguments: [false, true])
    func genericResultsStoredCapturesAndReorderedNamesUseCanonicalOwner(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        // Original fixture is byte-identical to the actual Kotlin 2.3.10 JVM control.
        let ctx = try semaContext(from: try fixture("CompilerControls.kt"), includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owners = sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "runBlocking"].map(ctx.interner.intern))
        let owner = try #require(owners.count == 1 ? owners.first : nil)
        if useArtifact {
            #expect(sema.symbols.symbol(owner)?.flags.contains(.importedLibrary) == true,
                    "A source fallback cannot satisfy the artifact lane")
        } else { #expect(sema.symbols.isSourceBackedSymbol(owner)) }
        #expect(sema.symbols.functionSignature(for: owner)?.valueParameterHasDefaultValues == [true, false])
    }

    @Test(arguments: [false, true])
    func bridgePreservesOpaqueSuspendValuesAndExactPhysicalThrowSignature(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        // `.kirDump` elides bundled stdlib bodies, which is where the
        // canonical `runBlocking` calls `__kk_run_blocking_context`. Drive a
        // real emit mode so both lanes materialize the bridge.
        let ctx = try kirContext(from: try fixture("CompilerControls.kt"), emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        let calls = functions.flatMap(\.body).compactMap { instruction -> (String, [KIRExprID])? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
            return (ctx.interner.resolve(callee), arguments)
        }
        let bridges = calls.filter { $0.0 == "__kk_run_blocking_context" }
        try #require(!bridges.isEmpty)
        // The env slot must denote literal 0. Source lowering passes the
        // literal expression itself; artifact bodies decode it as a
        // temporary bound by an earlier constValue/copy — resolve bindings
        // inside the owning function.
        func envPlaceholderIsZero(_ exprID: KIRExprID, in body: [KIRInstruction]) -> Bool {
            var pending = [exprID]
            var seen = Set<KIRExprID>()
            while let current = pending.popLast(), seen.insert(current).inserted {
                if module.arena.expr(current) == .intLiteral(0) { return true }
                for instruction in body {
                    switch instruction {
                    case let .constValue(result, value)
                        where result == current && value == .intLiteral(0):
                        return true
                    case let .copy(source, destination) where destination == current:
                        pending.append(source)
                    default:
                        continue
                    }
                }
            }
            return false
        }
        func bindingsDescription(for exprID: KIRExprID, in body: [KIRInstruction]) -> String {
            body.enumerated().compactMap { index, instruction in
                switch instruction {
                case let .constValue(result, value) where result == exprID:
                    return "[\(index)] constValue r\(result.rawValue) = \(value)"
                case let .copy(source, destination)
                    where destination == exprID || source == exprID:
                    return "[\(index)] copy r\(source.rawValue) -> r\(destination.rawValue)"
                default:
                    return nil
                }
            }.joined(separator: "; ")
        }
        for function in functions {
            for instruction in function.body {
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_run_blocking_context"
                else { continue }
                // KIR models outThrown separately; LLVM physical signature adds slot 4.
                #expect(arguments.count == 3)
                if arguments.count == 3 {
                    #expect(
                        envPlaceholderIsZero(arguments[2], in: function.body),
                        "runBlocking bridge env argument must denote literal 0; expr=\(module.arena.expr(arguments[2])); bindings={\(bindingsDescription(for: arguments[2], in: function.body))}"
                    )
                }
            }
        }
        #expect(calls.contains { $0.0 == "kk_suspend_function_create" },
                "Stored/captured suspend values must retain their resumable entry")
        let abi = try #require(RuntimeABISpec.allFunctions.first { $0.name == "__kk_run_blocking_context" })
        #expect(abi.parameters.map(\.type) == [.intptr, .intptr, .intptr, .nullableIntptrPointer])
        #expect(abi.returnType == .intptr && abi.isThrowing)
    }

    @Test(arguments: ["val bad: Int = runBlocking(context = 3) { 1 }",
                      "val body: suspend CoroutineScope.() -> Int = { 1 }; val bad: String = runBlocking(block = body)",
                      "val body: suspend CoroutineScope.(Int) -> Int = { value -> value }; runBlocking(block = body)"])
    func invalidContextStoredResultAndBlockArityAreRejected(body: String) throws {
        let ctx = try semaContext(from: "import kotlinx.coroutines.*\nfun f() { " + body + " }", expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func userHomonymKeepsDeclaredResultAndIsNeverRewrittenToPrivateBridge() throws {
        let ctx = try kirContext(from: """
        package user1765
        import kotlin.coroutines.*
        import kotlinx.coroutines.CoroutineScope
        fun runBlocking(context: CoroutineContext = EmptyCoroutineContext,
                        block: suspend CoroutineScope.() -> Int): String = "custom"
        fun main() {
            val block: suspend CoroutineScope.() -> Int = { 42 }
            val result: String = runBlocking(block = block)
            println(result)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let main = try #require(findAllKIRFunctions(in: module).first {
            ctx.interner.resolve($0.name) == "main"
        })
        #expect(!extractCallees(from: main.body, interner: ctx.interner).contains("__kk_run_blocking_context"))
    }
}

@Suite
struct WorkerExecuteReceiverTests {
    @Test(arguments: [false, true])
    func rejectsBoundAndOpaqueJobs(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.Worker
        class Job {
            fun run(input: Int): Int = input + 7
            fun probe(worker: Worker) {
                worker.execute(TransferMode.SAFE, { 35 }, this::run)
                worker.execute(TransferMode.SAFE, { 35 }, ::run)
                worker.execute(TransferMode.SAFE, { 35 }, Job()::run)
                val value: (Int) -> Int = { it + 7 }
                worker.execute(TransferMode.SAFE, { 35 }, value)
            }
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0430", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0430" })
    }

    @Test(arguments: [false, true])
    func rejectsTransitiveJobCaptures(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try kirContext(
            from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.withWorker
        fun probe() = withWorker {
            val seed = 7
            fun captured(input: Int): Int = input + seed
            val callback: (Int) -> Int = { it + 7 }
            execute(TransferMode.SAFE, { 35 }) { input -> run { input + seed } }
            execute(TransferMode.SAFE, { 35 }, ::captured)
            execute(TransferMode.SAFE, { 35 }) { input -> run { callback(input) } }
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0430", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 3, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0430" })
    }

    @Test(arguments: [false, true])
    func rejectsOnlyCapturingJob(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.Worker
        import kotlin.native.concurrent.withWorker

        fun job(input: Int): Int = input + 7
        fun probe() {
            val seed = 35
            withWorker {
                execute(TransferMode.SAFE, { seed }) { input -> input + 7 }
                this.execute<Int, Int>(TransferMode.SAFE, { seed }, ::job)
                execute(TransferMode.SAFE, { seed }) { input -> input + seed }
            }
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0430", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0430")
    }

    @Test(arguments: [false, true])
    func acceptsNonCapturingPrimitiveJob(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try withTemporaryFile(contents: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.Worker

        fun probe(worker: Worker): Int {
            val future = worker.execute(TransferMode.SAFE, { 21 }) { input -> input * 2 }
            return future.result
        }
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
            // KUU-3849: a primitive-parameter job lambda is boxed for the
            // erased function-value ABI before this call lowers, so its KIR
            // captureArguments hold the (fnPtr, closureRaw) ABI slot rather
            // than semantic captures. The Worker.execute check must read the
            // underlying lambda's definition-site captures via unboxedSymbol
            // instead of reporting SEMA-0430 for that ABI slot.
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func receiverMemberWinsOverUserExtension(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.Worker
        import kotlin.native.concurrent.Future
        import kotlin.native.concurrent.withWorker

        fun <T, R> Worker.execute(mode: TransferMode, producer: () -> T, job: (T) -> R): String = "extension"
        fun probe() = withWorker {
            val implicit: Future<Int> = execute(TransferMode.SAFE, { 35 }) { it + 7 }
            val explicit: Future<Int> = this.execute(TransferMode.SAFE, { 35 }) { it + 7 }
            implicit.result + explicit.result
        }
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func consumeImplicitItUsesReceiverTypeArgument(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        @file:OptIn(kotlin.native.concurrent.ObsoleteWorkersApi::class)
        import kotlin.native.concurrent.TransferMode
        import kotlin.native.concurrent.withWorker

        fun probe(): Int = withWorker {
            val result: Int = execute(TransferMode.SAFE, { 40 }) { it + 1 }.consume { it + 1 }
            result
        }
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
