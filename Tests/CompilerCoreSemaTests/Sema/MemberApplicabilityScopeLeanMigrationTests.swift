#if canImport(Testing)
import Foundation
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MemberApplicabilityScopeLeanMigrationTests {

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
