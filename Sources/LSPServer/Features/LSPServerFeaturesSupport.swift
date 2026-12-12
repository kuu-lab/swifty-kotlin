import CompilerCore

public enum DefinitionFeature {
    public static func definition(
        for analysis: Analyzer.Analysis,
        line: Int,
        character: Int
    ) -> LSPLocation? {
        guard
            let fileID = analysis.fileID,
            let ast = analysis.context.ast,
            let sema = analysis.context.sema
        else {
            return nil
        }
        let sourceManager = analysis.context.sourceManager
        guard let offset = sourceManager.offset(ofLine: line, utf16Character: character, in: fileID) else {
            return nil
        }
        let resolver = PositionResolver(ast: ast, fileID: fileID)
        guard let exprID = resolver.innermostExpr(at: offset) else {
            return nil
        }
        guard
            let symbolID = SymbolResolution.symbol(for: exprID, sema: sema),
            let symbol = sema.symbols.symbol(symbolID),
            let declSite = symbol.declSite
        else {
            return nil
        }
        return LSPConvert.location(declSite, sourceManager)
    }
}

public enum DiagnosticsFeature {
    public static func lspDiagnostics(for analysis: Analyzer.Analysis) -> [LSPDiagnostic] {
        let sourceManager = analysis.context.sourceManager
        var result: [LSPDiagnostic] = []

        for diagnostic in analysis.diagnostics {
            let lspRange: LSPRange
            if let range = diagnostic.primaryRange {
                if let fileID = analysis.fileID, range.start.file != fileID {
                    continue
                }
                lspRange = LSPConvert.range(range, sourceManager)
            } else {
                let origin = LSPPosition(line: 0, character: 0)
                lspRange = LSPRange(start: origin, end: origin)
            }

            result.append(LSPConvert.diagnostic(diagnostic, range: lspRange))
        }

        return result
    }
}

public enum HoverFeature {
    public static func hover(for analysis: Analyzer.Analysis, line: Int, character: Int) -> Hover? {
        guard
            let fileID = analysis.fileID,
            let ast = analysis.context.ast,
            let sema = analysis.context.sema
        else {
            return nil
        }
        let sourceManager = analysis.context.sourceManager
        guard let offset = sourceManager.offset(ofLine: line, utf16Character: character, in: fileID) else {
            return nil
        }
        let resolver = PositionResolver(ast: ast, fileID: fileID)
        guard let exprID = resolver.innermostExpr(at: offset) else {
            return nil
        }

        let interner = analysis.context.interner
        let typeString = sema.bindings.exprType(for: exprID).map {
            sema.types.displayName(of: $0, symbols: sema.symbols, interner: interner)
        }

        var symbolName: String?
        var symbolKindLabel: String?
        if let symbolID = SymbolResolution.symbol(for: exprID, sema: sema),
           let symbol = sema.symbols.symbol(symbolID)
        {
            let resolved = interner.resolve(symbol.name)
            if !resolved.isEmpty {
                symbolName = resolved
                symbolKindLabel = SymbolResolution.label(for: symbol.kind)
            }
        }

        guard let markdown = renderMarkdown(
            symbolName: symbolName,
            kindLabel: symbolKindLabel,
            typeString: typeString
        ) else {
            return nil
        }

        let range = ast.arena.exprRange(exprID).map { LSPConvert.range($0, sourceManager) }
        return Hover(contents: MarkupContent(kind: "markdown", value: markdown), range: range)
    }

    private static func renderMarkdown(
        symbolName: String?,
        kindLabel: String?,
        typeString: String?
    ) -> String? {
        var signature: String?
        if let name = symbolName {
            if let type = typeString {
                signature = "\(name): \(type)"
            } else {
                signature = name
            }
        } else if let type = typeString {
            signature = type
        }

        guard let signature else { return nil }

        var value = "```kotlin\n\(signature)\n```"
        if let kindLabel {
            value += "\n\n\(kindLabel)"
        }
        return value
    }
}

enum SymbolResolution {
    static func symbol(for expr: ExprID, sema: SemaModule) -> SymbolID? {
        let bindings = sema.bindings
        return LeanLSPReferenceSymbol.select(
            identifier: bindings.identifierSymbol(for: expr),
            call: bindings.callBinding(for: expr)?.chosenCallee,
            callableTarget: bindings.callableTarget(for: expr)?.referenceSymbol,
            callableValue: bindings.callableValueCallBinding(for: expr)?.target?.referenceSymbol
        )
    }

    static func label(for kind: SymbolKind) -> String {
        switch kind {
        case .package: "package"
        case .class: "class"
        case .interface: "interface"
        case .object: "object"
        case .enumClass: "enum class"
        case .annotationClass: "annotation class"
        case .typeAlias: "typealias"
        case .function: "function"
        case .constructor: "constructor"
        case .property: "property"
        case .field: "field"
        case .backingField: "backing field"
        case .typeParameter: "type parameter"
        case .valueParameter: "parameter"
        case .local: "local"
        case .label: "label"
        }
    }
}

private extension CallableTarget {
    var referenceSymbol: SymbolID {
        switch self {
        case let .symbol(symbol), let .localValue(symbol):
            return symbol
        }
    }
}
