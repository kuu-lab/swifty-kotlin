@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExtensionImportCandidateTierTests {
    @Test
    func aliasesLeaveTheOriginalNameToTheVisibleWildcardCandidate() throws {
        let ctx = makeContextFromSources([
            """
            package left
            fun String.pick(): Int = 1
            private fun String.hidden(): Int = 2
            """,
            """
            package right
            fun String.pick(): Int = 3
            fun String.hidden(): Int = 4
            """,
            """
            package consumer
            import left.pick as chosen
            import right.*
            fun explicitAlias(): Int = "text".chosen()
            fun originalName(): Int = "text".pick()
            fun visibleName(): Int = "text".hidden()
            """,
        ], includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (callName, expected) in [
            ("chosen", "left.pick"), ("pick", "right.pick"), ("hidden", "right.hidden"),
        ] {
            let call = try #require(memberCallExprIDs(named: callName, in: ast, interner: ctx.interner).first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(declaration.fqName.map(ctx.interner.resolve).joined(separator: ".") == expected)
        }
    }

    @Test func shortNameRecoveryKeepsWildcardAndDoesNotLeakAliases() throws {
        let ctx = makeContextFromSource("""
        package consumer
        import left.pick as chosen
        import right.*
        fun host() {}
        """, includeStdlib: false)
        for file in ["left", "right", "kotlin.reflect.full"] {
            _ = ctx.sourceManager.addFile(path: "__bundled_\(file).kt", contents: Data("""
            package \(file)
            fun String.pick(): Int = 1
            """.utf8), origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let consumer = try #require(ast.files.first { $0.packageFQName == [interner.intern("consumer")] })
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, compilationContext: ctx, sourceManager: ctx.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow, interner: interner,
            diagnostics: ctx.diagnostics
        )
        // Call the short-name recovery path with no populated lexical import scope.
        let deliberatelyEmptyScope = PackageScope(parent: nil, symbols: sema.symbols)
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: flow, interner: interner, scope: deliberatelyEmptyScope,
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: consumer.fileID, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
        )
        let members = driver.callChecker.collectExtensionCallCandidates(
            named: interner.intern("pick"),
            memberLookupType: sema.types.stringType, isSuperCall: false, supertypeSymbols: [], ctx: inference,
            locals: [:], sema: sema, interner: interner
        )
        #expect(members == [try #require(ctx.symbol("right.pick"))])
    }
}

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

@Suite
struct ImplicitImportedObjectExtensionTests {
    enum Scenario: CaseIterable {
        case explicitImport, alias, inapplicableImport
    }

    @Test(arguments: Scenario.allCases)
    func recoveryBindsImportedDispatchSeparatelyFromImplicitExtensionReceiver(_ scenario: Scenario) throws {
        let importedType = scenario == .inapplicableImport ? "Char" : "String"
        let name = scenario == .alias ? "alias" : "select"
        let alias = scenario == .alias ? " as alias" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Base
            object Tools {
                fun Base.select(value: \(importedType), marker: String = "object"): String = marker
            }
            """,
            """
            package witness
            import foreign.Tools.select\(alias)
            class Base
            private fun Base.\(name)(value: String): String = "package"
            fun Base.test(): String {
                fun \(name)(value: Boolean): String = "local"
                return \(name)("x")
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == ctx.interner.intern(name)
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        if scenario == .inapplicableImport {
            #expect(callee.fqName == ["witness", name].map(ctx.interner.intern))
            #expect(binding.dispatchReceiverSymbol == nil)
        } else {
            #expect(callee.fqName == ["foreign", "Tools", "select"].map(ctx.interner.intern))
            let dispatch = try #require(binding.dispatchReceiverSymbol)
            #expect(sema.symbols.symbol(dispatch)?.fqName == ["foreign", "Tools"].map(ctx.interner.intern))
        }
    }

    @Test
    func independentlyImportedMemberExtensionsRemainAmbiguousInOneTier() throws {
        _ = try semaContext(from: [
            """
            package foreign
            import witness.Base
            object Tools {
                fun Base.select(value: String, marker: String = "foreign"): String = marker
            }
            """,
            """
            package other
            import witness.Base
            object Tools {
                fun Base.select(value: String, marker: String = "other"): String = marker
            }
            """,
            """
            package witness
            import foreign.Tools.select
            import other.Tools.select
            class Base
            private fun Base.select(value: String): String = "package"
            fun Base.test(): String {
                fun select(value: Boolean): String = "local"
                return select("x")
            }
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

@Suite
struct ImplicitImportedExtensionBeforePackageFunctionTests {
    enum Scenario: CaseIterable {
        case positional, named, typed, receiverLambda, alias, inapplicable, localFunction, noReceiver
    }

    @Test(arguments: Scenario.allCases)
    func ordinaryImplicitReceiverPriority(_ scenario: Scenario) throws {
        let name = scenario == .alias ? "alias" : "pick"
        let alias = scenario == .alias ? " as alias" : ""
        let body: String = switch scenario {
        case .positional, .alias:
            "fun String.check(): Long = \(name)(16)"
        case .named:
            "fun String.check(): Long = pick(marker = 16)"
        case .typed:
            "fun String.check(input: Int): Long = pick(input)"
        case .receiverLambda:
            "inline fun <T, R> scoped(receiver: T, block: T.() -> R): R = receiver.block(); fun check(): Long = scoped(\"20\") { pick(16) }"
        case .inapplicable:
            "fun String.check(): Long = pick(1.0)"
        case .localFunction:
            """
            fun String.check(): Long {
                fun pick(marker: Int): Long = 104L
                return pick(16)
            }
            """
        case .noReceiver:
            "fun check(): Long = pick(16)"
        }
        let ctx = try semaContext(from: [
            """
            package foreign
            fun String.pick(marker: Int): Long = 32L
            fun String.pick(marker: Boolean): Long = 33L
            """,
            """
            package consumer
            import foreign.pick\(alias)
            fun \(name)(marker: Int, adjust: Long = 100L): Long = adjust
            fun \(name)(marker: Double): Long = 101L
            \(body)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == ctx.interner.intern(name)
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        switch scenario {
        case .inapplicable, .noReceiver:
            #expect(selected.fqName == ["consumer", name].map(ctx.interner.intern))
            #expect(signature.receiverType == nil)
        case .localFunction:
            #expect(selected.flags.contains(.localFunction))
            #expect(signature.receiverType == nil)
        default:
            #expect(selected.fqName == ["foreign", "pick"].map(ctx.interner.intern))
            #expect(signature.receiverType == sema.types.stringType)
            #expect(signature.parameterTypes == [sema.types.intType])
        }
    }

    @Test
    func ambiguousImportedExtensionsDoNotFallThroughToPackageFunction() throws {
        _ = try semaContext(from: [
            """
            package left
            fun String.pick(marker: Int): Long = 1L
            """,
            """
            package right
            fun String.pick(marker: Int): Long = 2L
            """,
            """
            package consumer
            import left.pick
            import right.pick
            fun pick(marker: Int, adjust: Long = 100L): Long = adjust
            fun String.check(): Long = pick(16)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

@Suite
struct ImplicitImportedGenericFixedInputTests {
    enum Scenario: CaseIterable {
        case stringLiteral, booleanLiteral, typedPrimitive, validBound, invalidBound, defaulted
    }

    @Test(arguments: Scenario.allCases)
    func genericImportedExtensionUsesOrdinaryFixedInputConstraints(_ scenario: Scenario) throws {
        let producer: String
        let consumer: String
        switch scenario {
        case .stringLiteral:
            producer = "fun <T> String.pick(value: T): Long = 32L"
            consumer = "fun pick(value: String): Long = 100L\nfun String.check(): Long = pick(\"x\")"
        case .booleanLiteral:
            producer = "fun <T> String.pick(value: T): Long = 32L"
            consumer = "fun pick(value: Boolean): Long = 101L\nfun String.check(): Long = pick(true)"
        case .typedPrimitive:
            producer = "fun <T> String.pick(value: T): Long = 32L"
            consumer = "fun pick(value: Int): Long = 102L\nfun String.check(value: Int): Long = pick(value)"
        case .validBound:
            producer = "fun <T: CharSequence> String.pick(value: T): Long = 33L"
            consumer = "fun pick(value: String): Long = 103L\nfun String.check(): Long = pick(\"x\")"
        case .invalidBound:
            producer = "fun <T: CharSequence> String.pick(value: T): Long = 33L"
            consumer = "fun pick(value: Boolean): Long = 104L\nfun String.check(): Long = pick(true)"
        case .defaulted:
            producer = "fun <T> String.pick(value: T, adjust: Long = 34L): Long = adjust"
            consumer = "fun pick(value: String): Long = 105L\nfun String.check(): Long = pick(value = \"x\")"
        }
        let ctx = try semaContext(from: [
            """
            package foreign
            \(producer)
            """,
            """
            package consumer
            import foreign.pick
            \(consumer)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  calleeName == ctx.interner.intern("pick")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        if scenario == .invalidBound {
            #expect(selected.fqName == ["consumer", "pick"].map(ctx.interner.intern))
            #expect(signature.receiverType == nil)
        } else {
            #expect(selected.fqName == ["foreign", "pick"].map(ctx.interner.intern))
            #expect(signature.receiverType == sema.types.stringType)
            #expect(signature.typeParameterSymbols.count == 1)
        }
    }

    @Test
    func equallyApplicableGenericImportsRemainAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package left
            fun <T> String.pick(value: T): Long = 1L
            """,
            """
            package right
            fun <T> String.pick(value: T): Long = 2L
            """,
            """
            package consumer
            import left.pick
            import right.pick
            fun pick(value: String): Long = 100L
            fun String.check(): Long = pick("x")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

@Suite
struct ImplicitDefaultImportExtensionBeforePackageFunctionTests {
    enum Scenario: CaseIterable {
        case positional, named, typed, receiverLambda, inapplicable, localFunction, noReceiver, explicitReceiver
    }

    @Test(arguments: Scenario.allCases)
    func ordinaryDefaultImportReceiverPriority(_ scenario: Scenario) throws {
        let body: String = switch scenario {
        case .positional:
            "fun String.check(): Long = towerPick(16)"
        case .named:
            "fun String.check(): Long = towerPick(marker = 16)"
        case .typed:
            "fun String.check(input: Int): Long = towerPick(input)"
        case .receiverLambda:
            "inline fun <T, R> scoped(receiver: T, block: T.()->R): R = receiver.block(); fun check(): Long = scoped(\"20\") { towerPick(16) }"
        case .inapplicable:
            "fun String.check(): Long = towerPick(1.0)"
        case .localFunction:
            """
            fun String.check(): Long {
                fun towerPick(marker: Int): Long = 104L
                return towerPick(16)
            }
            """
        case .noReceiver:
            "fun check(): Long = towerPick(16)"
        case .explicitReceiver:
            "fun check(): Long = \"20\".towerPick(16)"
        }
        let ctx = try semaContext(from: [
            """
            package kotlin.text
            fun String.towerPick(marker: Int): Long = 32L
            fun String.towerPick(marker: Boolean): Long = 33L
            """,
            """
            package consumer
            fun towerPick(marker: Int, adjust: Long = 100L): Long = adjust
            fun towerPick(marker: Double): Long = 101L
            \(body)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("towerPick")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee), calleeName == name else { return nil }
            case let .memberCall(_, calleeName, _, _, _):
                guard calleeName == name else { return nil }
            default:
                return nil
            }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 0])
        switch scenario {
        case .inapplicable, .noReceiver:
            #expect(selected.fqName == ["consumer", "towerPick"].map(ctx.interner.intern))
            #expect(signature.receiverType == nil)
        case .localFunction:
            #expect(selected.flags.contains(.localFunction))
            #expect(signature.receiverType == nil)
        default:
            #expect(selected.fqName == ["kotlin", "text", "towerPick"].map(ctx.interner.intern))
            #expect(signature.receiverType == sema.types.stringType)
            #expect(signature.parameterTypes == [sema.types.intType])
        }
    }

    @Test
    func ambiguousDefaultImportExtensionsDoNotFallThroughToPackageFunction() throws {
        _ = try semaContext(from: [
            """
            package kotlin.text
            fun String.towerAmbiguous(marker: Int, choice: String = ""): Long = 1L
            fun String.towerAmbiguous(marker: Int, choice: Long = 0L): Long = 2L
            """,
            """
            package consumer
            fun towerAmbiguous(marker: Int, adjust: Long = 100L): Long = adjust
            fun String.invalid(): Long = towerAmbiguous(16)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}
