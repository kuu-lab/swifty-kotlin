import CompilerCore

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
