#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberApplicabilityScopeLeanMigrationTests {
    private func fact(
        _ symbol: UInt64,
        regular: Bool = true,
        extensionCandidate: Bool = false,
        dslBlocked: Bool = false,
        visible: Bool = true,
        admissible: Bool = true,
        receiverMask: [UInt64] = [1]
    ) -> MemberApplicabilityScopeCandidateFacts {
        MemberApplicabilityScopeCandidateFacts(
            symbol: symbol,
            regularNominal: regular,
            scopeExtension: extensionCandidate,
            dslBlocked: dslBlocked,
            visible: visible,
            admissible: admissible,
            receiverMask: receiverMask
        )
    }

    @Test
    func leanSeedPrefersVisibleActiveReceiverMembers() {
        let plan = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: 2,
            original: [fact(20, receiverMask: [2])],
            initialMembers: [fact(10), fact(11, visible: false)]
        )
        #expect(plan.action == .probe)
        #expect(plan.receiver == 0)
        #expect(plan.probe == [10])
        #expect(plan.excluded == [])
    }

    @Test
    func leanSeedFallsBackToFirstCommonOuterReceiverAndFiltersDsl() {
        let plan = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: 3,
            original: [
                fact(20, dslBlocked: true, receiverMask: [0b110]),
                fact(21, regular: false, extensionCandidate: true, receiverMask: [0b110]),
            ],
            initialMembers: []
        )
        #expect(plan.action == .probe)
        #expect(plan.receiver == 1)
        #expect(plan.probe == [21])
    }

    @Test
    func leanSeedKeepsOriginalWhenOuterFallbackHasNoCommonReceiverOrVisibleMember() {
        let noReceiver = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: 2,
            original: [fact(20, receiverMask: [0])],
            initialMembers: []
        )
        #expect(noReceiver.action == .final)
        #expect(noReceiver.final == [20])

        let invisible = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: 2,
            original: [fact(21, visible: false, receiverMask: [1])],
            initialMembers: []
        )
        #expect(invisible.action == .final)
        #expect(invisible.final == [21])
    }

    @Test
    func leanProbeVerdictsControlCandidatesExclusionsAndKnownMembers() {
        let applicable = LeanParser.memberApplicabilityScopeAfterProbe(
            verdict: .applicable,
            original: [1, 2],
            current: [2],
            excluded: []
        )
        #expect(applicable.action == .final)
        #expect(applicable.final == [1, 2])
        #expect(applicable.known == [2])

        let excludedApplicable = LeanParser.memberApplicabilityScopeAfterProbe(
            verdict: .applicable,
            original: [1, 2],
            current: [3],
            excluded: [2]
        )
        #expect(excludedApplicable.final == [3])
        #expect(excludedApplicable.excluded == [2])
        #expect(excludedApplicable.known == [3])

        let deferred = LeanParser.memberApplicabilityScopeAfterProbe(
            verdict: .deferred,
            original: [1, 2],
            current: [3],
            excluded: [2]
        )
        #expect(deferred.final == [3])
        #expect(deferred.known == [])

        let inapplicable = LeanParser.memberApplicabilityScopeAfterProbe(
            verdict: .inapplicable,
            original: [1],
            current: [3, 4],
            excluded: [2, 3]
        )
        #expect(inapplicable.action == .retryNeeded)
        #expect(inapplicable.excluded == [2, 3, 4])
    }

    @Test
    func leanRetryProbesOnlyVisibleRegularMembersAtCommonReceiver() {
        let plan = LeanParser.memberApplicabilityScopeRetry(
            receiverCount: 3,
            next: [
                fact(30, dslBlocked: true, receiverMask: [0b110]),
                fact(31, receiverMask: [0b110]),
            ],
            excluded: [20]
        )
        #expect(plan.action == .probe)
        #expect(plan.receiver == 1)
        #expect(plan.probe == [31])
        #expect(plan.excluded == [20])
    }

    @Test
    func leanRetryReturnsTerminalTierWithoutProbingWhenReceiverRuleFails() {
        let nonRegular = LeanParser.memberApplicabilityScopeRetry(
            receiverCount: 2,
            next: [fact(30, regular: false, extensionCandidate: true, receiverMask: [1])],
            excluded: [20]
        )
        #expect(nonRegular.action == .final)
        #expect(nonRegular.final == [30])
        #expect(nonRegular.known == [])

        let noCommonReceiver = LeanParser.memberApplicabilityScopeRetry(
            receiverCount: 2,
            next: [fact(31, receiverMask: [1]), fact(32, receiverMask: [2])],
            excluded: [20]
        )
        #expect(noCommonReceiver.action == .final)
        #expect(noCommonReceiver.final == [31, 32])
    }

    @Test
    func leanRetryEmptyTierIsTerminalAndPreservesExclusions() {
        let plan = LeanParser.memberApplicabilityScopeRetry(
            receiverCount: 2,
            next: [],
            excluded: [20, 21]
        )
        #expect(plan.action == .final)
        #expect(plan.final == [])
        #expect(plan.excluded == [20, 21])
        #expect(plan.known == [])
    }

    @Test
    func leanRetryAdmissionAdmitsOnlyFunctionAndConstructorKinds() {
        #expect(LeanParser.memberApplicabilityScopeAdmission(
            excluded: false, kind: 7, dslBlocked: false, accessible: true
        ))
        #expect(LeanParser.memberApplicabilityScopeAdmission(
            excluded: false, kind: 8, dslBlocked: false, accessible: true
        ))
        #expect(!LeanParser.memberApplicabilityScopeAdmission(
            excluded: false, kind: 9, dslBlocked: false, accessible: true
        ))
    }

    @Test
    func leanScalarRetryAdmissionMatchesLegacyWordTransportForEveryInputKind() throws {
        for kind in UInt8.min ... UInt8.max {
            for excluded in [false, true] {
                for dslBlocked in [false, true] {
                    for accessible in [false, true] {
                        let tokens: [UInt64] = [
                            3, excluded ? 1 : 0, UInt64(kind), dslBlocked ? 1 : 0, accessible ? 1 : 0
                        ]
                        let legacy = try #require(LeanParser.runScan(
                            MemberApplicabilityScopeInput(tokens: tokens),
                            capacityBoost: tokens.count + 16
                        ))
                        #expect(legacy.valid == 1)
                        let scalar = LeanParser.memberApplicabilityScopeAdmission(
                            excluded: excluded, kind: kind, dslBlocked: dslBlocked, accessible: accessible
                        )
                        #expect(legacy.words == [scalar ? 1 : 0])
                    }
                }
            }
        }
    }

    @Test
    func leanBridgeRoundTripsNegativeSymbolWords() {
        let negative = UInt64(bitPattern: Int64(Int32(-17)))
        let plan = LeanParser.memberApplicabilityScopeSeed(
            receiverCount: 1,
            original: [],
            initialMembers: [fact(negative)]
        )
        #expect(plan.action == .probe)
        #expect(plan.probe == [negative])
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
}
#endif
