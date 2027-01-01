extension MetadataEncoder {
    /// Certify only source functions whose AST body and emitted KIR agree.
    /// Linkage alone can identify a native bridge or alias, not ownership.
    package static func callableBodyOrigins(
        ast: ASTModule?,
        sema: SemaModule,
        emittedFunctions: Set<SymbolID>,
        includeSyntheticStubs: Bool = true
    ) -> [SymbolID: KotlinCallableBodyOrigin] {
        var origins: [SymbolID: KotlinCallableBodyOrigin] = [:]
        if includeSyntheticStubs {
            for symbol in sema.symbols.allSymbols()
            where symbol.kind == .function && !symbol.flags.contains(.importedLibrary) {
                if symbol.flags.contains(.synthetic) {
                    origins[symbol.id] = .noSourceBody
                }
            }
        }
        guard let ast else { return origins }
        for (declID, id) in sema.bindings.declSymbols {
            guard case let .funDecl(function) = ast.arena.decl(declID),
                  let symbol = sema.symbols.symbol(id),
                  symbol.kind == .function,
                  !symbol.flags.contains(.synthetic),
                  !symbol.flags.contains(.importedLibrary)
            else { continue }
            if function.body == .unit
                || function.modifiers.contains(.external)
                || symbol.flags.contains(.abstractType) {
                origins[id] = .noSourceBody
            } else if emittedFunctions.contains(id) {
                origins[id] = .compiledSource
            }
        }
        return origins
    }
}

extension SymbolTable {
    func markImportedKotlinCallableBodyOrigin(_ origin: KotlinCallableBodyOrigin, for symbol: SymbolID) {
        // Definition binding is first-owner-wins. Do not let a later shadowed
        // record replace evidence or make the semantic flags contradictory.
        guard origin != .unknown,
              let flags = self.symbol(symbol)?.flags,
              flags.contains(.importedLibrary),
              flags.intersection([.importedCompiledKotlinBody, .importedWithoutKotlinBody]).isEmpty
        else { return }
        switch origin {
        case .compiledSource: insertFlags(.importedCompiledKotlinBody, for: symbol)
        case .noSourceBody: insertFlags(.importedWithoutKotlinBody, for: symbol)
        case .unknown: break
        }
    }

    /// Signature materialization is already required before callable
    /// applicability can be inspected. A legacy/index-only record is unknown.
    func importedKotlinCallableBodyOrigin(for symbol: SymbolID) -> KotlinCallableBodyOrigin {
        guard functionSignature(for: symbol) != nil,
              let flags = self.symbol(symbol)?.flags,
              flags.contains(.importedLibrary)
        else { return .unknown }
        switch flags.intersection([.importedCompiledKotlinBody, .importedWithoutKotlinBody]) {
        case .importedCompiledKotlinBody: return .compiledSource
        case .importedWithoutKotlinBody: return .noSourceBody
        default: return .unknown
        }
    }
}
