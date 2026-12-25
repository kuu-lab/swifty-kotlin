@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowElementTerminalResolutionTests {
    @Test func callsUseDeclaredSuspendExtensionsAndKeepElementTypes() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.first
        import kotlinx.coroutines.flow.firstOrNull
        import kotlinx.coroutines.flow.single

        suspend fun <T> head(flow: Flow<T>): T = flow.first()
        suspend fun one(flow: Flow<Int>?): Int? = flow?.single()
        suspend fun optional(flow: Flow<String>): String? = flow.firstOrNull()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["first", "single", "firstOrNull"])
        var seen: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, callRange), let .safeMemberCall(_, name, _, _, callRange):
                (callee, range) = (name, callRange)
            default:
                continue
            }
            let shortName = ctx.interner.resolve(callee)
            guard names.contains(shortName),
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlinx", "coroutines", "flow", shortName])
            #expect(signature.isSuspend)
            #expect(signature.parameterTypes.isEmpty)
            #expect(binding.substitutedTypeArguments.count == 1)
            seen.insert(shortName)
        }
        #expect(seen == names)
    }

    @Test func userExtensionWinsAndExplicitBundledAliasStillResolves() throws {
        let ctx = try semaContext(from: """
        package terminalprobe

        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.first as bundledFirst

        private fun Flow<Int>.first(): String = "user"
        fun preferred(flow: Flow<Int>): String = flow.first()
        suspend fun bundled(flow: Flow<Int>): Int = flow.bundledFirst()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: [String: [String]] = [:]
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, range)? = ast.arena.expr(id),
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners[ctx.interner.resolve(callee)] = symbol.fqName.map(ctx.interner.resolve)
        }
        #expect(owners["first"] == ["terminalprobe", "first"])
        #expect(owners["bundledFirst"] == ["kotlinx", "coroutines", "flow", "first"])
    }

    @Test func keepsSuspensionDiagnostics() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.first
        import kotlinx.coroutines.flow.single

        fun head(flow: Flow<Int>): Int = flow.first()
        fun one(flow: Flow<Int>): Int = flow.single()
        """, expecting: [.error("KSWIFTK-SEMA-0308", containing: "first"), .error("KSWIFTK-SEMA-0308", containing: "single")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
