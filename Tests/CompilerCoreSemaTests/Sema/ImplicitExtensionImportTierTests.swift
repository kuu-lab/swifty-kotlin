@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitExtensionImportTierTests {
    @Test(arguments: [true, false])
    func implicitExtensionUsesFirstApplicableImportTier(importProvidesDefault: Bool) throws {
        let defaultValue = importProvidesDefault ? " = \"import\"" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(marker: String\(defaultValue)): String = marker
            """,
            """
            package witness
            import foreign.pick
            class Box
            private fun Box.pick(): String = "package"
            fun Box.implicit(): String = pick()
            fun Box.nested(): String {
                fun Box.pick(marker: String = "local", extra: Int = 0): String = marker
                return pick()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("pick")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(candidate, _) = ast.arena.expr(callee), candidate == name
            else { return nil }
            let id = ExprID(rawValue: Int32(index))
            return isUserSourceExpr(id, in: ctx) ? id : nil
        }
        #expect(calls.count == 2)
        guard calls.count == 2 else { return }
        let binding = try #require(sema.bindings.callBinding(for: calls[0]))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let expected = importProvidesDefault ? ["foreign", "pick"] : ["witness", "pick"]
        #expect(symbol.fqName == expected.map(ctx.interner.intern))
        let nested = try #require(sema.bindings.callBinding(for: calls[1]))
        #expect(sema.symbols.symbol(nested.chosenCallee)?.flags.contains(.localFunction) == true)
    }
    @Test(arguments: [true, false])
    func implicitExtensionsResolveFixedArgumentTypes(importAcceptsBoolean: Bool) throws {
        let type = importAcceptsBoolean ? "Boolean" : "String"
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.choose(flag: \(type), label: String = "import"): String = label
            fun Box.select(label: String, marker: String = "import"): String = marker
            """,
            """
            package witness
            import foreign.choose
            import foreign.select
            class Box
            private fun Box.choose(flag: Boolean): String = "package"
            private fun Box.select(label: String): String = "package"
            fun Box.literal(): String = choose(flag = true)
            fun Box.local(label: String): String = select(label)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedOwners = [
            "choose": importAcceptsBoolean ? "foreign" : "witness",
            "select": "foreign",
        ]
        var found = Set<String>()
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, _, _) = expression,
                  case let .nameRef(internedName, _) = ast.arena.expr(callee),
                  let owner = expectedOwners[ctx.interner.resolve(internedName)]
            else { continue }
            let name = ctx.interner.resolve(internedName)
            found.insert(name)
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == [owner, name].map(ctx.interner.intern))
        }
        #expect(found == Set(expectedOwners.keys))
    }

    @Test(arguments: [true, false])
    func rejectedImplicitMemberRetriesOrdinaryExtensionTiers(importProvidesDefault: Bool) throws {
        let defaultValue = importProvidesDefault ? " = \"import\"" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.choose(marker: String\(defaultValue)): String = marker
            """,
            """
            package witness
            import foreign.choose
            class Box { fun choose(required: Int): String = "member" }
            private fun Box.choose(): String = "package"
            fun Box.retry(): String = choose()
            fun Box.member(): String = choose(1)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("choose")
        let callBindings = try ast.arena.exprs.enumerated().compactMap { index, expression -> (Int, SymbolID)? in
            guard case let .call(callee, _, arguments, _) = expression,
                  case let .nameRef(candidate, _) = ast.arena.expr(callee), candidate == name
            else { return nil }
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx) else { return nil }
            return (arguments.count, try #require(sema.bindings.callBinding(for: id)).chosenCallee)
        }
        #expect(callBindings.count == 2)
        for (arity, selected) in callBindings {
            let symbol = try #require(sema.symbols.symbol(selected))
            let expected = arity == 1 ? ["witness", "Box", "choose"]
                : [importProvidesDefault ? "foreign" : "witness", "choose"]
            #expect(symbol.fqName == expected.map(ctx.interner.intern))
        }
    }

    @Test
    func ambiguousImplicitExtensionRetryDoesNotFallThroughToPackage() throws {
        _ = try semaContext(from: [
            """
            package first
            import witness.Box
            fun Box.choose(marker: String = "first"): String = marker
            """,
            """
            package second
            import witness.Box
            fun Box.choose(marker: String = "second"): String = marker
            """,
            """
            package witness
            import first.choose
            import second.choose
            class Box { fun choose(required: Int): String = "member" }
            private fun Box.choose(): String = "package"
            fun Box.retry(): String = choose()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

}
