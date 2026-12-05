#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NullableAnyExtensionFallbackLeanTests {
    @Test
    func leanDecisionRequiresTheNullableAnyExtensionFallbackShape() throws {
        func input(
            isClassNameReceiver: UInt8 = 0,
            safeCall: UInt8 = 0,
            hasArguments: UInt8 = 0,
            hasExplicitTypeArguments: UInt8 = 0,
            isExplicitCall: UInt8 = 1,
            hasInvisibleCandidates: UInt8 = 0,
            receiverNullable: UInt8 = 1,
            memberNameTag: UInt8 = 1,
            hasApplicableNullableExtension: UInt8 = 0
        ) -> NullableAnyExtensionFallbackInput {
            NullableAnyExtensionFallbackInput(
                isClassNameReceiver: isClassNameReceiver,
                safeCall: safeCall,
                hasArguments: hasArguments,
                hasExplicitTypeArguments: hasExplicitTypeArguments,
                isExplicitCall: isExplicitCall,
                hasInvisibleCandidates: hasInvisibleCandidates,
                receiverNullable: receiverNullable,
                memberNameTag: memberNameTag,
                hasApplicableNullableExtension: hasApplicableNullableExtension
            )
        }

        #expect(LeanParser.selectNullableAnyExtensionFallback(input())?.tag == 1)
        #expect(LeanParser.selectNullableAnyExtensionFallback(input(memberNameTag: 2))?.tag == 2)

        let rejectedInputs = [
            input(isClassNameReceiver: 1),
            input(safeCall: 1),
            input(hasArguments: 1),
            input(hasExplicitTypeArguments: 1),
            input(isExplicitCall: 0),
            input(hasInvisibleCandidates: 1),
            input(receiverNullable: 0),
            input(hasApplicableNullableExtension: 1),
            input(memberNameTag: 0),
        ]
        for rejectedInput in rejectedInputs {
            #expect(LeanParser.selectNullableAnyExtensionFallback(rejectedInput)?.tag == 0)
        }
    }

    @Test
    func nullableReceiverFallbackBindsTheAnyABIInKIR() throws {
        let ctx = try kirContext(from: """
        class Box

        fun renderText(value: Box?): String = value.toString()
        fun renderHash(value: Box?): Int = value.hashCode()
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let path = try #require(ctx.options.inputs.first)
        let toStringCall = try #require(memberCallExprIDs(
            named: "toString", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        let hashCodeCall = try #require(memberCallExprIDs(
            named: "hashCode", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)

        #expect(ast.arena.isExplicitCall(toStringCall))
        #expect(ast.arena.isExplicitCall(hashCodeCall))
        #expect(sema.bindings.exprType(for: toStringCall) == sema.types.stringType)
        #expect(sema.bindings.exprType(for: hashCodeCall) == sema.types.intType)
        #expect(sema.bindings.callBinding(for: toStringCall) == nil)
        #expect(sema.bindings.callBinding(for: hashCodeCall) == nil)

        let stringCallees = extractCallees(
            from: try findKIRFunctionBody(named: "renderText", in: module, interner: ctx.interner),
            interner: ctx.interner
        )
        let hashCallees = extractCallees(
            from: try findKIRFunctionBody(named: "renderHash", in: module, interner: ctx.interner),
            interner: ctx.interner
        )
        #expect(stringCallees.contains("kk_any_to_string"))
        #expect(hashCallees.contains("kk_any_hashCode"))
    }

    @Test
    func applicableNullableUserExtensionKeepsItsCallBinding() throws {
        let ctx = try kirContext(from: """
        class Box

        fun Box?.toString(): String = "custom"
        fun renderText(value: Box?): String = value.toString()
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let call = try #require(memberCallExprIDs(
            named: "toString", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let declaredReceiver = try #require(signature.receiverType)
        let inputFileID = try #require(ctx.sourceManager.fileID(forPath: path))

        #expect(ctx.errorDiagnostics.isEmpty)
        #expect(sema.types.nullability(of: declaredReceiver) == .nullable)
        #expect(declaredReceiver != sema.types.nullableAnyType)
        #expect(sema.symbols.sourceFileID(for: chosen) == inputFileID)
        #expect(sema.types.nullability(of: sema.bindings.exprType(for: call) ?? sema.types.errorType) == .nonNull)
        #expect(chosen != .invalid)
    }

    @Test
    func inaccessibleNullableExtensionDoesNotBlockFallback() throws {
        let ctx = try kirContext(
            from: [
                """
                class Box
                private fun Box?.toString(): String = "hidden"
                """,
                """
                fun renderText(value: Box?): String = value.toString()
                """,
            ],
            includeStdlib: false
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let path = try #require(ctx.options.inputs.last)
        let call = try #require(memberCallExprIDs(
            named: "toString", in: ast, path: path, ctx: ctx, interner: ctx.interner
        ).first)
        let body = try findKIRFunctionBody(
            named: "renderText", in: module, interner: ctx.interner
        )

        #expect(ctx.errorDiagnostics.isEmpty)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        #expect(extractCallees(from: body, interner: ctx.interner).contains("kk_any_to_string"))
    }

    @Test
    func safeCallAndInapplicableCallShapesDoNotUseNullableAnyFallback() throws {
        let safeContext = try kirContext(from: """
        class Box

        fun renderText(value: Box?): String? = value?.toString()
        """, includeStdlib: false)
        let safeAST = try #require(safeContext.ast)
        let safeSema = try #require(safeContext.sema)
        let safeModule = try #require(safeContext.kir)
        let safePath = try #require(safeContext.options.inputs.first)
        let safeCall = try #require(allExprIDs(
            in: safeAST, path: safePath, ctx: safeContext
        ) { _, expr in
            if case .safeMemberCall = expr { return true }
            return false
        }.first)
        let safeResult = try #require(safeSema.bindings.exprType(for: safeCall))
        let safeBody = try findKIRFunctionBody(
            named: "renderText", in: safeModule, interner: safeContext.interner
        )

        #expect(safeSema.types.nullability(of: safeResult) == .nullable)
        #expect(safeBody.contains { if case .jumpIfNotNull = $0 { true } else { false } })

        let rejectedContext = try semaContext(
            from: """
            class Box

            fun withArgument(value: Box?) = value.hashCode(1)
            fun withTypeArgument(value: Box?) = value.toString<Int>()
            """,
            expecting: [.error(count: 2)],
            includeStdlib: false
        )
        let rejectedAST = try #require(rejectedContext.ast)
        let rejectedSema = try #require(rejectedContext.sema)
        let rejectedPath = try #require(rejectedContext.options.inputs.first)
        let calls = allExprIDs(
            in: rejectedAST, path: rejectedPath, ctx: rejectedContext
        ) { _, expr in
            if case .memberCall = expr { return true }
            return false
        }
        let hashCall = try #require(calls.first { id in
            guard case let .memberCall(_, callee, _, args, _) = rejectedAST.arena.expr(id) else { return false }
            return rejectedContext.interner.resolve(callee) == "hashCode" && args.count == 1
        })
        let genericCall = try #require(calls.first { id in
            guard case let .memberCall(_, callee, typeArgs, _, _) = rejectedAST.arena.expr(id) else { return false }
            return rejectedContext.interner.resolve(callee) == "toString" && !typeArgs.isEmpty
        })

        #expect(rejectedSema.bindings.exprType(for: hashCall) != rejectedSema.types.intType)
        #expect(rejectedSema.bindings.exprType(for: genericCall) != rejectedSema.types.stringType)
    }
}
#endif
