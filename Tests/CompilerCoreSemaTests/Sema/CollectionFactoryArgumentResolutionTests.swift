@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFactoryExpectedArgumentTests {
    @Test
    func expectedCollectionTypeDoesNotOverrideIncompatibleArguments() throws {
        let ctx = try semaContext(from: """
        fun a(): Set<String> = setOf(1)
        fun b(): Set<String> = setOfNotNull(1)
        fun c(): MutableSet<String> = mutableSetOf(1)
        fun d(): HashSet<String> = hashSetOf(1)
        fun e(): LinkedHashSet<String> = linkedSetOf(1)
        fun f(): List<String> = listOfNotNull(1)
        fun g(): MutableMap<String,String> = mutableMapOf(1 to "value")
        fun h(): HashMap<String,String> = hashMapOf(1 to "value")
        fun i(): LinkedHashMap<String,String> = linkedMapOf(1 to "value")
        fun j(): MutableMap<Long,String> = mutableMapOf(1 to "value")
        fun k(): HashMap<Long,String> = hashMapOf(2 to "value")
        fun l(): LinkedHashMap<Long,String> = linkedMapOf(3 to "value")
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0469").count == 12)
    }

    @Test
    func compatibleElementsRetainContextualLiteralsAndVarargs() throws {
        let ctx = try semaContext(from: """
        fun a(): Set<Long> = setOf(1, 2)
        fun b(): Set<String> = setOfNotNull("a", null, "b")
        fun c(): MutableSet<String> = mutableSetOf("c")
        fun d(): HashSet<String> = hashSetOf("d")
        fun e(): LinkedHashSet<String> = linkedSetOf("e")
        fun f(): List<Long> = listOfNotNull(1, null, 2)
        fun g(): MutableMap<Int,String> = mutableMapOf(1 to "g")
        fun h(): HashMap<Int,String> = hashMapOf(2 to "h")
        fun i(): LinkedHashMap<Int,String> = linkedMapOf(3 to "i")
        fun j(): Set<Int> = setOf(*arrayOf(4, 5))
        fun k(): MutableList<Long> = mutableListOf(6, 7)
        fun l(): ArrayList<Long> = arrayListOf(8, 9)
        fun m(): List<Long> = emptyList()
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["setOf", "setOfNotNull", "mutableSetOf", "hashSetOf", "linkedSetOf",
                         "listOfNotNull", "mutableMapOf", "hashMapOf", "linkedMapOf",
                         "mutableListOf", "arrayListOf", "emptyList"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case let .call(callee, _, _, range) = ast.arena.exprs[index],
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 13)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.starts(with: ["kotlin", "collections"].map(ctx.interner.intern)))
            guard case let .call(callee, _, args, _) = ast.arena.expr(call),
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let rawName = ctx.interner.resolve(name)
            if ["listOfNotNull", "mutableListOf", "arrayListOf", "emptyList"].contains(rawName)
                || (rawName == "setOf" && !args.contains(where: \.isSpread))
            {
                #expect(binding.substitutedTypeArguments == [sema.types.longType])
                for argument in args {
                    if case .intLiteral = ast.arena.expr(argument.expr) {
                        #expect(sema.bindings.exprType(for: argument.expr) == sema.types.longType)
                    }
                }
            }
        }
    }
}

@Suite
struct CollectionFactoryExplicitTypeResolutionTests {
    @Test(arguments: [
        "setOf<String>(1)", "mutableSetOf<String>(1)",
        "listOfNotNull<String>(1)", "mutableListOf<String>(1)",
        "hashMapOf<String, String>(1 to \"x\")",
        "linkedMapOf<String, String>(\"key\" to 1)",
        "arrayListOf<String>(1)", "setOf<Int, String>(1)",
    ])
    func explicitTypeArgumentsMustMatchTheActualDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
                            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func selectedDeclarationContextualizesExplicitLongArguments() throws {
        let ctx = try semaContext(from: """
        fun a() = setOf<Long>(1)
        fun b() = mutableSetOf<Long>(1, 2)
        fun c() = mutableListOf<Long>(1)
        fun d() = arrayListOf<Long>(1, 2)
        fun e() = hashSetOf<Long>(1)
        fun f() = linkedSetOf<Long>(1)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, refs, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  !refs.isEmpty,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(binding.substitutedTypeArguments == [sema.types.longType])
            for argument in args {
                #expect(sema.bindings.exprType(for: argument.expr) == sema.types.longType)
            }
            calls += 1
        }
        #expect(calls == 6)
    }

    @Test func explicitEmptyAndNullableFactoryArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun a() = listOfNotNull<String>("a", null)
        fun b() = setOfNotNull<String>(null)
        fun c() = hashMapOf<String, String>("key" to "value")
        fun d() = linkedMapOf<String, String>("key" to "value")
        fun e() = mutableMapOf<String, String>("key" to "value")
        fun f() = emptyList<String>()
        fun g() = emptySet<Long>()
        fun h() = emptyMap<String, String>()
        fun i() = mapOf<String, String>()
        fun j() = listOf<Long>()
        fun k() = setOf<Long>()
        fun l() = mutableListOf<Long>()
        fun m() = mutableSetOf<Long>()
        fun n() = arrayListOf<Long>()
        fun o() = mutableMapOf<String, String>()
        fun p() = hashMapOf<String, String>()
        fun q() = linkedMapOf<String, String>()
        fun r() = hashSetOf<Long>(1)
        fun s() = linkedSetOf<Long>(2)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, refs, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  !refs.isEmpty,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(binding.substitutedTypeArguments.count == refs.count)
            let rawName = ctx.interner.resolve(name)
            let expectedArguments: [TypeID]
            if ["hashMapOf", "linkedMapOf", "mutableMapOf", "emptyMap", "mapOf"].contains(rawName) {
                expectedArguments = [sema.types.stringType, sema.types.stringType]
            } else if ["listOfNotNull", "setOfNotNull", "emptyList"].contains(rawName) {
                expectedArguments = [sema.types.stringType]
            } else {
                expectedArguments = [sema.types.longType]
            }
            #expect(binding.substitutedTypeArguments == expectedArguments)
            let result = try #require(sema.bindings.exprType(for: id))
            if case let .classType(collection) = sema.types.kind(of: result) {
                #expect(collection.args.compactMap { $0.projectionComponents.type } == expectedArguments)
            } else {
                Issue.record("Expected a collection result for \(rawName)")
            }
            calls += 1
        }
        #expect(calls == 19)
    }
}

@Suite
struct CollectionFactoryNamedArgumentResolutionTests {
    @Test(arguments: [
        "setOf(wrong = 1)", "mutableSetOf(wrong = 1)",
        "listOfNotNull(wrong = 1)", "mutableListOf(wrong = 1)",
        "hashMapOf(wrong = \"a\" to \"b\")",
        "linkedMapOf(wrong = \"a\" to \"b\")", "arrayListOf(wrong = 1)",
        "setOf(elements = 1)", "mutableListOf(elements = 1)",
    ])
    func namedFactoryArgumentsRequireADeclaredParameter(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
                            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func namedArraysSelectVarargAndNamedElementsSelectSingleton() throws {
        let ctx = try semaContext(from: """
        fun a() = setOf(elements = arrayOf(1, 2))
        fun b() = mutableSetOf(elements = arrayOf(1, 2))
        fun c() = listOfNotNull(elements = arrayOf("a", null, "b"))
        fun d() = mutableListOf(elements = arrayOf(1, 2))
        fun e() = hashMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun f() = linkedMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun g() = arrayListOf(elements = arrayOf(1, 2))
        fun h() = setOfNotNull(elements = arrayOf("a", null, "b"))
        fun i() = hashSetOf(elements = arrayOf(1, 2))
        fun j() = linkedSetOf(elements = arrayOf(1, 2))
        fun k() = mutableMapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun l() = mapOf(pairs = arrayOf("a" to 1, "b" to 2))
        fun m() = listOf(elements = arrayOf(1, 2))
        fun n() = setOf(element = arrayOf(1, 2))
        fun o() = setOfNotNull(element = arrayOf(1, 2))
        fun p() = listOfNotNull(element = arrayOf(1, 2))
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  args.count == 1, let label = args[0].label,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
            let isVararg = ctx.interner.resolve(label) != "element"
            #expect(signature.valueParameterIsVararg == [isVararg])
            #expect(binding.spreadFlags(for: args, signature: signature) == [isVararg])
            count += 1
        }
        #expect(count == 16)
    }
}

@Suite
struct CollectionFactorySpreadResolutionTests {
    @Test(arguments: [
        "listOfNotNull(*Box(1))", "setOf(*Box(1))",
        "mutableSetOf(*Box(1))", "mutableListOf(*IntArray())",
    ])
    func spreadRequiresARealArgumentArray(call: String) throws {
        _ = try semaContext(from: """
        package shadows
        class Box<T>(val value: T)
        class IntArray
        fun invalid() = \(call)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func spreadResultUsesTheDeclaredElementTypeRatherThanTheArrayType() throws {
        let ctx = try semaContext(from: """
        fun one(): Int = setOf(*arrayOf(1, 2)).first()
        fun two(): Int = mutableSetOf(*arrayOf(1, 2)).first()
        fun three(): String = setOfNotNull(*arrayOf("a", null)).first()
        fun four(): String = listOfNotNull(*arrayOf("a", null)).first()
        fun five(): Long = setOf<Long>(1, 2L).first()
        fun six(): Long = listOfNotNull<Long>(1, null, 2L).first()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func spreadBindsTheOrdinaryVarargFactoryDeclaration() throws {
        let ctx = try semaContext(from: """
        fun a() = listOfNotNull(*arrayOf("a", null, "b"))
        fun b() = setOf(*arrayOf(1, 2))
        fun c() = mutableSetOf(*arrayOf(1, 2))
        fun d() = mutableListOf(*arrayOf(3, 4))
        fun e() = setOfNotNull(*arrayOf("a", null, "b"))
        fun f() = hashSetOf(*arrayOf(1, 2))
        fun g() = linkedSetOf(*arrayOf(1, 2))
        fun h() = arrayListOf(*arrayOf(3, 4))
        fun i() = mutableMapOf(*arrayOf("a" to 1, "b" to 2))
        fun j() = hashMapOf(*arrayOf("a" to 1))
        fun k() = linkedMapOf(*arrayOf("a" to 1))
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let expected = Set([
            "listOfNotNull", "setOf", "mutableSetOf", "mutableListOf",
            "setOfNotNull", "hashSetOf", "linkedSetOf", "arrayListOf",
            "mutableMapOf", "hashMapOf", "linkedMapOf",
        ])
        let ast = try #require(ctx.ast)
        var found: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  args.contains(where: \.isSpread),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  expected.contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", ctx.interner.resolve(name)]
                .map { ctx.interner.intern($0) })
            #expect(sema.symbols.functionSignature(for: symbol.id)?.valueParameterIsVararg == [true])
            // listOfNotNull is an ordinary bundled Kotlin function, not a
            // registered runtime-factory rewrite. Both routes must preserve
            // the declaration's selected vararg shape.
            if ctx.interner.resolve(name) != "listOfNotNull" {
                #expect(sema.wellKnownSymbols.collectionFactory(for: symbol.id) != nil)
            }
            found.insert(ctx.interner.resolve(name))
        }
        #expect(found == expected)
    }
}

@Suite
struct CollectionLiteralOfResolutionTests {
    @Test
    func onlyOperatorOfDeclarationsReceiveOrderedDiagnostics() throws {
        let ctx = try semaContext(
            from: """
            class C {
                companion object {
                    fun of(vararg plain: String): C = C()
                    operator fun of(first: Int): C = C()
                    operator fun invoke(vararg other: Int): C = C()
                    operator fun of(second: Boolean): C = C()
                }
            }
            """,
            expecting: [
                .error(
                    "KSWIFTK-SEMA-0455",
                    containing: "one of the overloads of operator 'of' must have a single 'vararg' parameter.",
                    count: 2
                ),
            ],
            includeStdlib: false
        )
        let ranges = ctx.errorDiagnostics.compactMap(\.primaryRange)
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.start).line } == [4, 6])
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.end).line } == [4, 6])
    }

    @Test
    func operatorOfWithTrailingVarargSuppressesAllOverloadDiagnostics() throws {
        _ = try semaContext(
            from: """
            class C {
                companion object {
                    operator fun of(first: Boolean): C = C()
                    operator fun of(first: Int, vararg rest: String): C = C()
                    operator fun of(last: String): C = C()
                }
            }
            """,
            includeStdlib: false
        )
    }

    @Test
    func operatorOfPlacementChecksCompanionMembership() throws {
        let ctx = try semaContext(
            from: """
            operator fun Int.of(): Int = 0
            class C {
                companion object {
                    operator fun of(vararg values: Int): C = C()
                    fun nested() {
                        operator fun of(): Int = 0
                    }
                }
            }
            """,
            expecting: [.error("KSWIFTK-SEMA-0439", containing: "must be a member of companion", count: 2)],
            includeStdlib: false
        )
        let ranges = ctx.errorDiagnostics.compactMap(\.primaryRange)
        #expect(ranges.map { ctx.sourceManager.lineColumn(of: $0.start).line }.sorted() == [1, 6])
    }
}
