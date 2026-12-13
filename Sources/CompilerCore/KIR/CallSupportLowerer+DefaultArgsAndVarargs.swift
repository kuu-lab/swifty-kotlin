
extension CallSupportLowerer {
    func generateDefaultStubFunction(
        originalSymbol: SymbolID,
        originalName: InternedString,
        signature: FunctionSignature,
        defaultExpressions: [ExprID?],
        shared: KIRLoweringSharedContext
    ) -> KIRDeclID {
        generateDefaultStubFunction(
            originalSymbol: originalSymbol,
            originalName: originalName,
            signature: signature,
            defaultExpressions: defaultExpressions,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers
        )
    }

    func normalizedCallArguments(
        providedArguments: [KIRExprID],
        callBinding: CallBinding?,
        chosenCallee: SymbolID?,
        spreadFlags: [Bool],
        argumentLabels: [InternedString?] = [],
        shared: KIRLoweringSharedContext,
        emit instructions: inout KIRLoweringEmitContext
    ) -> NormalizedCallResult {
        normalizedCallArguments(
            providedArguments: providedArguments,
            callBinding: callBinding,
            chosenCallee: chosenCallee,
            spreadFlags: spreadFlags,
            argumentLabels: argumentLabels,
            ast: shared.ast,
            sema: shared.sema,
            arena: shared.arena,
            interner: shared.interner,
            propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions.instructions
        )
    }


    func syntheticReceiverParameterSymbol(functionSymbol: SymbolID) -> SymbolID {
        SyntheticSymbolScheme.receiverParameterSymbol(for: functionSymbol)
    }

    func builtinBinaryRuntimeCallee(for op: BinaryOp, interner: StringInterner) -> InternedString? {
        switch op {
        // `.notEqual` intentionally has no entry (same as `.equal`): both fall
        // through to the raw `.binaryOp` path, where OperatorLoweringPass picks
        // `kk_structural_ne` for reference-typed / nullable-primitive operands
        // and `kk_op_ne` for primitives. Routing `!=` through `kk_op_ne` here
        // compared object handles by raw word value, so two distinct boxes of
        // the same value compared "not equal".
        // Remaining `===`/`!==` operands use raw word equality; non-null
        // Float/Double are handled by lowerBinaryExpr's IEEE path. This is
        // also the comparison used for data-object identity checks (see
        // appendSyntheticDataObjectEqualsIfNeeded). Reference-typed operands are
        // single-word pointers, so this is a genuine pointer-identity comparison.
        case .identityEqual:
            interner.intern("kk_op_eq")
        case .notIdentityEqual:
            interner.intern("kk_op_ne")
        case .lessThan:
            interner.intern("kk_op_lt")
        case .lessOrEqual:
            interner.intern("kk_op_le")
        case .greaterThan:
            interner.intern("kk_op_gt")
        case .greaterOrEqual:
            interner.intern("kk_op_ge")
        case .logicalAnd:
            interner.intern("kk_op_and")
        case .logicalOr:
            interner.intern("kk_op_or")
        default:
            nil
        }
    }
}
