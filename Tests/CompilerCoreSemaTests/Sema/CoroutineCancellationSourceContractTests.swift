@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

@Suite
struct AwaitCancellationSourceTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceAndBootstrapPreserveSuspensionAndCancellationChannels(profile: StdlibProfile) throws {
        let source = """
        import kotlinx.coroutines.awaitCancellation
        suspend fun stopUntilCancelled(): Nothing = awaitCancellation()
        """
        let native = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let path = "__bundled_native/AwaitCancellation.kt"
        let declaration = native.first { $0.path == path }
        #expect((declaration != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path.hasSuffix("/AwaitCancellation.kt")
        })
        let routes: [(target: TargetTriple, bundled: Bool)] = [
            (.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, true),
        ]
        for route in routes {
            let user = "await-cancellation-user.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: user, contents: Data(source.utf8))
            let resource = route.bundled && !route.target.isWasm ? declaration : nil
            if let resource {
                _ = manager.addFile(path: resource.path, contents: resource.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "AwaitCancellationSource", inputs: [user], outputPath: "unused.kir",
                    emit: .kirDump, target: route.target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ),
                sourceManager: manager,
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            if profile == .minimal {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-LIB-0036" && $0.message.contains("kotlinx.coroutines.awaitCancellation")
                })
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let owner = ["kotlinx", "coroutines"].map(ctx.interner.intern)
            let name = ctx.interner.intern("awaitCancellation")
            #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 0) == (resource != nil))
            let matches = sema.symbols.lookupAll(fqName: owner + [name])
            try #require(matches.count == 1)
            let function = try #require(matches.first)
            let declaredAt = sema.symbols.symbol(function)?.declSite
            #expect((declaredAt.flatMap { manager.origin(of: $0.start.file) } == .bundledStdlib) == (resource != nil))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.nothingType)
            #expect(signature.isSuspend)

            var parkedCalls = 0
            var throwingWrappers = 0
            for declaration in kir.arena.declarations {
                guard case let .function(record) = declaration else { continue }
                for instruction in record.body {
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { continue }
                    switch ctx.interner.resolve(callee) {
                    case "kk_await_cancellation":
                        #expect(symbol == function)
                        #expect(arguments.count == 1, "Only the hidden continuation crosses this entry")
                        #expect(!canThrow, "Cancellation is transported by resumption, not an outThrown slot")
                        parkedCalls += 1
                    case "kk_coroutine_call_suspend_wrapper":
                        #expect(canThrow, "The suspension wrapper must still propagate resumption failure")
                        throwingWrappers += 1
                    default:
                        break
                    }
                }
            }
            #expect(parkedCalls == 1)
            #expect(throwingWrappers == 1)
        }
    }
}

@Suite
struct JobStatePropertySourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func jobStatePropertiesKeepTheirDirectLinks(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let source = """
        import kotlinx.coroutines.Job
        fun active(job: Job): Boolean = job.isActive
        fun completed(job: Job): Boolean = job.isCompleted
        fun cancelled(job: Job): Boolean = job.isCancelled
        """
        let ctx = try kirContext(
            from: source,
            emit: mode == .none ? .kirDump : .object,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let module = try #require(ctx.kir)
        let ownerFQName = ["kotlinx", "coroutines", "Job"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookupNominal(fqName: ownerFQName))

        for (name, readerName, link) in [
            ("isActive", "active", "kk_job_is_active"),
            ("isCompleted", "completed", "kk_job_is_completed"),
            ("isCancelled", "cancelled", "kk_job_is_cancelled"),
        ] {
            let fqName = ownerFQName + [ctx.interner.intern(name)]
            let candidates = symbols.lookupAll(fqName: fqName)
                .filter { symbols.symbol($0)?.kind == .property }
            #expect(candidates.count == 1)
            let property = try #require(candidates.first)
            #expect(symbols.parentSymbol(for: property) == owner)
            #expect(symbols.propertyType(for: property) == sema.types.booleanType)
            #expect(symbols.isSourceBackedSymbol(property) == (mode != .none))
            #expect(symbols.isSyntheticStubSymbol(property) == (mode == .none))
            #expect(symbols.externalLinkName(for: property) == link)
            #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
                symbol == property && isUserSourceExpr(expression, in: ctx)
            })
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102"
                    && $0.message.contains("'kotlinx.coroutines.Job'")
                    && $0.message.contains("'\(name)'")
            })

            let reader = try findKIRFunction(named: readerName, in: module, interner: ctx.interner)
            #expect(reader.body.contains { instruction in
                guard case let .call(target, callee, _, _, _, _, _, _) = instruction else { return false }
                return target == property && ctx.interner.resolve(callee) == link
            })
        }
    }
}

@Suite
struct YieldSourceTests {
    @Test func sameFQNameUserAliasRemainsAnOrdinarySuspendCall() throws {
        let ctx = makeContextFromSources([
            """
            package kotlinx.coroutines
            suspend fun yield(): Int = 17
            """,
            """
            package sample
            import kotlinx.coroutines.yield as userYield
            suspend fun callUserYield(): Int = userYield()
            """
        ], includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let fqName = ["kotlinx", "coroutines", "yield"].map(ctx.interner.intern)
        let ordinary = try #require(sema.symbols.lookupAll(fqName: fqName).first {
            sema.symbols.symbol($0)?.declSite != nil
        })
        #expect(sema.symbols.externalLinkName(for: ordinary) == nil)
        let sourceCalls = kir.arena.declarations.flatMap { declaration -> [KIRInstruction] in
            guard case let .function(record) = declaration else { return [] }
            return record.body
        }
        #expect(sourceCalls.filter {
            if case let .call(symbol, _, args, _, _, _, _, _) = $0 { return symbol == ordinary && args.isEmpty }
            return false
        }.count == 1)
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!kir.arena.declarations.contains { declaration in
            guard case let .function(record) = declaration else { return false }
            return record.body.contains {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == "kk_coroutine_yield"
                }
                return false
            }
        })
    }

    @Test(arguments: StdlibProfile.allCases)
    func sourceAndBootstrapPreserveSchedulerContinuation(profile: StdlibProfile) throws {
        let source = """
        package sample
        import kotlinx.coroutines.yield as coroutineYield

        suspend fun yield(): Int = 7
        suspend fun ordinary(): Int = yield()
        suspend fun twice() {
            coroutineYield()
            coroutineYield()
        }
        """
        let sourcePath = "__bundled_native/Yield.kt"
        let native = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let declaration = native.first { $0.path == sourcePath }
        #expect((declaration != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path == sourcePath
        })
        let routes: [(target: TargetTriple, bundled: Bool)] = [
            (.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, false),
        ]
        for route in routes {
            let user = "yield-user.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: user, contents: Data(source.utf8))
            let resource = route.bundled ? declaration : nil
            if let resource {
                _ = manager.addFile(path: resource.path, contents: resource.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "YieldSourceTests", inputs: [user], outputPath: "unused.kir",
                    emit: .kirDump, target: route.target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            if profile == .minimal {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-LIB-0036" && $0.message.contains("kotlinx.coroutines.yield")
                })
                continue
            }
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let name = ctx.interner.intern("yield")
            let owner = ["kotlinx", "coroutines"].map(ctx.interner.intern)
            #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 0) == (resource != nil))
            let matches = sema.symbols.lookupAll(fqName: owner + [name])
            try #require(matches.count == 1)
            let function = try #require(matches.first)
            #expect(sema.symbols.isSourceBackedSymbol(function) == (resource != nil))
            #expect(sema.symbols.externalLinkName(for: function) == "kk_coroutine_yield")
            let signature = try #require(sema.symbols.functionSignature(for: function))
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.unitType)
            #expect(signature.isSuspend)
            let ordinary = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("sample"), name]))
            let initialCalls = kir.arena.declarations.flatMap { decl -> [KIRInstruction] in
                guard case let .function(record) = decl else { return [] }
                return record.body
            }
            #expect(initialCalls.filter {
                if case let .call(symbol, _, args, _, _, _, _, _) = $0 { return symbol == function && args.isEmpty }
                return false
            }.count == 2)
            #expect(initialCalls.filter {
                if case let .call(symbol, _, args, _, _, _, _, _) = $0 { return symbol == ordinary && args.isEmpty }
                return false
            }.count == 1)
            try LoweringPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            var schedulerCalls = 0
            for declaration in kir.arena.declarations {
                guard case let .function(record) = declaration else { continue }
                let sentinels = Set(record.body.compactMap { instruction -> KIRExprID? in
                    guard case let .call(_, callee, _, result, _, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "kk_coroutine_suspended" else { return nil }
                    return result
                })
                for instruction in record.body {
                    guard case let .call(symbol, callee, arguments, result?, canThrow, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "kk_coroutine_yield"
                    else { continue }
                    #expect(symbol == function)
                    #expect(arguments.count == 1, "Only the hidden continuation crosses the scheduler entry")
                    #expect(!canThrow)
                    #expect(record.body.contains {
                        if case let .returnIfEqual(lhs, rhs) = $0 { return lhs == result && sentinels.contains(rhs) }
                        return false
                    })
                    schedulerCalls += 1
                }
            }
            #expect(schedulerCalls == 2)
        }
    }
}
