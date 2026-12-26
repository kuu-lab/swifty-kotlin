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

    private static let singleSource = """
    package kotlinx.coroutines.flow
    suspend fun <T> Flow<T>.single(): T = null!!
    """

    @Test
    func singleRequiresAnOrdinaryDeclarationEvenWithoutStdlib() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.flow.Flow
        fun missing(flow: Flow<Int>): Int = flow.single()
        suspend fun suspendMissing(flow: Flow<Int>): Int = flow.single()
        suspend fun safeMissing(flow: Flow<Int>?): Int? = flow?.single()
        fun unqualified(): Any? = single()
        """, includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4)
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("single") }.count == 3)
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("single") }.count == 1)
    }

    @Test
    func singleUsesDeclaredScopeAndGenericSuspendSignature() throws {
        let ctx = makeContextFromSources([
            Self.singleSource,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.single
            import kotlinx.coroutines.flow.single as bundledSingle
            suspend fun <T> generic(flow: Flow<T>): T = flow.single()
            suspend fun concrete(flow: Flow<Int>): Int = flow.single()
            suspend fun safe(flow: Flow<Int>?): Int? = flow?.single()
            suspend fun Flow<Int>.implicit(): Int = single()
            suspend fun alias(flow: Flow<Int>): Int = flow.bundledSingle()
            """,
            """
            package client
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.single as bundledSingle
            private fun Flow<Int>.single(): String = "user"
            fun preferred(flow: Flow<Int>): String = flow.single()
            suspend fun bundled(flow: Flow<Int>): Int = flow.bundledSingle()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        var declaredCount = 0
        var localCount = 0
        for binding in sema.bindings.callBindings.values {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { continue }
            switch symbol.fqName.map(ctx.interner.resolve) {
            case ["kotlinx", "coroutines", "flow", "single"]:
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.isSuspend)
                #expect(signature.parameterTypes.isEmpty)
                #expect(binding.substitutedTypeArguments.count == 1)
                declaredCount += 1
            case ["client", "single"]:
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(!signature.isSuspend)
                #expect(signature.returnType == sema.types.stringType)
                localCount += 1
            default: continue
            }
        }
        #expect(declaredCount == 6)
        #expect(localCount == 1)
    }

    @Test
    func singlePreservesOrdinarySuspensionDiagnosticsWithoutBundledSource() throws {
        let ctx = makeContextFromSources([
            Self.singleSource,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.single
            import kotlinx.coroutines.flow.single as bundledSingle
            fun bad(flow: Flow<Int>): Int = flow.single()
            fun badAlias(flow: Flow<Int>): Int = flow.bundledSingle()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0308" && $0.message.contains("single") })
    }
    private static let firstSource = """
    package kotlinx.coroutines.flow
    suspend fun <T> Flow<T>.first(): T = null!!
    """

    @Test
    func firstRequiresAnOrdinaryDeclarationEvenWithoutStdlib() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.flow.Flow
        fun missing(flow: Flow<Int>): Int = flow.first()
        suspend fun suspendMissing(flow: Flow<Int>): Int = flow.first()
        suspend fun safeMissing(flow: Flow<Int>?): Int? = flow?.first()
        fun unqualified(): Any? = first()
        """, includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 4)
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("first") }.count == 3)
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("first") }.count == 1)
    }

    @Test
    func firstUsesDeclaredScopeAndGenericSuspendSignature() throws {
        let ctx = makeContextFromSources([
            Self.firstSource,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.first
            import kotlinx.coroutines.flow.first as bundledFirst
            suspend fun <T> generic(flow: Flow<T>): T = flow.first()
            suspend fun concrete(flow: Flow<Int>): Int = flow.first()
            suspend fun safe(flow: Flow<Int>?): Int? = flow?.first()
            suspend fun Flow<Int>.implicit(): Int = first()
            suspend fun alias(flow: Flow<Int>): Int = flow.bundledFirst()
            """,
            """
            package client
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.first as bundledFirst
            private fun Flow<Int>.first(): String = "user"
            fun preferred(flow: Flow<Int>): String = flow.first()
            suspend fun bundled(flow: Flow<Int>): Int = flow.bundledFirst()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        var declaredCount = 0
        var localCount = 0
        for binding in sema.bindings.callBindings.values {
            guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { continue }
            switch symbol.fqName.map(ctx.interner.resolve) {
            case ["kotlinx", "coroutines", "flow", "first"]:
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.isSuspend)
                #expect(signature.parameterTypes.isEmpty)
                #expect(binding.substitutedTypeArguments.count == 1)
                declaredCount += 1
            case ["client", "first"]:
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(!signature.isSuspend)
                #expect(signature.returnType == sema.types.stringType)
                localCount += 1
            default: continue
            }
        }
        #expect(declaredCount == 6)
        #expect(localCount == 1)
    }

    @Test
    func firstPreservesOrdinarySuspensionDiagnosticsWithoutBundledSource() throws {
        let ctx = makeContextFromSources([
            Self.firstSource,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.first
            import kotlinx.coroutines.flow.first as bundledFirst
            fun bad(flow: Flow<Int>): Int = flow.first()
            fun badAlias(flow: Flow<Int>): Int = flow.bundledFirst()
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0308" && $0.message.contains("first") })
    }

}
