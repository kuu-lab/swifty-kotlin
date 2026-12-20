final class TypeProjectionValidator {
    let symbols: SymbolTable
    let types: TypeSystem
    let interner: StringInterner?
    let diagnostics: DiagnosticEngine?
    let range: SourceRange?

    private struct Substitution: Hashable {
        let symbol: SymbolID
        let argument: TypeArg
    }

    private struct AliasUse: Hashable {
        let symbol: SymbolID
        let arguments: [TypeArg]
        let substitutions: [Substitution]
    }

    private struct TypeUse: Hashable {
        let type: TypeID
        let substitutions: [Substitution]
    }

    private var visitedAliases: [AliasUse: Int] = [:]
    private var visitedTypes: [TypeUse: Int] = [:]

    init(symbols: SymbolTable, types: TypeSystem, interner: StringInterner?, diagnostics: DiagnosticEngine?, range: SourceRange?) {
        self.symbols = symbols
        self.types = types
        self.interner = interner
        self.diagnostics = diagnostics
        self.range = range
    }

    func validate(arguments: [TypeArg], of symbol: SymbolID) {
        visitedAliases.removeAll(keepingCapacity: true)
        visitedTypes.removeAll(keepingCapacity: true)
        guard diagnostics != nil else { return }
        visitNominal(symbol, arguments: arguments, substitutions: [:], depth: 0)
    }

    func validate(type: TypeID) {
        visitedAliases.removeAll(keepingCapacity: true)
        visitedTypes.removeAll(keepingCapacity: true)
        guard diagnostics != nil else { return }
        visit(type, substitutions: [:], depth: 0)
    }

    private func visitNominal(
        _ symbol: SymbolID, arguments: [TypeArg],
        substitutions: [SymbolID: TypeArg], depth: Int
    ) {
        guard depth < DataFlowSemaPhase.maxStructuralRecursionDepth else { return }
        if symbols.symbol(symbol)?.kind == .typeAlias {
            guard let underlying = symbols.typeAliasUnderlyingType(for: symbol) else { return }
            let parameters = symbols.typeAliasTypeParameters(for: symbol)
            guard parameters.count == arguments.count else { return }
            let replacements = arguments.map { resolve($0, substitutions: substitutions) }
            let use = AliasUse(
                symbol: symbol, arguments: replacements,
                substitutions: substitutionKey(substitutions)
            )
            if let previousDepth = visitedAliases[use], previousDepth <= depth { return }
            visitedAliases[use] = depth
            var nested = substitutions
            for (parameter, replacement) in zip(parameters, replacements) {
                nested[parameter] = replacement
            }
            visit(underlying, substitutions: nested, depth: depth + 1)
            return
        }
        let ownVariances = types.nominalTypeParameterVariances(for: symbol)
        let ownArity = max(types.nominalTypeParameterSymbols(for: symbol).count, ownVariances.count)
        let variances = arguments.count <= ownArity ? ownVariances
            : types.allTypeParameterVariances(for: symbol, fallbackArity: ownArity)
        let owner = interner.flatMap { strings in
            symbols.symbol(symbol).map { strings.resolve($0.name) }
        } ?? "type"
        for (index, argument) in arguments.enumerated() {
            check(argument, formal: index < variances.count ? variances[index] : .invariant,
                  owner: owner, substitutions: substitutions, depth: depth + 1)
        }
    }

    private func visit(_ type: TypeID, substitutions: [SymbolID: TypeArg], depth: Int) {
        guard depth < DataFlowSemaPhase.maxStructuralRecursionDepth else { return }
        let use = TypeUse(type: type, substitutions: substitutionKey(substitutions))
        if let previousDepth = visitedTypes[use], previousDepth <= depth { return }
        visitedTypes[use] = depth
        switch types.kind(of: type) {
        case let .classType(nominal):
            visitNominal(nominal.classSymbol, arguments: types.allTypeArguments(for: nominal),
                         substitutions: substitutions, depth: depth)
        case let .functionType(function):
            for input in function.contextReceivers + (function.receiver.map { [$0] } ?? []) + function.params {
                check(.invariant(input), formal: .in, owner: "function type",
                      substitutions: substitutions, depth: depth + 1)
            }
            check(.invariant(function.returnType), formal: .out, owner: "function type",
                  substitutions: substitutions, depth: depth + 1)
        case let .kClassType(type):
            let variance = types.kClassInterfaceSymbol
                .flatMap { types.nominalTypeParameterVariances(for: $0).first } ?? .invariant
            check(.invariant(type.argument), formal: variance, owner: "KClass",
                  substitutions: substitutions, depth: depth + 1)
        case let .intersection(parts):
            for part in parts { visit(part, substitutions: substitutions, depth: depth + 1) }
        default:
            break
        }
    }

    private func substitutionKey(_ substitutions: [SymbolID: TypeArg]) -> [Substitution] {
        substitutions.map { Substitution(symbol: $0.key, argument: $0.value) }
            .sorted { $0.symbol.rawValue < $1.symbol.rawValue }
    }

    private func check(
        _ argument: TypeArg, formal: TypeVariance, owner: String,
        substitutions: [SymbolID: TypeArg], depth: Int
    ) {
        let effective = resolve(argument, substitutions: substitutions)
        if case .invalid = types.composedProjection(declarationVariance: formal, useSite: effective) {
            report("Projection conflicts with the declaration-site variance of '\(owner)'.")
        }
        if let inner = effective.projectionComponents.type {
            visit(inner, substitutions: substitutions, depth: depth)
        }
    }

    private func resolve(_ argument: TypeArg, substitutions: [SymbolID: TypeArg]) -> TypeArg {
        guard !substitutions.isEmpty else { return argument }
        let (initialTag, initialType) = argument.projectionComponents
        guard let parameter = substitutedParameter(for: initialType),
              let replacement = substitutions[parameter]
        else { return argument }

        var arguments = [argument, replacement]
        var steps = [initialTag.substitutionStep(next: 1)]
        var indices = [parameter: 1]
        var index = 1
        while index < arguments.count {
            let (tag, type) = arguments[index].projectionComponents
            let next: Int
            if let parameter = substitutedParameter(for: type),
               let replacement = substitutions[parameter]
            {
                if let knownIndex = indices[parameter] {
                    next = knownIndex
                } else {
                    next = arguments.count
                    indices[parameter] = next
                    arguments.append(replacement)
                }
            } else {
                next = 0
            }
            steps.append(tag.substitutionStep(next: next))
            index += 1
        }

        let result = requireLeanResult(LeanParser.runScan(ProjectionSubstitutionInput(steps: steps)))
        for _ in 0 ..< result.conflicts {
            report("Conflicting projections in typealias expansion.")
        }
        let tag: TypeProjectionTag = switch result.projection {
        case .invariant: .invariant
        case .out: .out
        case .in: .in
        case .star: .star
        }
        return tag.applying(to: arguments[Int(result.terminal)].projectionComponents.type)
    }

    private func substitutedParameter(for type: TypeID?) -> SymbolID? {
        guard let type, case let .typeParam(parameter) = types.kind(of: type)
        else { return nil }
        return parameter.symbol
    }

    private func report(_ message: String) {
        diagnostics?.error("KSWIFTK-SEMA-PROJECTION-CONFLICT", message, range: range)
    }
}
