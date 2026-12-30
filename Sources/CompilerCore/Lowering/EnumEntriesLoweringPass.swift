
final class EnumEntriesLoweringPass: LoweringPass {
    static let name = "EnumEntriesLowering"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    func run(module: KIRModule, ctx: KIRContext) throws {
        guard let sema = ctx.sema else {
            module.recordLowering(Self.name)
            return
        }
        let entriesName = ctx.interner.intern("entries")
        let entriesGetName = ctx.interner.intern("entries$get")

        module.arena.transformFunctions { function in
            // Each rewrite replaces exactly one instruction. Keep the original
            // body and aligned locations shared unless their contents change.
            var body = function.body
            for (index, instruction) in function.body.enumerated() {
                if let rewritten = self.rewriteEntriesAccess(
                    instruction: instruction,
                    sema: sema,
                    arena: module.arena,
                    entriesName: entriesName,
                    entriesGetName: entriesGetName
                ) {
                    body[index] = rewritten
                }
            }
            var locations = function.instructionLocations
            if locations.count != body.count {
                locations = Array(locations.prefix(body.count))
                locations.append(contentsOf: repeatElement(nil, count: body.count - locations.count))
            }
            var updated = function
            updated.replaceBody(body, locations: locations)
            return updated
        }
        module.recordLowering(Self.name)
    }

    private func rewriteEntriesAccess(
        instruction: KIRInstruction,
        sema: SemaModule,
        arena: KIRArena,
        entriesName: InternedString,
        entriesGetName: InternedString
    ) -> KIRInstruction? {
        let propertySymbol: SymbolID
        let result: KIRExprID?
        switch instruction {
        case let .call(symbol?, _, _, callResult, _, _, _, _):
            (propertySymbol, result) = (symbol, callResult)
        case let .constValue(constResult, .symbolRef(symbol)):
            (propertySymbol, result) = (symbol, constResult)
        case let .loadGlobal(loadResult, symbol):
            (propertySymbol, result) = (symbol, loadResult)
        default:
            return nil
        }

        guard let property = sema.symbols.symbol(propertySymbol),
              LeanParser.isEnumEntriesRewriteEligible(
                  isProperty: property.kind == .property,
                  hasEntriesName: property.name == entriesName,
                  isSynthetic: property.flags.contains(.synthetic)
              ),
              let getter = entriesGetFunctionSymbol(
                  forPropertySymbol: propertySymbol,
                  sema: sema,
                  entriesGetName: entriesGetName
              )
        else {
            return nil
        }

        let targetResult = normalizePropertyResult(result, propertySymbol: propertySymbol, arena: arena)
            ?? arena.appendTemporary(type: sema.types.anyType)
        return .call(symbol: getter, callee: entriesGetName, arguments: [], result: targetResult, canThrow: false)
    }

    private func entriesGetFunctionSymbol(
        forPropertySymbol propertySymbol: SymbolID,
        sema: SemaModule,
        entriesGetName: InternedString
    ) -> SymbolID? {
        guard let enumClassSymbol = sema.symbols.nearestEnumClassAncestor(of: propertySymbol),
              let classSym = sema.symbols.symbol(enumClassSymbol)
        else {
            return nil
        }
        let getterFQName = classSym.fqName + [entriesGetName]
        let companionFQName = sema.symbols.companionObjectSymbol(for: enumClassSymbol)
            .flatMap { sema.symbols.symbol($0)?.fqName }
        return sema.symbols.lookupAll(fqName: getterFQName).first(where: { id in
            sema.symbols.symbol(id).map { $0.kind == .function } ?? false
        }) ?? companionFQName.flatMap { fq in
            sema.symbols.lookupAll(fqName: fq + [entriesGetName]).first(where: { id in
                sema.symbols.symbol(id).map { $0.kind == .function } ?? false
            })
        }
    }

    private func normalizePropertyResult(
        _ result: KIRExprID?,
        propertySymbol: SymbolID,
        arena: KIRArena
    ) -> KIRExprID? {
        guard let result,
              case let .symbolRef(referencedSymbol) = arena.expr(result),
              referencedSymbol == propertySymbol
        else {
            return result
        }
        arena.replaceExpr(result, with: .temporary(result.rawValue))
        return result
    }
}

extension SymbolTable {
    func nearestEnumClassAncestor(of symbol: SymbolID) -> SymbolID? {
        var current: SymbolID? = symbol
        while let candidate = current {
            guard let info = self.symbol(candidate) else { return nil }
            if info.kind == .enumClass {
                return candidate
            }
            current = parentSymbol(for: candidate)
        }
        return nil
    }
}
