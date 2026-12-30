// A lambda argument returns into an *erased* position when the higher-order
// function it is passed to declares that return as a type parameter (`R`).
// Values flowing through an erased position are boxed at runtime (the generic
// body is compiled once and stores `Any`-sized words), while the lambda body is
// type-checked against the *substituted* concrete type (`Char`, `Boolean`, ...).
// Without a bridge the two representations disagree: a `Char`-returning lambda
// passed to `fun <R> CharSequence.map(transform: (Char) -> R): List<R>` hands
// the raw scalar to the generic body, which stores it unboxed into `List<R>`,
// so printing the list yields `97` instead of `a`.

extension LambdaLowerer {
    func erasedLambdaReturnType(
        _ returnType: TypeID,
        returnsErasedGeneric: Bool,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> TypeID {
        erasedReturnBoxCallee(returnType, returnsErasedGeneric: returnsErasedGeneric,
                              sema: sema, arena: arena, interner: interner) != nil
            ? sema.types.anyType
            : returnType
    }

    /// The box is emitted here rather than left to `ABILoweringPass` because the
    /// lambda's own declared return type stays concrete in the substituted
    /// signature, so the ABI pass does not recognise the boundary.
    func boxErasedReturnValue(
        _ value: KIRExprID,
        returnType: TypeID,
        returnsErasedGeneric: Bool,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner,
        instructions: inout [KIRInstruction]
    ) -> KIRExprID {
        let returnedValue: KIRExprID
        if returnType == sema.types.unitType {
            let unit = emitConstant(.unit, type: sema.types.unitType, arena: arena, into: &instructions)
            returnedValue = unit
        } else {
            returnedValue = value
        }
        guard returnsErasedGeneric else {
            return returnedValue
        }
        // Prefer the lowered expression's concrete type over the contextual
        // function return type. Generic inference may record that return type
        // as `Any`, while a value-class expression such as `{ it }` still needs
        // its nominal class tag when it crosses the erased boundary.
        let sourceType = arena.exprType(returnedValue) ?? returnType
        return boxValueForAnySlot(
            returnedValue,
            sourceType: sourceType,
            types: sema.types,
            symbols: sema.symbols,
            interner: interner,
            arena: arena,
            resultType: sema.types.anyType,
            requireNonNull: true,
            sema: sema,
            into: &instructions
        )
    }

    private func erasedReturnBoxCallee(
        _ returnType: TypeID,
        returnsErasedGeneric: Bool,
        sema: SemaModule,
        arena: KIRArena,
        interner: StringInterner
    ) -> InternedString? {
        guard returnsErasedGeneric,
              let callee = BoxingCalleeTable.forLowering(interner: interner, arena: arena).boxCallee(
                  for: resolveValueClassKind(
                      sema.types.kind(of: returnType),
                      types: sema.types,
                      symbols: sema.symbols
                  ),
                  requireNonNull: true
              )
        else {
            return nil
        }
        return callee
    }
}

extension KIRLoweringContext {
    func lambdaReturnsErasedGeneric(
        for exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> Bool {
        erasedLambdaReturnClaim(for: exprID, ast: ast, sema: sema) != nil
    }

    /// The declared return type parameter and the call-site substitution for
    /// a lambda passed to a `() -> T`-returning parameter, when the lambda
    /// argument is itself a literal. Erased-call claim checks inside the
    /// body must verify the *substituted* claim: JVM specializes the
    /// lambda's invoke() to the call-site type argument and emits the
    /// boundary checkcast there (KUU-4496).
    func erasedLambdaReturnClaim(
        for exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule
    ) -> (declaredSymbol: SymbolID, substituted: TypeID)? {
        if erasedGenericReturnLambdaClaims == nil {
            erasedGenericReturnLambdaClaims = Self.collectErasedGenericReturnLambdaClaims(ast: ast, sema: sema)
        }
        return erasedGenericReturnLambdaClaims?[exprID]
    }

    private static func collectErasedGenericReturnLambdaClaims(
        ast: ASTModule,
        sema: SemaModule
    ) -> [ExprID: (declaredSymbol: SymbolID, substituted: TypeID)] {
        var words: [UInt64] = [0]
        var callCount = 0
        for (callExprID, binding) in sema.bindings.callBindings {
            guard let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  let arguments = callArguments(of: callExprID, ast: ast)
            else {
                continue
            }
            guard arguments.contains(where: { argument in
                if case .lambdaLiteral? = ast.arena.expr(argument.expr) { true } else { false }
            }) else {
                continue
            }
            words.append(UInt64(arguments.count))
            words.append(UInt64(signature.parameterTypes.count))
            words.append(UInt64(binding.parameterMapping.count))
            words.append(UInt64(signature.typeParameterSymbols.count))
            words.append(UInt64(binding.substitutedTypeArguments.count))
            for argument in arguments {
                let isLambdaLiteral: UInt64
                if case .lambdaLiteral? = ast.arena.expr(argument.expr) {
                    isLambdaLiteral = 1
                } else {
                    isLambdaLiteral = 0
                }
                let hasFunctionType: UInt64
                let functionReturnType: UInt64
                if let boundType = sema.bindings.exprType(for: argument.expr),
                   case let .functionType(functionType) = sema.types.kind(of: boundType) {
                    hasFunctionType = 1
                    functionReturnType = rawWord(functionType.returnType.rawValue)
                } else {
                    hasFunctionType = 0
                    functionReturnType = 0
                }
                words.append(contentsOf: [
                    rawWord(argument.expr.rawValue), isLambdaLiteral, hasFunctionType, functionReturnType,
                ])
            }
            for parameterType in signature.parameterTypes {
                let returnKind: UInt64
                let returnType: UInt64
                let returnSymbol: UInt64
                if case let .functionType(functionType) = sema.types.kind(of: parameterType) {
                    returnType = rawWord(functionType.returnType.rawValue)
                    if case let .typeParam(parameter) = sema.types.kind(of: functionType.returnType) {
                        returnKind = 2
                        returnSymbol = rawWord(parameter.symbol.rawValue)
                    } else {
                        returnKind = 1
                        returnSymbol = 0
                    }
                } else {
                    returnKind = 0
                    returnType = 0
                    returnSymbol = 0
                }
                words.append(contentsOf: [returnKind, returnType, returnSymbol])
            }
            for (argIndex, paramIndex) in binding.parameterMapping {
                words.append(rawWord(argIndex))
                words.append(rawWord(paramIndex))
            }
            words.append(contentsOf: signature.typeParameterSymbols.map { rawWord($0.rawValue) })
            words.append(contentsOf: binding.substitutedTypeArguments.map { rawWord($0.rawValue) })
            callCount += 1
        }
        words[0] = UInt64(callCount)
        let claims = requireLeanResult(LeanParser.erasedGenericReturnLambdaClaims(words: words))
        var result: [ExprID: (declaredSymbol: SymbolID, substituted: TypeID)] = [:]
        for index in stride(from: 0, to: claims.count, by: 3) {
            guard let exprRaw = UInt32(exactly: claims[index]),
                  let symbolRaw = UInt32(exactly: claims[index + 1]),
                  let typeRaw = UInt32(exactly: claims[index + 2])
            else {
                preconditionFailure("Lean returned an out-of-range erased lambda claim")
            }
            result[ExprID(rawValue: Int32(bitPattern: exprRaw))] = (
                declaredSymbol: SymbolID(rawValue: Int32(bitPattern: symbolRaw)),
                substituted: TypeID(rawValue: Int32(bitPattern: typeRaw))
            )
        }
        return result
    }

    private static func rawWord(_ value: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: value))
    }

    private static func rawWord(_ value: Int) -> UInt64 {
        UInt64(bitPattern: Int64(value))
    }

    private static func callArguments(of exprID: ExprID, ast: ASTModule) -> [CallArgument]? {
        switch ast.arena.expr(exprID) {
        case let .call(_, _, args, _),
             let .memberCall(_, _, _, args, _),
             let .safeMemberCall(_, _, _, args, _):
            args
        default:
            nil
        }
    }
}
