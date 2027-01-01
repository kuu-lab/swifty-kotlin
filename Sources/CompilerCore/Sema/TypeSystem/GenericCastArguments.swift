extension TypeSystem {
    func hasKnownCastArguments(from sourceType: TypeID, to target: ClassType) -> Bool {
        guard target.args.contains(where: { $0 != .star }) || target.enclosingTypeArgs.contains(where: { $0 != .star })
        else { return true }
        let source = makeNonNullable(sourceType)
        guard source != nothingType else { return false }
        if isSubtype(source, makeNonNullable(make(.classType(target)))) { return true }
        guard case let .classType(sourceClass) = kind(of: source) else { return false }

        let parameters = allTypeParameterSymbols(for: target.classSymbol)
        let arguments = allTypeArguments(for: target)
        guard parameters.count == arguments.count else { return false }
        let symbolic = classType(for: target.classSymbol, arguments: parameters.map {
            .invariant(make(.typeParam(TypeParamType(symbol: $0))))
        })
        let sourceArguments = allTypeArguments(for: sourceClass)
        guard let pattern = liftedNominalSupertypeArgs(from: symbolic, to: sourceClass.classSymbol),
              pattern.count == sourceArguments.count else { return false }

        var known: [SymbolID: TypeID] = [:]
        var pending = Array(zip(pattern, sourceArguments))
        while let (template, actual) = pending.popLast() {
            guard case let .invariant(templateType) = template,
                  case let .invariant(actualType) = actual else { continue }
            switch kind(of: templateType) {
            case let .typeParam(parameter) where parameter.nullability == .nonNull:
                if let previous = known[parameter.symbol], previous != actualType { return false }
                known[parameter.symbol] = actualType
            case let .classType(nested):
                guard case let .classType(concrete) = kind(of: actualType),
                      concrete.classSymbol == nested.classSymbol,
                      concrete.nullability == nested.nullability,
                      concrete.args.count == nested.args.count,
                      concrete.enclosingTypeArgs.count == nested.enclosingTypeArgs.count else { continue }
                pending.append(contentsOf: zip(nested.args, concrete.args))
                pending.append(contentsOf: zip(nested.enclosingTypeArgs, concrete.enclosingTypeArgs))
            default:
                continue
            }
        }
        return zip(parameters, arguments).allSatisfy { parameter, argument in
            argument == .star || argument.projectionComponents.type == known[parameter]
        }
    }
}
