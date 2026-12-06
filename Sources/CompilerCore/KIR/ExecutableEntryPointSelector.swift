public enum ExecutableEntryPointSelector {
    public static func firstFileLevelSymbol(
        ast: ASTModule,
        bindings: BindingTable,
        arena: KIRArena,
        interner: StringInterner,
        symbols: SymbolTable?,
        entryPointFQName: String?
    ) -> SymbolID? {
        selectWithLean(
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
    ) -> SymbolID? {
        let explicitBytes = Array((entryPointFQName ?? "").utf8)
        guard explicitBytes.count < 65536 else {
            preconditionFailure("Entry-point name is too large for the Lean encoding")
        }
        var bytes: [UInt8] = [
            UInt8(explicitBytes.count & 0xff),
            UInt8((explicitBytes.count >> 8) & 0xff),
        ]
        bytes.append(contentsOf: explicitBytes)
        var candidateSymbols: [SymbolID?] = []

        func appendLengthPrefixed(_ value: [UInt8]) -> Bool {
            guard value.count < 65536 else {
                preconditionFailure("Entry-point candidate name is too large for the Lean encoding")
            }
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
                _ = appendLengthPrefixed(nameBytes)
                _ = appendLengthPrefixed(fqNameBytes)
                candidateSymbols.append(symbol)
            }
        }

        let decision = requireLeanResult(LeanParser.entryPointSelection(
            bytes: bytes,
            hasExplicit: entryPointFQName != nil,
            candidateCount: candidateSymbols.count
        ))
        guard let index = decision else { return nil }
        guard candidateSymbols.indices.contains(index), let symbol = candidateSymbols[index] else {
            preconditionFailure("Lean entry-point selection returned an invalid candidate")
        }
        return symbol
    }

}
