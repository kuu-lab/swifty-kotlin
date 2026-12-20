@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

@Suite(.serialized)
struct AtomicIntArraySourceMemberTests {
    @Test(arguments: [false, true])
    func loadAtUsesNominalMemberWithoutExtensionImport(fromArtifact: Bool) throws {
        if fromArtifact { TestStdlibCache.shared.prepare() }
        let artifactPath = fromArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.loadAt as legacyLoadAt

        fun read(values: AtomicIntArray, index: Int): Int =
            values.loadAt(index = index) + values.legacyLoadAt(index = index)
        """, includeStdlib: true, stdlibLibraryPath: artifactPath)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicIntArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == ctx.interner.intern(name) else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        let member = try chosenCallee("loadAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        let legacy = try chosenCallee("legacyLoadAt")
        #expect(legacy != member)
        #expect(sema.symbols.symbol(legacy)?.fqName == package + [ctx.interner.intern("loadAt")])
    }
}
