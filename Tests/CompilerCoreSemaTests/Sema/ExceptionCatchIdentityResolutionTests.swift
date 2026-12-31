@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

@Suite
struct CancellationCatchIdentityTests {
    @Test
    func onlyCanonicalAndSyntheticBootstrapClassesOwnCancellationCatch() throws {
        let ctx = try semaContext(from: "package shadow\nclass CancellationException", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let known = KnownCompilerNames(interner: ctx.interner)
        for name in ["shadow.CancellationException",
                     "kotlin.coroutines.cancellation.CancellationException",
                     "CancellationException"] {
            let id = try #require(ctx.symbol(name))
            let symbol = try #require(sema.symbols.symbol(id))
            let isCancellation = known.isCancellationExceptionSymbol(symbol)
            #expect(isCancellation == (name != "shadow.CancellationException"))
        }
    }

    @Test
    func importedCancellationAliasesBindToTheSameCanonicalCatchClass() throws {
        let ctx = try semaContext(from: """
        package shadow
        class CancellationException : kotlin.Exception()
        typealias LocalAlias = kotlin.coroutines.cancellation.CancellationException
        typealias CoroutineAlias = kotlinx.coroutines.CancellationException
        fun route() {
            try { throw IllegalStateException() }
            catch (_: shadow.CancellationException) {}
            catch (_: LocalAlias) {}
            catch (_: CoroutineAlias) {}
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let known = KnownCompilerNames(interner: ctx.interner)
        let canonical = try #require(ctx.symbol("kotlin.coroutines.cancellation.CancellationException"))
        let shadow = try #require(ctx.symbol("shadow.CancellationException"))
        let userClauses = sema.bindings.catchClauseBindings.filter { isUserSourceExpr($0.key, in: ctx) }
        let bound = userClauses.values.compactMap { binding -> SymbolID? in
            guard case let .classType(c) = sema.types.kind(of: binding.parameterType) else { return nil }
            return c.classSymbol
        }
        #expect(bound.filter { $0 == canonical }.count == 2)
        #expect(bound.filter { $0 == shadow }.count == 1)
        for id in Set(bound) {
            let symbol = try #require(sema.symbols.symbol(id))
            let isCancellation = known.isCancellationExceptionSymbol(symbol)
            #expect(isCancellation == (id == canonical))
        }
    }
}

@Suite
struct ThrowableCatchIdentityTests {
    @Test
    func catchAllClassificationRequiresTheCanonicalThrowableNominal() throws {
        let ctx = try semaContext(from: """
        package shadow
        class Throwable
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let canonicalID = try #require(ctx.symbol("kotlin.Throwable"))
        let shadowID = try #require(ctx.symbol("shadow.Throwable"))
        let canonical = try #require(sema.symbols.symbol(canonicalID))
        let shadow = try #require(sema.symbols.symbol(shadowID))
        #expect(canonical.name == shadow.name)
        let known = KnownCompilerNames(interner: ctx.interner)
        let canonicalCatchAll = known.isThrowableCatchAllSymbol(canonical)
        let shadowCatchAll = known.isThrowableCatchAllSymbol(shadow)
        #expect(canonicalCatchAll)
        #expect(!shadowCatchAll)
    }
}

@Suite
struct CancellationExceptionConstructorSourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func bothSourceAndBootstrapConstructorsKeepTheirRuntimeLinks(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import kotlin.coroutines.cancellation.CancellationException
            fun emptyCancellation(): CancellationException = CancellationException()
            fun textCancellation(): CancellationException = CancellationException("stopped")
            fun causeCancellation(cause: Throwable): CancellationException = CancellationException(cause)
            fun fullCancellation(cause: Throwable): CancellationException = CancellationException("stopped", cause)
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "cancellation", "CancellationException"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let selected = sema.bindings.callBindings
            .filter { expression, _ in isUserSourceExpr(expression, in: ctx) }
            .map { $0.value.chosenCallee }
        #expect(selected.count == 4)
        guard selected.count == 4 else { return }
        var links: Set<String> = []
        for callee in selected {
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.kind == .constructor)
            #expect(sema.symbols.parentSymbol(for: callee) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(callee) == (mode != .none))
            #expect(sema.symbols.isSyntheticStubSymbol(callee) == (mode == .none))
            links.insert(try #require(sema.symbols.externalLinkName(for: callee)))
        }
        #expect(links == [
            "__kk_cancellation_exception_new",
            "__kk_cancellation_exception_new_message",
            "__kk_cancellation_exception_new_cause",
            "__kk_cancellation_exception_new_message_cause",
        ])
        if mode == .none {
            // The bootstrap's constructor order is observable in symbol IDs and metadata.
            // Check relative order, not absolute IDs or additional runtime-link pins.
            let signatures = try selected.sorted { $0.rawValue < $1.rawValue }.map {
                try #require(sema.symbols.functionSignature(for: $0))
            }
            let names = try signatures.map { signature in
                try signature.valueParameterSymbols.map { parameter in
                    let symbol = try #require(sema.symbols.symbol(parameter))
                    return ctx.interner.resolve(symbol.name)
                }
            }
            #expect(names == [[], ["message"], ["message", "cause"], ["cause"]])
            let throwable = try #require(sema.symbols.lookupNominal(
                fqName: ["kotlin", "Throwable"].map(ctx.interner.intern)
            ))
            let cause = sema.types.make(.classType(ClassType(
                classSymbol: throwable, args: [], nullability: .nullable
            )))
            #expect(signatures.map(\.parameterTypes) == [
                [], [sema.types.stringType], [sema.types.stringType, cause], [cause],
            ])
        }
    }
}
