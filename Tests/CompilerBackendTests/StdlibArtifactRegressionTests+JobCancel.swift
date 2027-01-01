@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testJobCancelApplicability(useArtifact: Bool) throws {
        let library = useArtifact ? try Self.buildStdlibArtifact() : nil
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*
        class Lookalike { fun cancel(cause: Int) {} }
        class Custom : JobSupport(true) {
            override fun cancel(cause: CancellationException?) { super<JobSupport>.cancel(cause) }
            override fun completeExceptionally(exception: Any?): Boolean =
                super<JobSupport>.completeExceptionally(exception)
        }
        fun valid(job: Job, child: CompletableJob, support: JobSupport, cause: CancellationException, t: Throwable) {
            job.cancel()
            job.cancel(null)
            job.cancel(cause)
            child.cancel(cause = cause)
            support.cancel(cause)
            job.cancel("message")
            job.cancel(message = "message")
            child.cancel("message")
            child.cancel(message = "message")
            child.cancel("message", t)
            Lookalike().cancel(42)
            Custom().cancel(cause)
        }
        fun badInt(job: Job) = job.cancel(42)
        fun badBoolean(job: CompletableJob) = job.cancel(true)
        fun badThrowable(job: Job, failure: Throwable) = job.cancel(failure)
        fun badSupport(job: JobSupport) = job.cancel(42)
        """, expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.", count: 4)],
            includeStdlib: !useArtifact, stdlibLibraryPath: library)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let errors = ctx.errorDiagnostics.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }
        #expect(errors.sorted() == [22, 23, 24, 25])
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let name = ctx.interner.intern("cancel")
        let candidates = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job"), name])
        let typed = try #require(candidates.first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        })
        let signature = try #require(sema.symbols.functionSignature(for: typed))
        let cancellation = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "coroutines", "cancellation", "CancellationException"].map(ctx.interner.intern)
        ))
        let cause = sema.types.make(.classType(ClassType(classSymbol: cancellation, args: [], nullability: .nullable)))
        #expect(signature.parameterTypes == [cause])
        #expect(signature.valueParameterHasDefaultValues == [true])
        for (owner, slots, base) in [("Job", 13, 5), ("JobSupport", 19, 6)] {
            let path = root + [ctx.interner.intern(owner)]
            let symbol = try #require(sema.symbols.lookupNominal(fqName: path))
            let layout = try #require(sema.symbols.nominalLayout(for: symbol))
            #expect(layout.vtableSize == slots)
            let methods = sema.symbols.lookupAll(fqName: path + [name])
            #expect(methods.count == 2)
            let empty = try #require(methods.first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
            })
            let withCause = try #require(methods.first { $0 != empty })
            #expect(layout.vtableSlots[empty] == base)
            #expect(layout.vtableSlots[withCause] == base + 1)
            #expect(sema.symbols.externalLinkName(for: empty) == "__kk_job_cancel_checked")
            #expect(isHiddenByDeprecationOrVersionAnnotation(empty, symbols: sema.symbols))
            if owner == "JobSupport" {
                #expect(sema.symbols.symbol(withCause)?.visibility == .internal)
                #expect(sema.symbols.functionSignature(for: withCause)?.parameterTypes == [sema.types.nullableAnyType])
                #expect(sema.symbols.externalLinkName(for: withCause) == "__kk_job_cancel_with_cause_checked")
                try checkLegacyJobSupportSlot(withCause, in: ctx)
                if !useArtifact {
                    let path = "__bundled_kotlinx/coroutines/JobSupport.kt"
                    let legacy = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
                        guard case let .call(callee, _, _, _) = expr,
                              case let .nameRef(calleeName, _) = ast.arena.expr(callee) else { return false }
                        return calleeName == name
                    }
                    #expect(legacy.count == 2)
                    #expect(legacy.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == withCause })
                }
            }
        }
        let message = try #require(sema.symbols.lookupAll(fqName: root + [name]).first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 2
        })
        let calls = memberCallExprIDs(named: "cancel", in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner)
        let selected = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(selected.filter { $0 == typed }.count == 6)
        #expect(selected.filter { $0 == message }.count == 5)
        let local = try #require(ctx.symbol("Lookalike.cancel"))
        let custom = try #require(ctx.symbol("Custom.cancel"))
        #expect(selected.contains(local))
        #expect(selected.contains(custom))
    }

    private func checkLegacyJobSupportSlot(_ method: SymbolID, in ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Custom"))
        let layout = try #require(sema.symbols.nominalLayout(for: child))
        // Keep the old physical reference and also verify the current checked
        // reference; unrelated links or wrong slots must not match.
        let signature = "F1<RLkotlinx.coroutines.JobSupport;,Q<A>,U>"
        for (link, slot, shape, accepts) in [
            ("kk_job_cancel_with_cause", 7, signature, true),
            ("__kk_job_cancel_with_cause_checked", 7, signature, true),
            ("kk_job_cancel", 7, signature, false),
            ("kk_job_cancel_with_cause", 8, signature, false),
            ("kk_job_cancel_with_cause", 7, "F1<RLkotlinx.coroutines.JobSupport;,I,U>", false),
        ] {
            let legacy = RuntimeExternalVTableReference(
                fqName: ["kotlinx", "coroutines", "JobSupport", "cancel"].map(ctx.interner.intern),
                arity: 1, typeSignature: shape,
                externalLinkName: link, slot: slot, metadataPath: "legacy.kklib"
            )
            let pending = NominalLayout(
                objectHeaderWords: layout.objectHeaderWords, instanceFieldCount: layout.instanceFieldCount,
                instanceSizeWords: layout.instanceSizeWords, fieldOffsets: layout.fieldOffsets,
                vtableSlots: layout.vtableSlots.filter { $0.key != method }, itableSlots: layout.itableSlots,
                vtableSize: layout.vtableSize, itableSize: layout.itableSize, superClass: layout.superClass,
                pendingRuntimeExternalSlots: [legacy]
            )
            let diagnostics = DiagnosticEngine()
            let files = Set(ctx.sourceManager.fileIDs().filter {
                ctx.sourceManager.origin(of: $0)?.isBundledStdlib == true
            }.map(\.rawValue))
            let resolved = DataFlowSemaPhase().resolveRuntimeProviderLayout(
                pending, inheritedBy: child, symbols: sema.symbols, types: sema.types,
                interner: ctx.interner, diagnostics: diagnostics, bundledSourceFileIDs: files
            )
            #expect(diagnostics.hasError == !accepts)
            #expect(resolved.vtableSlots[method] == (accepts ? 7 : nil))
            if !accepts { #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0024"]) }
        }
    }

    @Test(arguments: [false, true], [0, 2])
    func testJobCancelMessageAndCause(useArtifact: Bool, optimization: Int) throws {
        try assertStdlibArtifactDiffCase(
            "job_cancel.kt",
            moduleName: "JobCancel",
            expected: "ordinary\nnamed\nnamed-job\ncompletable\nouter\ntrue\ntrue\ntrue\ntrue\ntrue\nthrough-extension\ntrue\ntrue\n42\ntrue\ntask\ntrue\n",
            useArtifact: useArtifact,
            optimization: optimization,
            checkEmptyStderr: true
        )
    }

    @Test
    func testJobCancelBootstrapProviderWithFreshConsumer() throws {
        let provider = """
        package legacy
        import kotlinx.coroutines.Job
        fun cancelWithoutCause(job: Job) = job.cancel()
        fun cancelWithCause(job: Job, cause: Any?) = job.cancel(cause)
        """
        let consumer = """
        import kotlinx.coroutines.*
        import legacy.*
        fun main() {
            val first: Job = Job()
            cancelWithoutCause(first)
            println(first.isCancelled)
            val failure = IllegalArgumentException("original")
            val second: Job = Job()
            cancelWithCause(second, failure)
            println(second.getCancellationException().cause === failure)
            val support: JobSupport = JobImpl()
            println(support.completeExceptionally(failure))
            println(support.getCancellationException().cause === failure)
            val parent: JobSupport = JobImpl()
            parent.childCancelled(failure)
            println(parent.getCancellationException().cause === failure)
            val typed: JobSupport = JobImpl()
            val cause = CancellationException("typed")
            typed.cancel(cause)
            println(typed.getCancellationException() === cause)
        }
        """
        try withCompiledLibrary(
            source: provider, moduleName: "LegacyJobProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            try withTemporaryFile(contents: consumer) { input in
                let directory = try makeBackendTestTemporaryDirectory()
                defer { try? FileManager.default.removeItem(at: directory) }
                let output = directory.appendingPathComponent("consumer").path
                let options = CompilerOptions(
                    moduleName: "JobConsumer", inputs: [input], outputPath: output,
                    emit: .executable, searchPaths: [library], target: defaultTargetTriple(),
                    includeStdlib: false, stdlibLibraryPath: try Self.buildStdlibArtifact(),
                    allowDefaultStdlibLibrary: false
                )
                let result = try compileAndRunBackendExecutable(options: options, executable: output)
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stderr.isEmpty)
                #expect(result.stdout == "true\ntrue\ntrue\ntrue\ntrue\ntrue\n")
            }
        }
    }
}
