
extension ControlFlowLowerer {

    func isBuiltInSignedRange(
        iterableExpr: ExprID,
        iterableType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        let nonNullType = sema.types.makeNonNullable(iterableType)
        if sema.bindings.isFloatingPointRangeExpr(iterableExpr)
            || sema.bindings.isUIntRangeExpr(iterableExpr)
            || sema.bindings.isULongRangeExpr(iterableExpr)
            || nonNullType == sema.types.uintType
            || nonNullType == sema.types.ulongType {
            return false
        }
        if sema.bindings.isRangeExpr(iterableExpr)
            || ControlFlowTypeChecker.isRangeExpression(iterableExpr, ast: ast)
            || isBuiltInRangeMemberCall(iterableExpr, ast: ast, sema: sema, interner: interner) {
            if nonNullType == sema.types.intType
                || nonNullType == sema.types.longType
                || nonNullType == sema.types.charType
            {
                return true
            }
            guard let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema),
                  isRangeLikeClass(symbol, interner: interner)
            else {
                return false
            }
            return KnownCompilerNames(interner: interner).isSignedRangeLikeClassName(symbol.name)
        }
        guard let (_, symbol) = resolveClassTypeSymbol(nonNullType, sema: sema),
              isRangeLikeClass(symbol, interner: interner)
        else {
            return false
        }
        return KnownCompilerNames(interner: interner).isSignedRangeLikeClassName(symbol.name)
    }

    /// `downTo` and `step` are represented as member-call nodes by the parser
    /// even though they are built-in range constructors. Use their resolved
    /// runtime links so a source-defined function with the same name is not
    /// mistaken for a built-in range.
    private func isBuiltInRangeMemberCall(
        _ exprID: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> Bool {
        guard case let .memberCall(receiver, callee, _, _, _) = ast.arena.expr(exprID),
              ["until", "rangeUntil", "downTo", "step"].contains(interner.resolve(callee)),
              let chosen = sema.bindings.callBinding(for: exprID)?.chosenCallee,
              let linkName = sema.symbols.externalLinkName(for: chosen)
        else {
            return false
        }
        let signedLinks = [
            "__kk_op_rangeUntil",
            "__kk_op_downTo",
            "__kk_op_step",
            "__kk_char_range_step",
        ]
        guard signedLinks.contains(linkName) else {
            return false
        }
        if linkName == "__kk_op_step" || linkName == "__kk_char_range_step" {
            return isBuiltInSignedRange(
                iterableExpr: receiver,
                iterableType: sema.bindings.exprType(for: receiver) ?? sema.types.anyType,
                ast: ast,
                sema: sema,
                interner: interner
            )
        }
        return true
    }

    struct CustomIteratorResolution {
        let iteratorSymbol: SymbolID
        let iteratorType: TypeID
        let hasNextSymbol: SymbolID
        let nextSymbol: SymbolID
    }

    private struct IteratorOperatorMatch {
        let symbol: SymbolID
        let substitution: [TypeVarID: TypeID]
        let typeVarBySymbol: [SymbolID: TypeVarID]
    }

    func isRangeLikeClass(_ classSymbol: SemanticSymbol, interner: StringInterner) -> Bool {
        KnownCompilerNames(interner: interner).isRangeLikeSymbol(classSymbol)
    }

    private func iteratorCandidateFacts(
        for candidate: SymbolID,
        sema: SemaModule
    ) -> LeanParser.IteratorCandidateFacts {
        guard let symbol = sema.symbols.symbol(candidate) else { return [] }
        let signature = sema.symbols.functionSignature(for: candidate)
        var facts: LeanParser.IteratorCandidateFacts = [.hasSymbol]
        if signature?.parameterTypes.isEmpty == true { facts.insert(.hasNoParameters) }
        if symbol.flags.contains(.operatorFunction) { facts.insert(.isOperator) }
        if symbol.flags.contains(.synthetic) {
            facts.insert(.isSynthetic)
            if sema.symbols.isSourceBackedSymbol(candidate) { facts.insert(.isSourceBacked) }
        }
        if symbol.kind == .function { facts.insert(.isFunction) }
        if signature?.receiverType != nil { facts.insert(.hasExtensionReceiver) }
        return facts
    }

    private func resolveIteratorOperator(
        named name: String,
        search: LeanParser.IteratorCandidateSearch,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> IteratorOperatorMatch? {
        let internedName = interner.intern(name)
        let members = TypeCheckHelpers().collectMemberFunctionCandidates(
            named: internedName,
            receiverType: receiverType,
            sema: sema,
            interner: interner
        )
        let facts = members.map { iteratorCandidateFacts(for: $0, sema: sema) }
        switch LeanParser.selectIteratorCandidate(search, facts: facts) {
        case let .candidate(index):
            return IteratorOperatorMatch(symbol: members[index], substitution: [:], typeVarBySymbol: [:])
        case .searchBundled:
            return resolveBundledOperatorExtension(
                named: internedName,
                receiverType: receiverType,
                sema: sema,
                interner: interner
            )
        case .exhausted:
            return nil
        }
    }

    private func resolveBundledOperatorExtension(
        named name: InternedString,
        receiverType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> IteratorOperatorMatch? {
        let nonNullReceiverType = sema.types.makeNonNullable(receiverType)
        let classSymbol = resolveClassTypeSymbol(nonNullReceiverType, sema: sema)?.1
        let isCharSequenceLike = sema.types.isSubtype(nonNullReceiverType, sema.types.stringType)
            || (sema.types.charSequenceInterfaceSymbol.map { symbol in
                let charSequenceType = sema.types.make(.classType(ClassType(
                    classSymbol: symbol,
                    args: [],
                    nullability: .nonNull
                )))
                return sema.types.isSubtype(nonNullReceiverType, charSequenceType)
            } ?? false)
        guard isCharSequenceLike || classSymbol != nil else {
            return nil
        }
        var packageFQNames: [[InternedString]] = classSymbol.map { [Array($0.fqName.dropLast())] } ?? []
        if isCharSequenceLike {
            let textPackage = [interner.intern("kotlin"), interner.intern("text")]
            if !packageFQNames.contains(textPackage) {
                packageFQNames.append(textPackage)
            }
        }
        for packageFQName in packageFQNames {
            let candidates = sema.symbols.lookupAll(fqName: packageFQName + [name])
            let facts = candidates.map { iteratorCandidateFacts(for: $0, sema: sema) }
            var start = 0
            while start < candidates.count,
                  case let .candidate(offset) = LeanParser.selectIteratorCandidate(.bundledExtension, facts: facts[start...])
            {
                let index = start + offset
                start = index + 1
                let candidate = candidates[index]
                guard let signature = sema.symbols.functionSignature(for: candidate),
                      let candidateReceiverType = signature.receiverType
                else {
                    preconditionFailure("Selected iterator extension is missing its receiver signature")
                }

                // Solving a generic receiver such as Channel<E> also specializes the iterator's return type.
                let typeVarBySymbol = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
                if !typeVarBySymbol.isEmpty {
                    let resolver = OverloadResolver()
                    let constraints = resolver.decomposeSubtypeConstraint(
                        subtype: receiverType,
                        supertype: candidateReceiverType,
                        typeVarBySymbol: typeVarBySymbol,
                        typeSystem: sema.types,
                        blameRange: nil
                    )
                    let variables = resolver.usedTypeVariables(from: constraints)
                    if !variables.isEmpty {
                        let solution = ConstraintSolver().solve(
                            vars: variables,
                            constraints: constraints,
                            typeSystem: sema.types
                        )
                        if solution.isSuccess {
                            return IteratorOperatorMatch(
                                symbol: candidate,
                                substitution: solution.substitution,
                                typeVarBySymbol: typeVarBySymbol
                            )
                        }
                    }
                }
                if sema.types.isSubtype(receiverType, candidateReceiverType) {
                    return IteratorOperatorMatch(
                        symbol: candidate,
                        substitution: [:],
                        typeVarBySymbol: typeVarBySymbol
                    )
                }
            }
        }
        return nil
    }

    func resolveDirectRangeIteratorOperator(
        iterableExpr: ExprID,
        iterableType: TypeID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) -> CustomIteratorResolution? {
        guard sema.bindings.isRangeExpr(iterableExpr)
            || ControlFlowTypeChecker.isRangeExpression(iterableExpr, ast: ast)
        else {
            return nil
        }
        let nonNullType = sema.types.makeNonNullable(iterableType)
        let rangeClassName: String
        if sema.bindings.isCharRangeExpr(iterableExpr) || nonNullType == sema.types.charType {
            rangeClassName = "CharRange"
        } else if sema.bindings.isULongRangeExpr(iterableExpr) || nonNullType == sema.types.ulongType {
            rangeClassName = "ULongRange"
        } else if sema.bindings.isUIntRangeExpr(iterableExpr) || nonNullType == sema.types.uintType {
            rangeClassName = "UIntRange"
        } else if nonNullType == sema.types.longType {
            rangeClassName = "LongRange"
        } else if nonNullType == sema.types.intType {
            rangeClassName = "IntRange"
        } else {
            return nil
        }
        guard let rangeClassSymbol = sema.symbols.lookup(fqName: [
            interner.intern("kotlin"),
            interner.intern("ranges"),
            interner.intern(rangeClassName),
        ]) else {
            return nil
        }
        let rangeType = sema.types.make(.classType(ClassType(
            classSymbol: rangeClassSymbol,
            args: [],
            nullability: .nonNull
        )))
        return resolveCustomIteratorOperator(
            iterableType: rangeType,
            sema: sema,
            interner: interner
        )
    }

    func resolveCustomIteratorOperator(
        iterableType: TypeID,
        sema: SemaModule,
        interner: StringInterner
    ) -> CustomIteratorResolution? {
        let nonNullType = sema.types.makeNonNullable(iterableType)
        let isCharSequenceLike: Bool = {
            if sema.types.isSubtype(nonNullType, sema.types.stringType) {
                return true
            }
            guard let charSequenceSymbol = sema.types.charSequenceInterfaceSymbol else {
                return false
            }
            let charSequenceType = sema.types.make(.classType(ClassType(
                classSymbol: charSequenceSymbol,
                args: [],
                nullability: .nonNull
            )))
            return sema.types.isSubtype(nonNullType, charSequenceType)
        }()
        let classSymbol = resolveClassTypeSymbol(nonNullType, sema: sema)?.1
        guard isCharSequenceLike || {
            guard let classSymbol else { return false }
            return !classSymbol.flags.contains(.synthetic)
                || isRangeLikeClass(classSymbol, interner: interner)
                || KnownCompilerNames(interner: interner).isChannelSymbol(classSymbol)
                || KnownCompilerNames(interner: interner).isSequenceSymbol(classSymbol)
                || sema.symbols.isSourceBackedSymbol(classSymbol.id)
        }() else {
            return nil
        }

        guard let iterator = resolveIteratorOperator(
            named: "iterator",
            search: .iteratorMember,
            receiverType: nonNullType,
            sema: sema,
            interner: interner
        ), let iteratorSignature = sema.symbols.functionSignature(for: iterator.symbol) else {
            return nil
        }

        let iteratorReturnType = sema.types.substituteTypeParameters(
            in: iteratorSignature.returnType,
            substitution: iterator.substitution,
            typeVarBySymbol: iterator.typeVarBySymbol
        )

        let hasNext = resolveIteratorOperator(
            named: "hasNext",
            search: .hasNextMember,
            receiverType: iteratorReturnType,
            sema: sema,
            interner: interner
        )
        let next = resolveIteratorOperator(
            named: "next",
            search: .nextMember,
            receiverType: iteratorReturnType,
            sema: sema,
            interner: interner
        )
        guard let hasNext, let next else {
            return nil
        }

        return CustomIteratorResolution(
            iteratorSymbol: iterator.symbol,
            iteratorType: iteratorReturnType,
            hasNextSymbol: hasNext.symbol,
            nextSymbol: next.symbol
        )
    }
}
