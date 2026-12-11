extension KIRLoweringDriver {
    func synthesizeReferencedSyntheticCompanions(
        shared: KIRLoweringSharedContext
    ) -> [KIRDeclID] {
        let sema = shared.sema
        let arena = shared.arena
        let interner = shared.interner

        let synthesisPlan = LeanParser.referencedSyntheticCompanionPlan(
            sema: sema,
            arena: arena,
            interner: interner
        )
        guard !synthesisPlan.isEmpty else { return [] }

        var declIDs: [KIRDeclID] = []

        for planEntry in synthesisPlan {
            let companionSymbol = planEntry.symbol
            guard sema.symbols.symbol(companionSymbol) != nil else { continue }
            let companionType = sema.types.make(.classType(ClassType(
                classSymbol: companionSymbol,
                args: [],
                nullability: .nonNull
            )))

            if planEntry.emitNominalType {
                declIDs.append(arena.appendDecl(.nominalType(KIRNominalType(symbol: companionSymbol))))
            }
            declIDs.append(arena.appendDecl(.global(KIRGlobal(
                symbol: companionSymbol,
                type: companionType
            ))))
            let initializerSymbol = ctx.allocateSyntheticGeneratedSymbol()
            let initializerName = interner.intern("__kk_synthetic_companion_init_\(companionSymbol.rawValue)")
            var body: KIRLoweringEmitContext = [.beginBlock]

            let slotCount = Int64(max(sema.symbols.nominalLayout(for: companionSymbol)?.instanceSizeWords ?? 1, 1))
            let slotCountExpr = arena.appendExpr(.intLiteral(slotCount), type: sema.types.intType)
            body.append(.constValue(result: slotCountExpr, value: .intLiteral(slotCount)))

            let classID = RuntimeTypeCheckToken.stableNominalTypeID(
                symbol: companionSymbol,
                sema: sema,
                interner: interner
            )
            let classIDExpr = arena.appendExpr(.intLiteral(classID), type: sema.types.intType)
            body.append(.constValue(result: classIDExpr, value: .intLiteral(classID)))

            let singleton = arena.appendTemporary(type: companionType)
            body.append(.call(
                callee: interner.intern("kk_object_new"),
                arguments: [slotCountExpr, classIDExpr],
                result: singleton,
                canThrow: false
            ))
            body.append(.storeGlobal(value: singleton, symbol: companionSymbol))
            body.append(.returnUnit)
            body.append(.endBlock)

            declIDs.append(arena.appendDecl(.function(KIRFunction(
                symbol: initializerSymbol,
                name: initializerName,
                params: [],
                returnType: sema.types.unitType,
                body: body,
                isSuspend: false,
                isInline: false
            ))))
            ctx.registerCompanionInitializer(symbol: initializerSymbol, name: initializerName)
        }

        return declIDs
    }
}
