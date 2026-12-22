@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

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
