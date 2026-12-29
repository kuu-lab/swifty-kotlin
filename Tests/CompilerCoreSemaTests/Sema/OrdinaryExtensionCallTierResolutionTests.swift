@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OrdinaryCallOuterTierTests {
    @Test(arguments: [true, false])
    func retryUsesFirstApplicableWildcardOrDefaultTier(wildcardAcceptsString: Bool) throws {
        let wildcardType = wildcardAcceptsString ? "String" : "Char"
        let ctx = try semaContext(from: [
            "package foreign; fun select(value: Boolean): String = \"explicit\"",
            "package nearby; fun select(value: \(wildcardType), mark: String = \"star\"): String = mark",
            "package kotlin.collections; fun select(value: String): String = \"default\"",
            """
            package witness
            import foreign.select
            import nearby.*
            private fun select(value: Int): String = "package"
            fun use(): String = select("value")
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == ctx.interner.intern("select")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let expected = wildcardAcceptsString ? ["nearby", "select"] : ["kotlin", "collections", "select"]
        #expect(symbol.fqName == expected.map(ctx.interner.intern))
    }

    @Test
    func wildcardTierAmbiguityIsNotHiddenByShorterDefaultImport() throws {
        _ = try semaContext(from: [
            "package foreign; fun select(value: Boolean): String = \"explicit\"",
            "package first; fun select(value: String, mark: String = \"first\"): String = mark",
            "package second; fun select(value: String, mark: String = \"second\"): String = mark",
            "package kotlin.collections; fun select(value: String): String = \"default\"",
            """
            package witness
            import foreign.select
            import first.*
            import second.*
            private fun select(value: Int): String = "package"
            fun use(): String = select("value")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
    @Test
    func retryKeepsImportedObjectDispatchEvidence() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            object Tools {
                fun pick(value: String, mark: String = "object"): String = mark
            }
            """,
            """
            package witness
            import foreign.Tools.pick
            private fun pick(value: String): String = "package"
            fun test(): String {
                fun pick(value: Boolean): String = "local"
                return pick("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == ctx.interner.intern("pick")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(symbol.fqName == ["foreign", "Tools", "pick"].map(ctx.interner.intern))
        let dispatch = try #require(binding.dispatchReceiverSymbol)
        #expect(sema.symbols.symbol(dispatch)?.fqName == ["foreign", "Tools"].map(ctx.interner.intern))
    }
}

@Suite
struct ExplicitMemberExtensionRetryTests {
    enum Scenario: CaseIterable {
        case explicitImport, inapplicableImport, applicableMember, applicableLexical
    }

    @Test(arguments: Scenario.allCases)
    func choosesFirstApplicableScopeAfterRejectingNominalMember(_ scenario: Scenario) throws {
        let importedType = scenario == .inapplicableImport ? "Int" : "String"
        let memberType = scenario == .applicableMember ? "String" : "Boolean"
        let lexicalType = scenario == .applicableLexical ? "String" : "Char"
        let ctx = try semaContext(from: [
            """
            package alt
            import witness.Box
            fun Box.select(value: \(importedType), mark: String = "explicit"): String = mark
            """,
            """
            package witness
            import alt.select
            class Box {
                fun select(value: \(memberType)): String = "member"
            }
            private fun Box.select(value: String): String = "package"
            fun test(): String {
                fun Box.select(value: \(lexicalType)): String = "local"
                return Box().select("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression, name == ctx.interner.intern("select")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        switch scenario {
        case .explicitImport:
            #expect(callee.fqName == ["alt", "select"].map(ctx.interner.intern))
        case .inapplicableImport:
            #expect(callee.fqName == ["witness", "select"].map(ctx.interner.intern))
        case .applicableMember:
            #expect(callee.fqName == ["witness", "Box", "select"].map(ctx.interner.intern))
        case .applicableLexical:
            #expect(callee.flags.contains(.localFunction))
        }
    }

    @Test
    func applicableExplicitExtensionsStayAmbiguousAfterMemberRejection() throws {
        let ctx = try semaContext(from: [
            """
            package alt
            import witness.Box
            fun Box.select(value: String, mark: String = "explicit"): String = mark
            """,
            """
            package second
            import witness.Box
            fun Box.select(value: String, mark: String = "second"): String = mark
            """,
            """
            package witness
            import alt.select
            import second.select
            class Box {
                fun select(value: Boolean): String = "member"
            }
            private fun Box.select(value: String): String = "package"
            fun test(): String {
                fun Box.select(value: Char): String = "local"
                return Box().select("x")
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression, name == ctx.interner.intern("select")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let callRange = try #require(ast.arena.exprRange(call))
        #expect(ctx.errorDiagnostics.contains { diagnostic in
            diagnostic.code == "KSWIFTK-SEMA-0003"
                && diagnostic.primaryRange.map { callRange.contains($0) } == true
        })
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
    }
}

#if canImport(Testing)
@Suite
struct ImplicitExtensionNestedCallTests {
    enum Scenario: CaseIterable {
        case extensionFallback, memberPriority, noExtension, genuineArgumentError

        var source: String {
            let argumentType = self == .memberPriority ? "String" : "Int"
            let extensionDeclaration = self == .noExtension ? "" :
                "fun <T> Receiver.choose(prefix: T, value: String): T = prefix"
            let argument = self == .genuineArgumentError ? "missing" : ""
            let parameters = self == .genuineArgumentError ? "seed: Int" : ""
            return """
            class Receiver { fun choose(prefix: String, value: \(argumentType)): String = prefix }
            \(extensionDeclaration)
            fun <T : String> payload(\(parameters)): T = "nested" as T
            fun Receiver.probe(): String = choose(value = payload(\(argument)), prefix = "prefix")
            """
        }
    }

    @Test(arguments: Scenario.allCases)
    func implicitExtensionUsesItsOwnNestedArgumentContext(scenario: Scenario) throws {
        let context = makeContextFromSource(scenario.source, includeStdlib: false)
        try runSema(context)
        try check(context, scenario: scenario)
    }

    private func check(_ context: CompilationContext, scenario: Scenario) throws {
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let outer = try #require(nameRefCallExprID(named: "choose", in: ast, interner: context.interner))
        let nested = try #require(nameRefCallExprID(named: "payload", in: ast, interner: context.interner))
        let nestedRange = try #require(ast.arena.exprRange(nested))
        switch scenario {
        case .noExtension, .genuineArgumentError:
            let expectedCode = scenario == .noExtension ? "KSWIFTK-SEMA-INFER" : "KSWIFTK-SEMA-0022"
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.code == expectedCode
                    && diagnostic.primaryRange.map { nestedRange.contains($0) } == true
            }, "A genuine nested failure must not be cleared: \(context.errorDiagnostics)")
        case .extensionFallback, .memberPriority:
            #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
            let binding = try #require(sema.bindings.callBinding(for: outer))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            let expectedPath = scenario == .memberPriority ? ["Receiver", "choose"] : ["choose"]
            #expect(chosen.fqName.map(context.interner.resolve) == expectedPath)
            #expect(binding.parameterMapping == [0: 1, 1: 0])
            #expect(sema.bindings.exprType(for: outer) == sema.types.stringType)
            #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
            #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
        }
    }
}
#endif
