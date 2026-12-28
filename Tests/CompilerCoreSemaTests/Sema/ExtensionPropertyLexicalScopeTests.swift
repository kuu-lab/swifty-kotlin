@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ExtensionPropertyLexicalScopeTests {
    @Test(arguments: [
        "", "import left.probeValue as chosen", "import left.probeValue",
        "import left.*", "package left",
    ])
    func extensionPropertyReadsRespectLexicalImports(directive: String) throws {
        let ctx = makeContextFromSources([
            """
            package left
            val String.probeValue: Int get() = 7
            val String?.nullableProbeValue: Int get() = 9
            """,
            """
            \(directive)
            fun direct(): Int = "text".probeValue
            fun safe(value: String?): Int? = value?.probeValue
            """,
        ], includeStdlib: false)
        try? runSema(ctx)
        if directive.isEmpty || directive.contains("as chosen") {
            #expect(ctx.diagnostics.hasError, "Unimported or renamed property must not resolve")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = propertyReadExprIDs(named: "probeValue", ast: ast, interner: ctx.interner)
            #expect(calls.count == 2)
            for call in calls {
                #expect(sema.bindings.extensionPropertyGetterCalls[call] == nil)
            }
        } else {
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let property = try #require(ctx.symbol("left.probeValue"))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let calls = propertyReadExprIDs(named: "probeValue", ast: ast, interner: ctx.interner)
            #expect(calls.count == 2)
            for call in calls {
                #expect(sema.bindings.extensionPropertyGetterCalls[call]?.chosenCallee == getter)
            }
        }
    }

    @Test
    func extensionPropertyAliasesAndNullableReceiversRemainVisible() throws {
        let ctx = makeContextFromSources([
            """
            package left
            val String.probeValue: Int get() = 7
            val String?.nullableProbeValue: Int get() = 9
            """,
            """
            package consumer
            import left.probeValue as chosen
            import left.nullableProbeValue
            fun direct(): Int = "text".chosen
            fun nullable(value: String?): Int = value.nullableProbeValue
            fun safe(value: String?): Int? = value?.chosen
            """,
        ], includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (name, qualified) in [("chosen", "left.probeValue"), ("nullableProbeValue", "left.nullableProbeValue")] {
            let property = try #require(ctx.symbol(qualified))
            let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
            let calls = propertyReadExprIDs(named: name, ast: ast, interner: ctx.interner)
            #expect(calls.count == (name == "chosen" ? 2 : 1))
            for call in calls {
                #expect(sema.bindings.extensionPropertyGetterCalls[call]?.chosenCallee == getter)
                #expect(sema.bindings.extensionPropertyGetterCalls[call]?.parameterMapping == [:])
                let expectedType: TypeID
                if case .safeMemberCall = ast.arena.expr(call) {
                    expectedType = sema.types.makeNullable(sema.types.intType)
                } else {
                    expectedType = sema.types.intType
                }
                #expect(sema.bindings.exprType(for: call) == expectedType)
            }
        }
    }

    @Test
    func unimportedNullableExtensionPropertyRemainsUnresolved() throws {
        let ctx = makeContextFromSources([
            """
            package left
            val String?.nullableProbeValue: Int get() = 9
            """,
            """
            package consumer
            fun bad(value: String?): Int = value.nullableProbeValue
            """,
        ], includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func memberExtensionPropertyKeepsItsDispatchReceiver() throws {
        let ctx = makeContextFromSource("""
            class Owner {
                val String.memberProbe: Int get() = 1
                fun direct(): Int = "text".memberProbe
                fun safe(value: String?): Int? = value?.memberProbe
            }
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "package consumer", "import left.probeValue as chosen", "import left.probeValue",
        "import left.*", "package left",
    ])
    func extensionPropertyWritesRespectLexicalImports(directive: String) throws {
        try assertExtensionPropertyWrites(
            directive: directive, propertyName: "probeValue",
            shouldResolve: directive != "package consumer" && !directive.contains("as chosen")
        )
    }

    @Test
    func aliasedExtensionPropertyWritesRemainVisible() throws {
        try assertExtensionPropertyWrites(
            directive: "import left.probeValue as chosen", propertyName: "chosen", shouldResolve: true
        )
    }

    private func assertExtensionPropertyWrites(
        directive: String, propertyName: String, shouldResolve: Bool
    ) throws {
        let ctx = makeContextFromSources([
            """
            package left
            var String.probeValue: Int
                get() = 7
                set(value) {}
            """,
            """
            \(directive)
            fun direct() { "text".\(propertyName) = 1 }
            fun safe(value: String?) { value?.\(propertyName) = 2 }
            fun compound() { "text".\(propertyName) += 3 }
            """,
        ], includeStdlib: false)
        try? runSema(ctx)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("left.probeValue"))
        let setter = try #require(sema.symbols.extensionPropertySetterAccessor(for: property))
        let ast = try #require(ctx.ast)
        let assignments = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            switch expr {
            case let .memberAssign(_, name, _, _), let .safeMemberAssign(_, name, _, _):
                return ctx.interner.resolve(name) == propertyName ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }
        #expect(assignments.count == 2)
        if shouldResolve {
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            for assignment in assignments {
                #expect(sema.bindings.callBinding(for: assignment)?.chosenCallee == setter)
            }
        } else {
            #expect(ctx.diagnostics.hasError, "Unimported and renamed setters must not resolve")
            for assignment in assignments {
                #expect(sema.bindings.callBinding(for: assignment)?.chosenCallee != setter)
            }
        }
    }

    @Test
    func memberExtensionPropertyWritesKeepTheirDispatchReceiver() throws {
        let ctx = makeContextFromSource("""
            class Owner {
                var String.memberProbe: Int
                    get() = 1
                    set(value) {}
                fun direct() { "text".memberProbe = 2 }
                fun safe(value: String?) { value?.memberProbe = 3 }
                fun compound() { "text".memberProbe += 4 }
            }
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func propertyReadExprIDs(named name: String, ast: ASTModule, interner: StringInterner) -> [ExprID] {
        ast.arena.exprs.enumerated().compactMap { index, expr in
            switch expr {
            case let .memberCall(_, callee, _, args, _), let .safeMemberCall(_, callee, _, args, _):
                return args.isEmpty && interner.resolve(callee) == name
                    ? ExprID(rawValue: Int32(index)) : nil
            default:
                return nil
            }
        }
    }

}
