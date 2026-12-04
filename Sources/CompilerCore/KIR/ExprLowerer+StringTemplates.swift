extension ExprLowerer {
    func lowerStringTemplateExpr(
        parts: [StringTemplatePart],
        exprID: ExprID,
        stringType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        propertyConstantInitializers: [SymbolID: KIRExprKind],
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        func emitLiteral(_ symbol: InternedString, into instructions: inout [KIRInstruction]) -> KIRExprID {
            let id = arena.appendExpr(.stringLiteral(symbol), type: stringType)
            instructions.append(.constValue(result: id, value: .stringLiteral(symbol)))
            return id
        }

        // A template whose interpolated parts are all compile-time constants
        // is itself a compile-time constant on the JVM — folded into one
        // interned literal, so identical non-const initializers such as
        // `object A { val s = "1234$constA" }` / `object B { ... }` share the
        // same string instance (`A.s === B.s`). Mirror the `+` fold in
        // CallLowerer+Operators: `compileTimeConstantRef` resolves `const
        // val` reads only, so a plain `val`/`var` or any effectful part keeps
        // the runtime `__kk_string_concat_flat` path below (KUU-3180).
        var collector = driver.constantCollector
        collector.resolvedConstant = { constExprID in
            ConstantCollector.compileTimeConstantRef(constExprID, ast: ast, sema: sema)
        }
        if let foldedText = collector.constantStringConcatOperandText(
            exprID, ast: ast, sema: sema, interner: interner
        ) {
            return emitLiteral(interner.intern(foldedText), into: &instructions)
        }

        let plan = requireLeanResult(LeanParser.stringTemplatePlan(parts))
        var partIDs: [KIRExprID] = []
        partIDs.reserveCapacity(parts.count)
        var result: KIRExprID?
        for step in plan {
            switch step {
            case let .literal(index):
                guard case let .literal(symbol) = parts[index] else {
                    preconditionFailure("Expected a string template literal at index \(index)")
                }
                partIDs.append(emitLiteral(symbol, into: &instructions))
            case let .interpolate(index):
                guard case let .expression(partExpr) = parts[index] else {
                    preconditionFailure("Expected a string template expression at index \(index)")
                }
                let lowered = lowerExpr(
                    partExpr,
                    ast: ast,
                    sema: sema,
                    arena: arena,
                    interner: interner,
                    propertyConstantInitializers: propertyConstantInitializers,
                    instructions: &instructions
                )
                let valueType = sema.bindings.exprTypes[partExpr] ?? arena.exprType(lowered)
                let conversion = requireLeanResult(LeanParser.stringTemplateConversion(
                    valueType: valueType, stringType: stringType, types: sema.types
                ))
                let partID: KIRExprID
                switch conversion {
                case .identity:
                    partID = lowered
                case .nullableString:
                    partID = driver.callLowerer.emitNullableStringConversion(
                        valueID: lowered, stringType: stringType, arena: arena,
                        interner: interner, instructions: &instructions
                    )
                case .runtime:
                    partID = driver.callLowerer.emitRuntimeStringConversion(
                        valueID: lowered, valueType: requireLeanResult(valueType), sema: sema, arena: arena,
                        interner: interner, instructions: &instructions
                    )
                }
                partIDs.append(partID)
            case .empty:
                result = emitLiteral(interner.intern(""), into: &instructions)
            case .useFirst:
                result = partIDs[0]
            case let .concatenate(right):
                let concatResult = arena.appendTemporary(type: stringType)
                instructions.append(.call(
                    callee: interner.intern("__kk_string_concat_flat"),
                    arguments: [requireLeanResult(result), partIDs[right]],
                    result: concatResult,
                    canThrow: false
                ))
                result = concatResult
            }
        }
        return requireLeanResult(result)
    }
}
