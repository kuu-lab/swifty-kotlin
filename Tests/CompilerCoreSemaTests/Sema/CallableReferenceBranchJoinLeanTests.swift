#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CallableReferenceBranchJoinLeanTests {
    @Test
    func leanPlanKeepsBranchAndWrapperOrder() {
        let plans = LeanParser.callableReferenceBranchAdaptationPlans(
            resultIsFunctionType: true,
            expressionCount: 6,
            branchTypeCount: 6,
            branches: [
                CallableReferenceBranchFacts(
                    sameTypeAsResult: false,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.block(ExprID(rawValue: 11)), .block(ExprID(rawValue: 12)), .functionReference(ExprID(rawValue: 13))]
                ),
                CallableReferenceBranchFacts(
                    sameTypeAsResult: false,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.block(ExprID(rawValue: 21)), .propertyReference(ExprID(rawValue: 22))]
                ),
                CallableReferenceBranchFacts(
                    sameTypeAsResult: true,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.functionReference(ExprID(rawValue: 31))]
                ),
                CallableReferenceBranchFacts(
                    sameTypeAsResult: false,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.functionReference(ExprID(rawValue: 41))]
                ),
                CallableReferenceBranchFacts(
                    sameTypeAsResult: false,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.blockWithoutTrailingExpression(ExprID(rawValue: 51))]
                ),
                CallableReferenceBranchFacts(
                    sameTypeAsResult: false,
                    isFunctionType: true,
                    isSubtypeOfResult: true,
                    path: [.other(ExprID(rawValue: 61))]
                ),
            ]
        )
        #expect(plans.count == 2)
        #expect(plans[0].branchIndex == 0)
        #expect(plans[0].reference == ExprID(rawValue: 13))
        #expect(plans[0].wrappers == [ExprID(rawValue: 12), ExprID(rawValue: 11)])
        #expect(plans[1].branchIndex == 3)
        #expect(plans[1].reference == ExprID(rawValue: 41))
        #expect(plans[1].wrappers.isEmpty)
        #expect(LeanParser.callableReferenceBranchAdaptationPlans(
            resultIsFunctionType: false,
            expressionCount: 1,
            branchTypeCount: 1,
            branches: [CallableReferenceBranchFacts(
                sameTypeAsResult: false,
                isFunctionType: true,
                isSubtypeOfResult: true,
                path: [.functionReference(ExprID(rawValue: 51))]
            )]
        ).isEmpty)
        #expect(LeanParser.callableReferenceBranchAdaptationPlans(
            resultIsFunctionType: true,
            expressionCount: 2,
            branchTypeCount: 1,
            branches: [CallableReferenceBranchFacts(
                sameTypeAsResult: false,
                isFunctionType: true,
                isSubtypeOfResult: true,
                path: [.functionReference(ExprID(rawValue: 61))]
            )]
        ).isEmpty)
    }

    @Test
    func productionIfWhenAndPropertyReferenceBranches() throws {
        let ctx = makeContextFromSource("""
            fun narrowWhen(): String = "narrow"
            fun wideWhen(): Any = "wide"
            fun wideIf(): Any = "wide"
            fun wideMixed(): Any = "wide"
            class Holder<T>(val propertyForJoin: T) {
                fun getJoined(): T = propertyForJoin
            }
            fun chooseWhen(flag: Boolean) = when (flag) {
                true -> { val marker = 1; ::narrowWhen }
                else -> ::wideWhen
            }
            fun chooseIf(flag: Boolean, holder: Holder<String>) =
                if (flag) holder::getJoined else ::wideIf
            fun chooseMixed(flag: Boolean, holder: Holder<String>) =
                if (flag) holder::propertyForJoin else ::wideMixed
            """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected errors: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let narrowReference = try #require(reference(named: "narrowWhen", in: ast, interner: ctx.interner))
        let wideWhenReference = try #require(reference(named: "wideWhen", in: ast, interner: ctx.interner))
        let narrowBinding = try #require(sema.bindings.callableReferenceBinding(for: narrowReference))
        #expect(narrowBinding.isCallableReferenceAdapter)
        let whenReferenceType = try #require(sema.bindings.exprType(for: narrowReference))
        #expect(whenReferenceType == sema.bindings.exprType(for: wideWhenReference))
        let whenWrapper = try #require(blockWrapper(endingIn: narrowReference, in: ast))
        #expect(sema.bindings.exprType(for: whenWrapper) == whenReferenceType)

        let boundReference = try #require(reference(named: "getJoined", in: ast, interner: ctx.interner))
        let wideIfReference = try #require(reference(named: "wideIf", in: ast, interner: ctx.interner))
        let boundBinding = try #require(sema.bindings.callableReferenceBinding(for: boundReference))
        #expect(boundBinding.isCallableReferenceAdapter)
        #expect(ctx.interner.resolve(sema.symbols.symbol(boundBinding.chosenCallee)?.name ?? .invalid) == "getJoined")
        #expect(boundBinding.substitutedTypeArguments.isEmpty)
        #expect(boundBinding.dispatchReceiverSymbol == nil)
        #expect(sema.bindings.callableRefKind(for: boundReference) == .functionRef)
        #expect(sema.bindings.exprType(for: boundReference) == sema.bindings.exprType(for: wideIfReference))

        let propertyReference = try #require(reference(named: "propertyForJoin", in: ast, interner: ctx.interner))
        let wideMixedReference = try #require(reference(named: "wideMixed", in: ast, interner: ctx.interner))
        #expect(sema.bindings.callableRefKind(for: propertyReference) == .propertyRef)
        #expect((sema.bindings.callableReferenceBinding(for: propertyReference)?.isCallableReferenceAdapter ?? false) == false)
        #expect((sema.bindings.callableReferenceBinding(for: wideMixedReference)?.isCallableReferenceAdapter ?? false) == false)

        let joinedFunctionType = try #require({
            if case let .functionType(functionType) = sema.types.kind(of: whenReferenceType) {
                return functionType
            }
            return nil
        }())
        let narrowType = sema.types.make(.functionType(FunctionType(
            contextReceivers: joinedFunctionType.contextReceivers,
            receiver: joinedFunctionType.receiver,
            params: joinedFunctionType.params,
            returnType: sema.types.stringType,
            isSuspend: joinedFunctionType.isSuspend,
            isCallableReference: joinedFunctionType.isCallableReference,
            nullability: joinedFunctionType.nullability,
            throws: joinedFunctionType.throws
        )))
        #expect(sema.types.isSubtype(narrowType, whenReferenceType))

        let metadata = CallBinding(
            chosenCallee: narrowBinding.chosenCallee,
            substitutedTypeArguments: [sema.types.stringType],
            parameterMapping: [0: 1],
            contextParameterArgumentMapping: [2: 3],
            defaultArgumentOwner: narrowBinding.chosenCallee,
            dispatchReceiverSymbol: narrowBinding.chosenCallee,
            contextParameterReceiverSymbols: [narrowBinding.chosenCallee, nil],
            hidesKCallable: true,
            boundContextParameterTypes: [sema.types.stringType]
        )
        sema.bindings.bindCallableReference(narrowReference, binding: metadata)
        sema.bindings.bindExprType(narrowReference, type: narrowType)

        let range = try #require(ast.arena.exprRange(narrowReference))
        let innerBlock = ast.arena.appendExpr(.blockExpr(
            statements: [], trailingExpr: narrowReference, range: range
        ))
        let outerBlock = ast.arena.appendExpr(.blockExpr(
            statements: [], trailingExpr: innerBlock, range: range
        ))
        ControlFlowTypeChecker.adaptCallableReferenceBranches(
            expressions: [outerBlock, wideWhenReference],
            branchTypes: [narrowType, whenReferenceType],
            resultType: whenReferenceType,
            ast: ast,
            sema: sema
        )

        let adaptedBinding = try #require(sema.bindings.callableReferenceBinding(for: narrowReference))
        #expect(adaptedBinding.chosenCallee == metadata.chosenCallee)
        #expect(adaptedBinding.substitutedTypeArguments == metadata.substitutedTypeArguments)
        #expect(adaptedBinding.parameterMapping == metadata.parameterMapping)
        #expect(adaptedBinding.contextParameterArgumentMapping == metadata.contextParameterArgumentMapping)
        #expect(adaptedBinding.defaultArgumentOwner == metadata.defaultArgumentOwner)
        #expect(adaptedBinding.dispatchReceiverSymbol == metadata.dispatchReceiverSymbol)
        #expect(adaptedBinding.contextParameterReceiverSymbols.count == 2)
        #expect(adaptedBinding.contextParameterReceiverSymbols[0] == metadata.contextParameterReceiverSymbols[0])
        #expect(adaptedBinding.contextParameterReceiverSymbols[1] == nil)
        #expect(adaptedBinding.isCallableReferenceAdapter)
        #expect(adaptedBinding.hidesKCallable)
        #expect(adaptedBinding.boundContextParameterTypes == metadata.boundContextParameterTypes)
        #expect(sema.bindings.exprType(for: narrowReference) == whenReferenceType)
        #expect(sema.bindings.exprType(for: innerBlock) == whenReferenceType)
        #expect(sema.bindings.exprType(for: outerBlock) == whenReferenceType)
    }

    private func reference(named name: String, in ast: ASTModule, interner: StringInterner) -> ExprID? {
        ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard case let .callableRef(_, member, _) = ast.arena.expr(expression),
                  interner.resolve(member) == name
            else {
                return nil
            }
            return expression
        }.first
    }

    private func blockWrapper(endingIn reference: ExprID, in ast: ASTModule) -> ExprID? {
        ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let expression = ExprID(rawValue: Int32(index))
            guard case let .blockExpr(_, trailingExpr?, _) = ast.arena.expr(expression),
                  terminalReference(in: trailingExpr, ast: ast) == reference
            else {
                return nil
            }
            return expression
        }.first
    }

    private func terminalReference(in expression: ExprID, ast: ASTModule) -> ExprID? {
        return switch ast.arena.expr(expression) {
        case .callableRef:
            expression
        case let .blockExpr(_, trailingExpr?, _):
            terminalReference(in: trailingExpr, ast: ast)
        default:
            nil
        }
    }
}
#endif
