@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OperatorExtensionScopeTierTests {
    @Test
    func operatorExtensionsUseTheFirstApplicableLexicalTier() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            operator fun Box.plus(value: Int): String = "import"
            operator fun Box.minus(value: String): String = "inapplicable"
            """,
            """
            package witness
            import foreign.plus
            import foreign.minus
            class Box
            private operator fun Box.plus(value: Int): String = "package"
            private operator fun Box.minus(value: Int): String = "package-minus"
            fun imported(box: Box): String = box + 1
            fun packageFallback(box: Box): String = box - 2
            fun nested(box: Box): String {
                operator fun Box.plus(value: Int): String = "local"
                return box + 3
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let operators = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .binary(op, _, _, range) = expression,
                  op == .add || op == .subtract,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(operators.count == 3)
        guard operators.count == 3 else { return }
        let selected = try operators.map {
            let binding = try #require(sema.bindings.callBinding(for: $0))
            return try #require(sema.symbols.symbol(binding.chosenCallee))
        }
        #expect(selected[0].fqName == ["foreign", "plus"].map(ctx.interner.intern))
        #expect(selected[1].fqName == ["witness", "minus"].map(ctx.interner.intern))
        #expect(selected[2].flags.contains(.localFunction))
    }
}

@Suite
struct OrdinaryExtensionScopeTierTests {
    @Test
    func explicitExtensionImportOutranksApplicablePackageExtension() throws {
        try assertExtensionOwners(importedParameter: "String = \"import\"",
                                        expectedFirstOwner: ["foreign"])
    }

    @Test
    func inapplicableExplicitExtensionImportFallsThroughToPackageExtension() throws {
        try assertExtensionOwners(importedParameter: "String",
                                        expectedFirstOwner: ["witness"])
    }

    @Test
    func matchingExplicitExtensionImportsStayAmbiguous() throws {
        _ = try semaContext(from: [
            """
            package first
            import witness.Box
            fun Box.pick(): String = "first"
            """,
            """
            package second
            import witness.Box
            fun Box.pick(): String = "second"
            """,
            """
            package witness
            import first.pick
            import second.pick
            class Box
            private fun Box.pick(): String = "package"
            fun use(box: Box): String = box.pick()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }

    @Test
    func genuineMemberStillOutranksExplicitExtension() throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(): String = "extension"
            """,
            """
            package witness
            import foreign.pick
            class Box { fun pick(): String = "member" }
            fun use(box: Box): String = box.pick()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(named: "pick", in: ast, interner: ctx.interner)
            .first { isUserSourceExpr($0, in: ctx) })
        let selected = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(selected.chosenCallee))
        #expect(symbol.fqName == ["witness", "Box", "pick"].map(ctx.interner.intern))
    }

    private func assertExtensionOwners(
        importedParameter: String,
        expectedFirstOwner: [String]
    ) throws {
        let ctx = try semaContext(from: [
            """
            package foreign
            import witness.Box
            fun Box.pick(marker: \(importedParameter)): String = marker
            """,
            """
            package witness
            import foreign.pick
            class Box
            private fun Box.pick(): String = "package"
            fun imported(box: Box): String = box.pick()
            fun nested(box: Box): String {
                fun Box.pick(marker: String = "local", unused: Int = 0): String = marker
                return box.pick()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "pick", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        guard calls.count == 2 else { return }
        let first = try #require(sema.bindings.callBinding(for: calls[0]))
        let firstSymbol = try #require(sema.symbols.symbol(first.chosenCallee))
        #expect(Array(firstSymbol.fqName.dropLast()) == expectedFirstOwner.map(ctx.interner.intern))
        let nested = try #require(sema.bindings.callBinding(for: calls[1]))
        #expect(sema.symbols.symbol(nested.chosenCallee)?.flags.contains(.localFunction) == true)
    }
}

#if canImport(Testing)
import Foundation

@Suite
struct MemberApplicabilityScopeTests {

    @Test
    func increasingIndexDecoderPreservesStrictBoundsAndSliceOffsets() {
        let cases: [([UInt64], Int, [Int]?)] = [
            ([], 0, []), ([], -1, []), ([0], 0, nil), ([0], -1, nil),
            ([0], 1, [0]), ([0, 2, 3], 4, [0, 2, 3]),
            ([0, 1, 1], 4, nil), ([2, 1], 4, nil), ([0, 4], 4, nil),
            ([UInt64(Int.max) - 1], Int.max, [Int.max - 1]),
            ([UInt64(Int.max)], Int.max, nil),
            ([UInt64(Int.max) + 1], Int.max, nil),
            ([0, UInt64.max], Int.max, nil),
        ]
        for (words, bound, expected) in cases {
            let slice = ([UInt64.max] + words + [UInt64.max]).dropFirst().dropLast()
            #expect(LeanParser.decodeIncreasingIndices(slice, upperBound: bound) == expected)
            #expect(LeanParser.decodeIncreasingIndices(words[...], upperBound: bound) == expected)
        }
    }

    @Test
    func unresolvedArgumentDefersWithoutMarkingMemberApplicable() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()
        let sema = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let arena = ASTArena()
        let ast = ASTModule(files: [], arena: arena, declarationCount: 0, tokenCount: 0)
        let resolver = OverloadResolver()
        let dataFlow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, solver: ConstraintSolver(),
            resolver: resolver, dataFlow: dataFlow, interner: interner, diagnostics: diagnostics
        )
        let ownerName = interner.intern("Receiver")
        let owner = symbols.define(kind: .class, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public)
        let receiverType = types.make(.classType(ClassType(classSymbol: owner)))
        let name = interner.intern("probe")
        let member = symbols.define(kind: .function, name: name, fqName: [ownerName, name], declSite: nil, visibility: .public)
        symbols.setParentSymbol(owner, for: member)
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: receiverType,
            parameterTypes: [types.intType],
            returnType: types.intType,
            valueParameterHasDefaultValues: [false]
        ), for: member)
        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: owner, thisType: receiverType)
        scope.insert(member)
        let inputName = interner.intern("input")
        let range = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: 0),
            end: SourceLocation(file: FileID(rawValue: 0), offset: 1)
        )
        let unresolvedInput = arena.appendExpr(.nameRef(inputName, range))
        let context = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: dataFlow,
            interner: interner, scope: scope, implicitReceiverType: receiverType,
            loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: FileID(rawValue: 0), enclosingClassSymbol: owner,
            visibilityChecker: VisibilityChecker(symbols: symbols, interner: interner), outerReceiverTypes: [],
            semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
        )
        let selection = driver.callChecker.scopeCallCandidatesAfterInapplicableMembers(
            named: name,
            args: [CallArgument(expr: unresolvedInput)],
            range: range,
            explicitTypeArgs: [],
            ctx: context,
            locals: [:]
        )
        #expect(selection.candidates == [member])
        #expect(selection.excludedMembers.isEmpty)
        #expect(selection.knownApplicableMembers.isEmpty)
        #expect(bindings.exprType(for: unresolvedInput) == nil)
        #expect(!diagnostics.hasError)
    }

    @Test
    func inapplicableInnerMemberFallsBackToOuterMemberInSema() throws {
        let ctx = try semaContext(from: """
        class Outer {
            fun route(value: Long): String = "outer"
            inner class Inner {
                fun route(value: String): String = "inner"
                fun check(): String = route(3)
            }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "route", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(chosen))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["Outer", "route"])
    }

    @Test
    func inapplicableMemberFallsBackToReceiverExtensionInSema() throws {
        let ctx = try semaContext(from: """
        class ExtensionFallback {
            fun choose(value: String): String = "member"
            fun check(): String = choose(1)
        }
        fun ExtensionFallback.choose(value: Int): String = "extension"
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "choose", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(chosen))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["choose"])
        #expect(sema.symbols.functionSignature(for: chosen)?.receiverType != nil)
    }

    @Test
    func dslBlockedOuterMemberDoesNotHideTopLevelFallbackInSema() throws {
        let ctx = try semaContext(from: """
        annotation class DslMarker
        @DslMarker annotation class Marker
        fun route(value: Int): String = "top-level"
        @Marker class Outer {
            fun route(value: Long): String = "outer"
            @Marker inner class Inner {
                fun route(value: String): String = "inner"
                fun check(): String = route(3)
            }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "route", in: ast, interner: ctx.interner))
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(chosen))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["route"])
    }

    @Test
    func outerExtensionFallbackSkipsDslHiddenReceiverWithoutReorderingVisibleOnes() throws {
        let ctx = makeContextFromSource("""
        annotation class DslMarker
        @DslMarker annotation class Stage
        @Stage class Near
        @Stage class Hidden
        class Visible
        fun Hidden.read(): Int = 1
        fun Visible.read(): Int = 2
        """, includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let near = try #require(ctx.symbol("Near"))
        let hidden = try #require(ctx.symbol("Hidden"))
        let visible = try #require(ctx.symbol("Visible"))
        func receiverType(_ symbol: SymbolID) -> TypeID {
            sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: ctx.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: interner, diagnostics: ctx.diagnostics
        )
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: flow,
            interner: interner, scope: PackageScope(parent: nil, symbols: sema.symbols),
            implicitReceiverType: receiverType(near), loopDepth: 0, loopLabelStack: [],
            lambdaLabelStack: [], exportBlockLocalsForExpr: nil, flowState: DataFlowState(),
            currentFileID: try #require(ast.files.first?.fileID), enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, interner: interner),
            outerReceiverTypes: [
                (interner.intern("Visible"), receiverType(visible), visible),
                (interner.intern("Hidden"), receiverType(hidden), hidden),
            ],
            semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
        )
        let name = interner.intern("read")
        let candidates = sema.symbols.lookupAll(fqName: [name])
        #expect(candidates.count == 2)
        let result = try #require(driver.callChecker.resolveOuterImplicitReceiverExtensionCall(
            candidates: candidates, args: [],
            preparedArgs: .init(
                argTypes: [], lambdaLiteralIndices: [], inputOnlyLambdaIndices: [],
                blockedLambdaRefinement: false, hasUnresolvableImplicitLambdaParameter: false
            ),
            range: makeRange(start: 0, end: 1), calleeName: name, explicitTypeArgs: [],
            expectedType: sema.types.intType, ctx: inference
        ))
        #expect(result.receiverSymbol == visible)
        let chosen = try #require(result.resolved.chosenCallee)
        #expect(sema.symbols.functionSignature(for: chosen)?.receiverType == receiverType(visible))
        #expect(result.resolved.diagnostic == nil)
    }

}
#endif

@Suite
struct PrimitiveOuterReceiverScopeTests {
    enum Expected: Equatable, Sendable {
        case primitiveDirect
        case primitiveOuter
        case primitiveExplicit
        case innerMember
        case innerExtension
        case localFunction
    }

    @Test(arguments: [
        ("fun Int.probe(): Int = shl(bitCount = 1)", Expected.primitiveDirect),
        ("fun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .primitiveOuter),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .primitiveOuter),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Int.probe(): Inner.() -> Int = { shl(bitCount = 1) }", .innerMember),
        ("fun Other.shl(bitCount: Int): Int = 9\nfun Empty.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .innerExtension),
        ("fun Int.probe(): Empty.() -> Int = { this@probe.shl(bitCount = 1) }", .primitiveExplicit),
        ("fun Int.probe(): Inner.() -> Int = { shl(bitCount = 1) }", .innerMember),
        ("fun Empty.shl(bitCount: Int): Int = 9\nfun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }", .innerExtension),
        ("fun Int.probe(): Empty.() -> Int = {\nfun shl(bitCount: Int): Int = 9\nshl(bitCount = 1)\n}", .localFunction),
    ])
    func ordinaryPrimitiveOuterReceiverDoesNotDisturbNearerScopes(probe: String, expected: Expected) throws {
        let ctx = try semaContext(from: """
            package receiverprobe
            class Empty
            class Other
            class Inner { fun shl(bitCount: Int): Int = 7 }
            \(probe)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        // No package-level synthetic conversion adapter can rescue this call.
        #expect(sema.symbols.lookupAll(fqName: ["kotlin", "shl"].map(ctx.interner.intern)).isEmpty)
        let call: ExprID
        if expected == .primitiveExplicit {
            call = try #require(memberCallExprIDs(named: "shl", in: ast, interner: ctx.interner).first)
        } else {
            call = try #require(nameRefCallExprID(named: "shl", in: ast, interner: ctx.interner))
        }
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        switch expected {
        case .primitiveDirect, .primitiveOuter, .primitiveExplicit:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Int", "shl"])
            #expect(symbol.flags.contains(.compilerDefinedMember))
            #expect(sema.symbols.functionSignature(for: callee)?.receiverType == sema.types.intType)
        case .innerMember:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "Inner", "shl"])
        case .innerExtension:
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "shl"])
        case .localFunction:
            #expect(symbol.flags.contains(.localFunction))
        }
        if expected == .primitiveOuter {
            let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
            #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
        }
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func aliasedExtensionAndPrimitiveCallableReferenceRemainAvailable() throws {
        let ctx = try semaContext(from: [
            """
            package aliases
            fun Int.shift(): Int = this.shl(1)
            """,
            """
            package receiverprobe
            import aliases.shift as renamed
            class Empty
            fun Int.aliased(): Empty.() -> Int = { renamed() }
            fun reference(): (Int, Int) -> Int = Int::shl
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "renamed", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["aliases", "shift"])
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func inapplicableAliasedExtensionDoesNotHideOuterPrimitiveMember() throws {
        let ctx = try semaContext(from: [
            """
            package aliases
            class Other
            fun Other.shift(bitCount: Int): Int = 99
            """,
            """
            package receiverprobe
            import aliases.shift as shl
            class Empty
            fun Int.probe(): Empty.() -> Int = { shl(bitCount = 1) }
            """,
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "shl", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "Int", "shl"])
        let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
    }

    @Test(arguments: [
        """
        class Empty
        class Other
        fun Other.route(): Int = 1
        fun Int.probe(): Empty.() -> Int = { route() }
        """,
        """
        class Empty
        class Other
        class Outer { fun route(): Int = 2 }
        fun Other.route(): Int = 1
        fun Outer?.probe(): Empty.() -> Int = { route() }
        """,
    ])
    func incompatibleExtensionCannotAdmitAbsentOrUnsafeOuterMember(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}

extension PrimitiveOuterReceiverScopeTests {
    @Test
    func incompatibleExtensionMustNotSupplyOuterMemberLambdaInputTypes() throws {
        // The ordinary late fallback cannot recover once the wrong extension
        // has supplied String as the implicit lambda input type.
        let ctx = try semaContext(from: """
            package receiverprobe
            class Empty
            class Other
            class Outer { fun route(block: (Int) -> Int): Int = block(1) }
            fun Other.route(block: (String) -> String): String = block("x")
            fun Outer.probe(): Empty.() -> Int = { route { it + 1 } }
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "route", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["receiverprobe", "Outer", "route"])
        let function = try #require(sema.symbols.lookupAll(fqName: ["receiverprobe", "probe"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.implicitReceiverOuterReceiver(for: call) == SyntheticSymbolScheme.receiverParameterSymbol(for: function))
    }
}

@Suite
struct ImplicitMemberWithLexicalFunctionTests {
    @Test
    func incompatibleExtensionDoesNotBecomeAFunctionValue() throws {
        let ctx = try kirContext(from: """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.implicitGet(): Int = get(0)
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let listGet = try #require(sema.symbols.lookup(fqName: ["kotlin", "collections", "List", "get"].map(ctx.interner.intern)))
        let selected = sema.bindings.callBindings
        #expect(selected.values.contains { $0.chosenCallee == listGet })
        let listCall = try #require(selected.first { $0.value.chosenCallee == listGet }?.key)
        #expect(sema.bindings.exprType(for: listCall) == sema.types.intType)
        #expect(sema.bindings.implicitReceiverMemberNames[listCall] == ctx.interner.intern("get"))
        #expect(ast.arena.expr(listCall) != nil)
        let function = try #require(ctx.kir?.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(value) = declaration else { return nil }
            return value
        }.first { ctx.interner.resolve($0.name) == "implicitGet" })
        let selectedLink = try #require(sema.symbols.externalLinkName(for: listGet))
        #expect(function.body.filter {
            if case let .call(_, name, args, _, _, _, _, _) = $0 {
                return ctx.interner.resolve(name) == selectedLink && args.count == 2
            }
            return false
        }.count == 1)
    }

    @Test
    func applicableExtensionAndOrdinaryUserMemberRemainSelectable() throws {
        let ctx = try kirContext(from: """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.implicitExtension(): String = get(Key())
        class UserBox<T>(val item: T) { fun get(index: Int): T = item }
        fun UserBox<String>.get(key: Key): Int = 1
        fun UserBox<String>.implicitUserGet(): String = get(0)
        """)
        let sema = try #require(ctx.sema)
        let userGet = try #require(sema.symbols.lookup(fqName: ["UserBox", "get"].map(ctx.interner.intern)))
        let listExtension = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("get")]).first {
            sema.symbols.functionSignature(for: $0)?.returnType == sema.types.stringType
        })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == userGet })
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == listExtension })
    }

    @Test
    func callableValueAndCallablePropertyStillOwnTheirCalls() throws {
        let ctx = try semaContext(from: """
        class Key
        class User(val get: (Int) -> Int)
        fun User.get(key: Key): String = "extension"
        fun User.memberValue(): Int = get(0)
        fun User.localValue(): String {
            val get: (Int) -> String = { "local" }
            return get(0)
        }
        class Token(val value: Int)
        fun Token(key: Key): String = "factory"
        fun ctor(): Token = Token(5)
        fun factory(): String = Token(Key())
        val route: (Int) -> String = { "value" }
        fun route(key: Key): Int = 1
        fun mixedValue(): String = route(0)
        """)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func bareFunctionReferenceStillRequiresInvocation() throws {
        let ctx = try semaContext(from: """
        fun ordinary(): Int = 1
        fun bad(): Any = ordinary
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0309", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0309" })
    }

    @Test(arguments: [
        """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>.bad(): Int = get("not an index")
        """,
        """
        class Key
        fun List<Int>.get(key: Key): String = "extension"
        fun List<Int>?.bad(): Int = get(0)
        """,
        """
        fun ordinary(value: Int): Int = value
        fun bad(): Int = ordinary("not an Int")
        """
    ])
    func invalidCallsAndBareFunctionValuesStayInvalid(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.hasError)
    }
}
