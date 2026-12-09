#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineCopyTargetTypeTests {
    @Test
    func leanDecisionCoversUnitPlaceholdersAndTypedOrUntypedTargets() {
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: true, sourceIsUnit: true,
            sourceMatchesInlineReturn: true, targetHasExpression: false,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .keep)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: true, sourceIsUnit: false,
            sourceMatchesInlineReturn: false, targetHasExpression: false,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .rebindTarget)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: true, sourceIsUnit: false,
            sourceMatchesInlineReturn: false, targetHasExpression: true,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .setTargetType)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: true, sourceIsUnit: false,
            sourceMatchesInlineReturn: false, targetHasExpression: true,
            targetHasType: true,
            targetTypeMatchesSource: false
        ) == .rebindTarget)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: false, sourceIsUnit: false,
            sourceMatchesInlineReturn: true, targetHasExpression: false,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .rebindTarget)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: false, sourceIsUnit: false,
            sourceMatchesInlineReturn: true, targetHasExpression: true,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .setTargetType)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: false, sourceIsUnit: false,
            sourceMatchesInlineReturn: true, targetHasExpression: true,
            targetHasType: true,
            targetTypeMatchesSource: false
        ) == .rebindTarget)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: false, sourceIsUnit: false,
            sourceMatchesInlineReturn: true, targetHasExpression: true,
            targetHasType: true,
            targetTypeMatchesSource: true
        ) == .keep)
        #expect(LeanParser.inlineCopyTargetTypeUpdate(
            isUnitPlaceholder: false, sourceIsUnit: false,
            sourceMatchesInlineReturn: false, targetHasExpression: false,
            targetHasType: false,
            targetTypeMatchesSource: false
        ) == .keep)
    }

    @Test(arguments: [false, true])
    func sourceAndSerializedInlineCopiesRecoverTheReturnType(isSerialized: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let parameter = SymbolID(rawValue: 1)
        let targetSymbol = SymbolID(rawValue: 2)
        let sourceExpr: KIRExprID
        let targetExpr: KIRExprID
        if isSerialized {
            sourceExpr = KIRExprID(rawValue: 5000)
            targetExpr = KIRExprID(rawValue: 5001)
        } else {
            sourceExpr = arena.appendExpr(.symbolRef(parameter), type: types.intType)
            targetExpr = arena.appendTemporary(type: types.unitType)
        }
        let argument = arena.appendExpr(.intLiteral(23), type: types.intType)
        let target = KIRFunction(
            symbol: targetSymbol,
            name: interner.intern("inlineCopy"),
            params: [KIRParameter(symbol: parameter, type: types.intType)],
            returnType: types.intType,
            body: [
                .constValue(result: sourceExpr, value: .symbolRef(parameter)),
                .copy(from: sourceExpr, to: targetExpr),
                .returnValue(targetExpr),
            ],
            isSuspend: false,
            isInline: true
        )
        let module = KIRModule(files: [], arena: arena)
        let sema = makeSemaModule(symbols: symbols, types: types, diagnostics: diagnostics).ctx
        let ctx = makeKIRContext(
            moduleName: "InlineCopyTargetType",
            interner: interner,
            sema: sema,
            diagnostics: diagnostics
        )
        let pass = InlineLoweringPass()
        let initialExpressionCount = arena.expressions.count
        var labels = InlineLabelAllocator(callerBody: [])
        let expansion = try #require(pass.expandInlineCall(
            inlineTarget: target,
            arguments: [argument],
            allFunctionsBySymbol: [:],
            module: module,
            ctx: ctx,
            callerBodyIndex: InlineCallerBodyIndex(body: []),
            calleeFacts: InlineCalleeFacts(function: target, sema: sema),
            labels: &labels
        ))
        let copy = try #require(expansion.instructions.first { instruction in
            if case .copy = instruction { return true }
            return false
        })
        guard case let .copy(from, to) = copy else {
            Issue.record("Expected a copy instruction")
            return
        }
        #expect(from == argument)
        #expect(arena.exprType(to) == types.intType)
        #expect(expansion.returnedExpr == to)
        if isSerialized {
            #expect(arena.exprType(targetExpr) == nil)
            #expect(arena.expressions.count == initialExpressionCount + 1)
        } else {
            #expect(arena.exprType(targetExpr) == types.unitType)
            #expect(to != targetExpr)
            #expect(arena.expressions.count == initialExpressionCount + 1)
        }
    }
}
#endif
