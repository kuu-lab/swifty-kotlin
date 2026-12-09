import CompilerCore

enum InlineMetadataDependencies {
    static func collect(module: KIRModule, sema: SemaModule) -> Set<SymbolID> {
        var roots: [SymbolID] = []
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration, function.isInline else { continue }
            let body = module.inlineBodiesBeforeFinallyLowering[function.symbol]
                ?? module.inlineBodiesBeforeCoroutineLowering[function.symbol]
                ?? function.body
            for instruction in body {
                switch instruction {
                case let .call(symbol?, _, _, _, _, _, _, _),
                     let .virtualCall(symbol?, _, _, _, _, _, _, _),
                     let .loadGlobal(_, symbol), let .storeGlobal(_, symbol),
                     let .constValue(_, .symbolRef(symbol)):
                    roots.append(symbol)
                default:
                    break
                }
            }
        }

        return collectInlineMetadataDependenciesWithLean(roots: roots) { node in
            switch node {
            case let .symbol(symbol):
                symbolDependencies(symbol, sema: sema)
            case let .type(type):
                typeDependencies(type, sema: sema)
            }
        }
    }

    private static func symbolDependencies(_ symbol: SymbolID, sema: SemaModule) -> [InlineMetadataDependencyNode] {
        guard sema.symbols.symbol(symbol) != nil else { return [] }
        var dependencies: [InlineMetadataDependencyNode] = []
        if let parent = sema.symbols.parentSymbol(for: symbol) {
            dependencies.append(.symbol(parent))
        }
        if let signature = sema.symbols.functionSignature(for: symbol) {
            dependencies += signature.parameterTypes.map(InlineMetadataDependencyNode.type)
            dependencies.append(.type(signature.returnType))
            dependencies += signature.contextReceiverTypes.map(InlineMetadataDependencyNode.type)
            dependencies += signature.typeParameterUpperBoundsList.joined().map(InlineMetadataDependencyNode.type)
            if let receiver = signature.receiverType { dependencies.append(.type(receiver)) }
            dependencies += signature.typeParameterSymbols.map(InlineMetadataDependencyNode.symbol)
        }
        if let type = sema.symbols.propertyType(for: symbol) { dependencies.append(.type(type)) }
        if let type = sema.symbols.valueClassUnderlyingType(for: symbol) { dependencies.append(.type(type)) }
        for parent in sema.symbols.directSupertypes(for: symbol) {
            dependencies.append(.symbol(parent))
            dependencies += argumentDependencies(sema.types.nominalSupertypeTypeArgs(for: symbol, supertype: parent))
        }
        for parameter in sema.types.nominalTypeParameterSymbols(for: symbol) {
            dependencies.append(.symbol(parameter))
            dependencies += sema.symbols.typeParameterUpperBounds(for: parameter).map(InlineMetadataDependencyNode.type)
        }
        return dependencies
    }

    private static func typeDependencies(_ type: TypeID, sema: SemaModule) -> [InlineMetadataDependencyNode] {
        switch sema.types.kind(of: type) {
        case let .classType(nominal):
            [.symbol(nominal.classSymbol)] + argumentDependencies(nominal.args)
        case let .typeParam(parameter):
            [.symbol(parameter.symbol)] + sema.symbols.typeParameterUpperBounds(for: parameter.symbol)
                .map(InlineMetadataDependencyNode.type)
        case let .functionType(function):
            (function.params + function.contextReceivers + function.throws + [function.returnType]
                + [function.receiver].compactMap { $0 }).map(InlineMetadataDependencyNode.type)
        case let .intersection(parts):
            parts.map(InlineMetadataDependencyNode.type)
        case let .kClassType(kClass):
            [.type(kClass.argument)]
        default:
            []
        }
    }

    private static func argumentDependencies(_ arguments: [TypeArg]) -> [InlineMetadataDependencyNode] {
        arguments.compactMap { argument in
            switch argument {
            case let .invariant(type), let .in(type), let .out(type): .type(type)
            case .star: nil
            }
        }
    }
}
