@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct CollectionRandomDeclarationBindingTests {
    enum StdlibMode: CaseIterable {
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func explicitImplicitAndAliasedCallsBindTheSameExtensions(mode: StdlibMode) throws {
        let artifact: String?
        if mode == .artifact {
            if CompilerOptions.defaultStdlibLibraryPath == nil {
                TestStdlibCache.shared.prepare()
            }
            let library: String = try #require(CompilerOptions.defaultStdlibLibraryPath)
            artifact = library
        } else {
            artifact = nil
        }
        // Kotlin alias imports hide the original name in that file.
        let plain = """
        import kotlin.random.Random
        fun explicit(values: Collection<Int>, seeded: Random) {
            val a: Int = values.random()
            val b: Int = values.random(random = seeded)
            val positional: Int = values.random(seeded)
            val c: Int? = values.randomOrNull()
            val d: Int? = values.randomOrNull(random = seeded)
        }
        fun Collection<Int>.implicit(seeded: Random) {
            val a: Int = random()
            val b: Int = random(random = seeded)
            val c: Int? = randomOrNull()
            val d: Int? = randomOrNull(random = seeded)
        }
        """
        let aliased = """
        import kotlin.collections.random as pick
        import kotlin.collections.randomOrNull as pickOrNull
        import kotlin.random.Random
        fun explicitAlias(values: Collection<Int>, seeded: Random) {
            val a: Int = values.pick()
            val b: Int = values.pick(random = seeded)
            val c: Int? = values.pickOrNull()
            val d: Int? = values.pickOrNull(random = seeded)
        }
        fun Collection<Int>.implicitAlias(seeded: Random) {
            val a: Int = pick()
            val b: Int = pick(random = seeded)
            val c: Int? = pickOrNull()
            val d: Int? = pickOrNull(random = seeded)
        }
        """
        try withTemporaryFiles(contents: [plain, aliased]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths, emit: mode == .artifact ? .executable : .kirDump,
                includeStdlib: true, stdlibLibraryPath: artifact
            )
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let collection = try #require(ctx.symbol("kotlin.collections.Collection"))
            var chosen: [String: Set<SymbolID>] = [:]
            var counts: [String: Int] = [:]

            for call in try calls(in: ctx) {
                let binding = try #require(sema.bindings.callBinding(for: call.id))
                let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiver = try #require(signature.receiverType)
                guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected Collection extension receiver")
                    continue
                }
                let name = call.name.hasSuffix("OrNull") ? "randomOrNull" : "random"
                #expect(callee.fqName == ["kotlin", "collections", name].map(ctx.interner.intern))
                #expect(receiverClass.classSymbol == collection)
                #expect(signature.parameterTypes.count == call.arity)
                #expect(binding.parameterMapping == (call.arity == 0 ? [:] : [0: 0]))
                #expect(!signature.valueParameterHasDefaultValues.contains(true))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(callee.flags.contains(.importedLibrary) == (mode == .artifact))
                let expectedType = name == "random" ? sema.types.intType : sema.types.makeNullable(sema.types.intType)
                #expect(sema.bindings.exprType(for: call.id) == expectedType)
                let key = "\(name)/\(call.arity)"
                chosen[key, default: []].insert(binding.chosenCallee)
                counts[key, default: 0] += 1
            }

            #expect(counts == ["random/0": 4, "random/1": 5, "randomOrNull/0": 4, "randomOrNull/1": 4])
            #expect(chosen.values.allSatisfy { $0.count == 1 })
            #expect(Set(chosen.values.flatMap { $0 }).count == 4)
        }
    }

    @Test
    func collectionInterfaceRetainsOrdinaryMembersWithoutInventingRandomExtensions() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let package = ["kotlin", "collections"].map(interner.intern)
        let phase = DataFlowSemaPhase()
        let iterable = phase.registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: package
        )
        _ = phase.registerSyntheticCollectionStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: package, iterableInterfaceSymbol: iterable
        )
        let owner = package + [interner.intern("Collection")]
        #expect(symbols.lookup(fqName: owner + [interner.intern("random")]) == nil)
        #expect(symbols.lookup(fqName: owner + [interner.intern("randomOrNull")]) == nil)
        let containsAll = try #require(symbols.lookup(fqName: owner + [interner.intern("containsAll")]))
        #expect(symbols.externalLinkName(for: containsAll) == "__kk_collection_containsAll_checked")
    }

    @Test(arguments: [false, true])
    func noStdlibRequiresBothRandomDeclarations(isJVM: Bool) throws {
        let ctx = makeContextFromSource("""
        fun explicit(values: Collection<Int>): Int = values.random()
        fun Collection<Int>.implicit(): Int = random()
        fun explicitNullable(values: Collection<Int>): Int? = values.randomOrNull()
        fun Collection<Int>.implicitNullable(): Int? = randomOrNull()
        fun lexical(values: Collection<Int>): String {
            fun Collection<Int>.random(): String = "local"
            return values.random()
        }
        fun lexicalNullable(values: Collection<Int>): String {
            fun Collection<Int>.randomOrNull(): String = "local"
            return values.randomOrNull()
        }
        """, emit: isJVM ? .jvmJar : .kirDump, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.map(\.code).sorted() == [
            "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0023", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024",
        ])
        let sema = try #require(ctx.sema)
        let selected = try calls(in: ctx)
        for name in ["random", "randomOrNull"] {
            #expect(errors.filter { $0.message.contains("'\(name)'") }.count == 2)
            #expect(sema.symbols.lookupAll(fqName: ["kotlin", "collections", "Collection", name].map(ctx.interner.intern)).isEmpty)
            let namedCalls = selected.filter { $0.name == name }
            #expect(namedCalls.count == 3)
            let lexical = namedCalls.compactMap { sema.bindings.callBinding(for: $0.id) }
            #expect(lexical.count == 1)
            let binding = try #require(lexical.first)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.parameterMapping.isEmpty)
            #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.returnType == sema.types.stringType)
        }
    }

    private func calls(in ctx: CompilationContext) throws -> [(id: ExprID, name: String, arity: Int)] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.enumerated().compactMap { index, expr in
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx) else { return nil }
            let name: InternedString
            let arity: Int
            switch expr {
            case let .memberCall(_, member, _, arguments, _):
                name = member
                arity = arguments.count
            case let .call(callee, _, arguments, _):
                guard case let .nameRef(identifier, _) = ast.arena.expr(callee) else { return nil }
                name = identifier
                arity = arguments.count
            default:
                return nil
            }
            let spelling = ctx.interner.resolve(name)
            guard ["random", "randomOrNull", "pick", "pickOrNull"].contains(spelling) else { return nil }
            return (id, spelling, arity)
        }
    }
}

@Suite
struct CollectionDistinctByDeclarationTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int>.distinctBy(label: String): String = label
            """,
            """
            package witness
            import alternate.distinctBy
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.distinctBy(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("distinctBy")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "distinctBy"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}
