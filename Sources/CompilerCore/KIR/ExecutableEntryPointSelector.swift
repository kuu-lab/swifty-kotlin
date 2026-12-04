public enum ExecutableEntryPointSelector {
    public static func firstFileLevelSymbol(
        ast: ASTModule,
        bindings: BindingTable,
        arena: KIRArena,
        interner: StringInterner,
        symbols: SymbolTable?,
        entryPointFQName: String?
    ) -> SymbolID? {
        if let selected = selectWithLean(
            ast: ast,
            bindings: bindings,
            arena: arena,
            interner: interner,
            symbols: symbols,
            entryPointFQName: entryPointFQName
        ) {
            return selected
        }
        return selectLegacy(
            ast: ast,
            bindings: bindings,
            arena: arena,
            interner: interner,
            symbols: symbols,
            entryPointFQName: entryPointFQName
        )
    }

    private static func selectWithLean(
        ast: ASTModule,
        bindings: BindingTable,
        arena: KIRArena,
        interner: StringInterner,
        symbols: SymbolTable?,
        entryPointFQName: String?
    ) -> SymbolID?? {
        let explicitBytes = Array((entryPointFQName ?? "").utf8)
        guard explicitBytes.count < 65536 else { return nil }
        var bytes: [UInt8] = [
            UInt8(explicitBytes.count & 0xff),
            UInt8((explicitBytes.count >> 8) & 0xff),
        ]
        bytes.append(contentsOf: explicitBytes)
        var candidateSymbols: [SymbolID?] = []

        func appendLengthPrefixed(_ value: [UInt8]) -> Bool {
            guard value.count < 65536 else { return false }
            bytes.append(UInt8(value.count & 0xff))
            bytes.append(UInt8((value.count >> 8) & 0xff))
            bytes.append(contentsOf: value)
            return true
        }

        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                guard case let .funDecl(funDecl)? = ast.arena.decl(declID) else { continue }
                let symbol = bindings.declSymbols[declID]
                let function = symbol.flatMap { arena.function(for: $0) }
                var flags: UInt8 = 0
                if funDecl.isScriptEntryPoint { flags |= 1 }
                if symbol != nil { flags |= 2 }
                if function != nil { flags |= 4 }
                bytes.append(flags)
                let nameBytes = function.map { Array(interner.resolve($0.name).utf8) } ?? []
                let fqNameBytes = symbol.flatMap {
                    symbols?.symbol($0).map { Array($0.fqName.map(interner.resolve).joined(separator: ".").utf8) }
                } ?? []
                guard appendLengthPrefixed(nameBytes), appendLengthPrefixed(fqNameBytes) else { return nil }
                candidateSymbols.append(symbol)
            }
        }

        guard let decision = LeanParser.entryPointSelection(
            bytes: bytes,
            hasExplicit: entryPointFQName != nil,
            candidateCount: candidateSymbols.count
        ) else { return nil }
        guard let index = decision else { return .some(nil) }
        guard candidateSymbols.indices.contains(index), let symbol = candidateSymbols[index] else { return nil }
        return .some(symbol)
    }

    private static func selectLegacy(
        ast: ASTModule,
        bindings: BindingTable,
        arena: KIRArena,
        interner: StringInterner,
        symbols: SymbolTable?,
        entryPointFQName: String?
    ) -> SymbolID? {
        let mainName = interner.intern("main")
        if entryPointFQName == nil {
            // A file with top-level statements runs its synthesized script
            // body as the entry point (matching `kotlinc -script`), so prefer
            // it over a user-declared `fun main` in the same file.
            for file in ast.sortedFiles {
                for declID in file.topLevelDecls {
                    guard case let .funDecl(funDecl)? = ast.arena.decl(declID),
                          funDecl.isScriptEntryPoint,
                          let symbol = bindings.declSymbols[declID],
                          arena.function(for: symbol) != nil else { continue }
                    return symbol
                }
            }
        }
        for file in ast.sortedFiles {
            for declID in file.topLevelDecls {
                guard case .funDecl? = ast.arena.decl(declID),
                      let symbol = bindings.declSymbols[declID],
                      let function = arena.function(for: symbol) else { continue }
                let matches: Bool
                if let entryPointFQName {
                    matches = symbols?.symbol(symbol)?.fqName.map(interner.resolve).joined(separator: ".") == entryPointFQName
                } else {
                    matches = function.name == mainName || interner.resolve(function.name) == "main"
                }
                if matches { return symbol }
            }
        }
        return nil
    }
}
