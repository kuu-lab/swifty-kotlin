@testable import CompilerCore
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct BundledStdlibWildcardVisibilityTests {
    @Test(arguments: [false, true], ["", "import kotlinx.io.*", "import kotlinx.io"])
    func minOfResolvesToPublicComparisons(
        allowDefaultStdlibLibrary: Bool, importDirective: String
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        \(importDirective)
        val x = minOf(5L, 3L)
        fun probe(): Int = minOf(5, 3)
        """,
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == allowDefaultStdlibLibrary)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let hidden = sema.symbols.lookupAll(fqName: ["kotlinx", "io", "minOf"].map(ctx.interner.intern))
        #expect(!hidden.isEmpty)
        #expect(hidden.allSatisfy { sema.symbols.symbol($0)?.visibility == .internal })

        var callTypes: [TypeID] = []
        for (exprID, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == KnownCompilerNames(interner: ctx.interner).minOf
            else { continue }
            callTypes.append(try #require(sema.bindings.exprType(for: exprID)))
            let chosen = binding.chosenCallee
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "comparisons", "minOf"])
            #expect(symbol.visibility == .public)
            #expect(!hidden.contains(chosen))
        }
        #expect(callTypes.count == 2)
        #expect(callTypes.contains(sema.types.longType))
        #expect(callTypes.contains(sema.types.intType))
    }

    @Test(arguments: [false, true])
    func explicitInternalImportStillReportsInvisibleAccess(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.io.minOf as internalMin
        fun probe(): Long = internalMin(5L, 3L)
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameModuleInternalWildcardImportRemainsAccessible() throws {
        let ctx = try semaContext(
            from: [
            "package helper\ninternal fun minOf(a: Long, b: Long): Long = 42L",
            "import helper.*\nfun probe(): Long = minOf(5L, 3L)",
        ],
            emit: .executable
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let helper = try #require(ctx.symbol("helper.minOf"))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == helper })
    }

    @Test
    func samePackageInternalStdlibDeclDoesNotShadowWildcardImport() throws {
        let ctx = try semaContext(
            from: [
            """
            package kotlinx.coroutines.flow.internal
            internal open class ChannelFlowImpl<T>
            """,
            """
            package kotlinx.coroutines.flow
            import kotlinx.coroutines.flow.internal.*
            class ChannelAsFlow<T> : ChannelFlowImpl<T>()
            fun take(flow: ChannelFlowImpl<*>): String = "ok"
            """,
        ],
            emit: .executable
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlinx.coroutines.flow.ChannelAsFlow"))
        let supertypes = sema.symbols.directSupertypes(for: owner)
        #expect(supertypes.count == 1)
        let superSymbol = try #require(supertypes.first.flatMap { sema.symbols.symbol($0) })
        #expect(superSymbol.fqName.map(ctx.interner.resolve)
            == ["kotlinx", "coroutines", "flow", "internal", "ChannelFlowImpl"])
    }

    @Test
    func internalStdlibDeclWithoutAlternativeStillReportsInvisibleAccess() throws {
        let ctx = try semaContext(
            from: """
        package kotlinx.coroutines.flow
        class ChannelAsFlow<T> : ChannelFlowImpl<T>()
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }
}
