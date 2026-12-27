extension CallTypeChecker {
    /// A classifier's actual companion block has precedence over the source
    /// companion anchor. Keep this discovery shared by ordinary resolution
    /// and applicability checks; a package/name match is not ownership.
    func classNameCompanionSymbols(
        owner: SymbolID?, request: MemberCallInferenceRequest
    ) -> (block: SymbolID?, source: SymbolID?) {
        guard let owner else { return (nil, nil) }
        let symbols = request.sema.symbols
        let actual = symbols.actualSymbol(for: owner)
        return (
            actual.flatMap { symbols.companionBlockObjectSymbol(for: $0, interner: request.interner) }
                ?? symbols.companionBlockObjectSymbol(for: owner, interner: request.interner),
            actual.flatMap { symbols.companionObjectSymbol(for: $0) }
                ?? symbols.companionObjectSymbol(for: owner)
        )
    }

    func directClassNameCompanionMembers(
        companions: (block: SymbolID?, source: SymbolID?),
        request: MemberCallInferenceRequest
    ) -> (candidates: [SymbolID], receiverType: TypeID?) {
        for companion in [companions.block, companions.source].compactMap({ $0 }) {
            let receiverType = request.sema.types.make(.classType(ClassType(
                classSymbol: companion, args: [], nullability: .nonNull
            )))
            let candidates = driver.helpers.collectMemberFunctionCandidates(
                named: request.calleeName, receiverType: receiverType,
                sema: request.sema, interner: request.interner
            )
            if !candidates.isEmpty { return (candidates, receiverType) }
            if companions.block == companions.source { break }
        }
        return ([], nil)
    }

    /// Probe only direct companion members, not arbitrary name lookup or
    /// synthetic extension fallbacks. A failed or inaccessible lower tier must
    /// not turn an existing static-method diagnostic into an unrelated call.
    func companionMemberCanFollowInapplicableStaticMethod(
        diagnosticCode: String, owner: SymbolID, call: CallExpr,
        request: MemberCallInferenceRequest
    ) -> Bool {
        switch diagnosticCode {
        case "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0480": break
        default: return false
        }
        let checkpoint = request.sema.diagnostics.checkpoint()
        defer { request.sema.diagnostics.rollback(to: checkpoint) }
        let companions = classNameCompanionSymbols(owner: owner, request: request)
        let members = directClassNameCompanionMembers(companions: companions, request: request)
        guard let receiverType = members.receiverType else { return false }
        let visible = request.ctx.filterByVisibility(members.candidates).visible.filter {
            !isHiddenByDeprecationOrVersionAnnotation($0, symbols: request.sema.symbols)
        }
        guard !visible.isEmpty else { return false }
        let resolved = request.ctx.resolver.resolveCall(
            candidates: visible, call: call, expectedType: request.expectedType,
            implicitReceiverType: receiverType, ctx: request.sema
        )
        return resolved.chosenCallee != nil || resolved.diagnostic?.code == "KSWIFTK-SEMA-0003"
    }
}
