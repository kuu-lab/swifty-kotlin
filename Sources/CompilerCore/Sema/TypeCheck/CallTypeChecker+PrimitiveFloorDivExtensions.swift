extension CallTypeChecker {
    func hasUserFloorDivExtension(
        _ request: MemberCallInferenceRequest,
        lookupReceiverType: TypeID,
        argTypes: [TypeID],
        locals: LocalBindings
    ) -> Bool {
        let receiver = request.sema.types.makeNonNullable(lookupReceiverType)
        let receiverIsPrimitive: Bool
        if case .primitive = request.sema.types.kind(of: receiver) {
            receiverIsPrimitive = true
        } else {
            receiverIsPrimitive = false
        }
        guard receiverIsPrimitive else {
            return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                receiverIsPrimitive: false,
                candidateWords: []
            ))
        }
        let candidates = collectExtensionCallCandidates(
            named: request.calleeName,
            memberLookupType: lookupReceiverType,
            isSuperCall: false,
            supertypeSymbols: [],
            ctx: request.ctx,
            locals: locals,
            sema: request.sema,
            interner: request.interner,
            callShapeMatches: {
                self.extensionCandidateMatchesCallShape(
                    $0, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
                )
            },
            requiresInfix: request.ctx.ast.arena.isInfixCall(request.id)
        )
        let kotlinPackage = request.interner.intern("kotlin")
        return candidates.contains { candidate in
            let candidateWord: UInt64
            guard let symbol = request.sema.symbols.symbol(candidate) else {
                candidateWord = LeanParser.primitiveFloorDivOverrideCandidateWord(
                    symbolFound: false,
                    accessible: false,
                    callShapeMatches: false,
                    originKnown: false,
                    originIsUser: false,
                    fqNameFirstIsKotlin: false
                )
                return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                    receiverIsPrimitive: true,
                    candidateWords: [candidateWord]
                ))
            }
            let accessible = request.ctx.visibilityChecker.isAccessible(
                symbol, fromFile: request.ctx.currentFileID, enclosingClass: request.ctx.enclosingClassSymbol
            )
            let callShapeMatches = accessible && extensionCandidateMatchesCallShape(
                candidate, request: request, argumentTypes: argTypes, receiverType: lookupReceiverType
            )
            var originKnown = false
            var originIsUser = false
            if let file = symbol.declSite?.start.file, let origin = driver.sourceManager?.origin(of: file) {
                originKnown = true
                originIsUser = origin == .user
            }
            candidateWord = LeanParser.primitiveFloorDivOverrideCandidateWord(
                symbolFound: true,
                accessible: accessible,
                callShapeMatches: callShapeMatches,
                originKnown: originKnown,
                originIsUser: originIsUser,
                fqNameFirstIsKotlin: symbol.fqName.first == kotlinPackage
            )
            return requireLeanResult(LeanParser.primitiveFloorDivHasUserExtension(
                receiverIsPrimitive: true,
                candidateWords: [candidateWord]
            ))
        }
    }
}
