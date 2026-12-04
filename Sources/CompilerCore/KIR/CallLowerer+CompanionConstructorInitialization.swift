extension CallLowerer {
    struct CompanionConstructorGuard {
        let companion: SymbolID
        let afterArguments: Bool
    }

    func companionConstructorGuard(
        exprID: ExprID,
        args: [CallArgument],
        sema: SemaModule,
        interner: StringInterner
    ) -> CompanionConstructorGuard? {
        guard let callBinding = sema.bindings.callBinding(for: exprID),
              sema.symbols.symbol(callBinding.chosenCallee)?.kind == .constructor,
              let owner = sema.symbols.parentSymbol(for: callBinding.chosenCallee)
        else {
            return nil
        }

        let explicitCompanion = sema.symbols.companionObjectSymbol(for: owner) ?? .invalid
        let blockCompanion = sema.symbols.companionBlockObjectSymbol(for: owner, interner: interner) ?? .invalid
        let inlineArguments: [UInt64] = args.map { argument in
            guard let binding = sema.bindings.callBinding(for: argument.expr),
                  let function = sema.symbols.symbol(binding.chosenCallee)
            else {
                return 0
            }
            return function.flags.contains(.inlineFunction) ? 1 : 0
        }

        guard let result = LeanParser.runScan(CompanionConstructorInitializationInput(
            inlineArguments: inlineArguments,
            explicitCompanion: UInt32(bitPattern: explicitCompanion.rawValue),
            blockCompanion: UInt32(bitPattern: blockCompanion.rawValue)
        )) else {
            preconditionFailure("Lean companion constructor initialization planner is unavailable")
        }
        let companion = SymbolID(rawValue: Int32(bitPattern: result.companion))
        guard companion != .invalid else { return nil }
        return CompanionConstructorGuard(companion: companion, afterArguments: result.afterArguments)
    }
}
