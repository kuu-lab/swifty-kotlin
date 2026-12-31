@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct MemberArgumentBindingContractTests {
    @Test func nameConditionalAndNestedArgumentsRetainSelectedMemberBinding() throws {
        let ctx = try semaContext(from: """
        class Box { fun take(value: String): String = value }
        fun <T> identity(value: T): T = value
        fun direct(box: Box, value: String): String = box.take(value)
        fun conditional(box: Box, flag: Boolean, value: String): String =
            box.take(if (flag) value else "fallback")
        fun nested(box: Box, value: String): String = box.take(identity(value))
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "take"
        }
        #expect(calls.count == 3)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["Box", "take"])
            #expect(binding.parameterMapping == [0: 0])
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected member call")
                continue
            }
            let arg = try #require(args.first)
            #expect(sema.bindings.exprType(for: arg.expr) == sema.types.stringType)
        }
    }
}

@Suite struct NestedArgumentParameterLookupTests {
    @Test(arguments: [false, true])
    func nestedFactoryRetainsNamedSlotAfterOrdinaryOrVarargArguments(useVararg: Bool) throws {
        let overloads = useVararg
            ? """
            fun choose(vararg number: Int, value: String): String = value
            fun choose(vararg number: String, value: Int): String = "wrong"
            """
            : """
            fun choose(number: Int, value: String): String = value
            fun choose(number: String, value: Int): String = number
            """
        let call = useVararg ? "choose(1, 2, value = factory())" : "choose(value = factory(), number = 1)"
        let ctx = try semaContext(from: """
        fun <T : String> factory(): T = "x" as T
        \(overloads)
        fun use(): String = \(call)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let outer = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: outer))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.parameterTypes.last == sema.types.stringType)
        let expectedMapping = useVararg ? [0: 0, 1: 0, 2: 1] : [0: 1, 1: 0]
        #expect(binding.parameterMapping == expectedMapping)
        let nested = try #require(nameRefCallExprID(named: "factory", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
        #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
    }
}

@Suite
struct IndexedCallArgumentContractTests {
    @Test
    func mixedSignedAndUnsignedIndicesBindGetSetAndCompoundSet() throws {
        let ctx = try semaContext(from: """
        class Slots {
            operator fun get(row: Long, column: UInt): Int = 1
            operator fun get(row: String, column: UInt): String = ""
            operator fun set(row: Long, column: UInt, value: Int) {}
            operator fun set(row: String, column: UInt, value: String) {}
        }
        fun probe(slots: Slots) {
            val read: Int = slots[1, 2u]
            slots[3, 4u] = read
            slots[5, 6u] += 7
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("Slots"))
        let indexTypes = [sema.types.longType, sema.types.uintType]

        func check(_ binding: CallBinding, name: String, setter: Bool) throws {
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
            #expect(sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern(name))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes == (setter ? indexTypes + [sema.types.intType] : indexTypes))
            #expect(binding.parameterMapping == (setter ? [0: 0, 1: 1, 2: 2] : [0: 0, 1: 1]))
        }

        let probe = try #require(ast.sortedFiles.flatMap(\.topLevelDecls).first { decl in
            guard case let .funDecl(function) = ast.arena.decl(decl) else { return false }
            return function.name == ctx.interner.intern("probe")
        })
        guard case let .funDecl(function) = ast.arena.decl(probe),
              case let .block(statements, _) = function.body,
              statements.count == 3,
              case let .localDecl(_, _, _, read?, _, _, _) = ast.arena.expr(statements[0]),
              case .indexedAccess = ast.arena.expr(read),
              case .indexedAssign = ast.arena.expr(statements[1]),
              case .indexedCompoundAssign = ast.arena.expr(statements[2])
        else {
            Issue.record("Expected the read initializer, indexed assignment and indexed compound assignment")
            return
        }
        // Assignment parsing also retains the pre-rewrite indexed-access
        // nodes in the arena. Only the function's reachable expressions are
        // executable calls and must carry the bindings checked below.
        var reads = 0
        var writes = 0
        var updates = 0
        for id in [read, statements[1], statements[2]] {
            let expr = try #require(ast.arena.expr(id))
            switch expr {
            case .indexedAccess:
                try check(#require(sema.bindings.callBinding(for: id)), name: "get", setter: false)
                reads += 1
            case .indexedAssign:
                try check(#require(sema.bindings.callBinding(for: id)), name: "set", setter: true)
                writes += 1
            case .indexedCompoundAssign:
                try check(#require(sema.bindings.callBinding(for: id)), name: "get", setter: false)
                let update = try #require(sema.bindings.indexedCompoundAssignOperatorBinding(for: id))
                try check(update.setCall, name: "set", setter: true)
                updates += 1
            default:
                break
            }
        }
        #expect(reads == 1)
        #expect(writes == 1)
        #expect(updates == 1)
    }
}

@Suite
struct BindingTableTests {
    @Test
    func testBindExprType() {
        let bindings = BindingTable()
        let types = TypeSystem()
        let expr = ExprID(rawValue: 0)
        let intType = types.make(.primitive(.int, .nonNull))
        bindings.bindExprType(expr, type: intType)
        #expect(bindings.exprTypes[expr] == intType)
    }

    @Test
    func testBindIdentifier() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 0)
        let sym = SymbolID(rawValue: 5)
        bindings.bindIdentifier(expr, symbol: sym)
        #expect(bindings.identifierSymbols[expr] == sym)
    }

    @Test
    func testBindCall() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 0)
        let binding = CallBinding(
            chosenCallee: SymbolID(rawValue: 1),
            substitutedTypeArguments: [],
            parameterMapping: [0: 0]
        )
        bindings.bindCall(expr, binding: binding)
        #expect(bindings.callBindings[expr] != nil)
        #expect(bindings.callBindings[expr]?.chosenCallee == SymbolID(rawValue: 1))
    }

    @Test
    func testBindDecl() {
        let bindings = BindingTable()
        let decl = DeclID(rawValue: 0)
        let sym = SymbolID(rawValue: 3)
        bindings.bindDecl(decl, symbol: sym)
        #expect(bindings.declSymbols[decl] == sym)
    }

    @Test
    func testMarkSuperCall() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 7)
        bindings.markSuperCall(expr)
        #expect(bindings.superCallExprs.contains(expr))
    }

    @Test
    func testMarkSuperCallIdempotent() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 7)
        bindings.markSuperCall(expr)
        bindings.markSuperCall(expr)
        #expect(bindings.superCallExprs.count == 1)
    }

    @Test
    func testMultipleBindings() {
        let bindings = BindingTable()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType

        bindings.bindExprType(ExprID(rawValue: 0), type: intType)
        bindings.bindExprType(ExprID(rawValue: 1), type: stringType)

        #expect(bindings.exprTypes.count == 2)
        #expect(bindings.exprTypes[ExprID(rawValue: 0)] == intType)
        #expect(bindings.exprTypes[ExprID(rawValue: 1)] == stringType)
    }
}

@Suite
struct CallBindingTests {
    @Test
    func testCallBindingInit() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let binding = CallBinding(
            chosenCallee: SymbolID(rawValue: 0),
            substitutedTypeArguments: [intType],
            parameterMapping: [0: 0, 1: 1]
        )
        #expect(binding.chosenCallee == SymbolID(rawValue: 0))
        #expect(binding.substitutedTypeArguments == [intType])
        #expect(binding.parameterMapping == [0: 0, 1: 1])
    }
}
