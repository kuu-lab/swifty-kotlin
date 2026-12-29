// Canonical structural keys shared by the two independent validation walks.
enum TypeArgumentValidationKey {
    struct Substitution: Hashable {
        let symbol: SymbolID
        let argument: TypeArg
    }

    struct AliasUse: Hashable {
        let symbol: SymbolID
        let arguments: [TypeArg]
        let substitutions: [Substitution]
    }

    struct TypeUse: Hashable {
        let type: TypeID
        let substitutions: [Substitution]
    }

    static func substitutionKey(_ substitutions: [SymbolID: TypeArg]) -> [Substitution] {
        substitutions.map { Substitution(symbol: $0.key, argument: $0.value) }
            .sorted { $0.symbol.rawValue < $1.symbol.rawValue }
    }
}

final class TypeArgumentBoundsValidator {
    private let symbols: SymbolTable
    private let types: TypeSystem
    private let diagnostics: DiagnosticEngine
    private var visitedAliases: Set<TypeArgumentValidationKey.AliasUse> = []
    private var visitedTypes: Set<TypeArgumentValidationKey.TypeUse> = []

    init(symbols: SymbolTable, types: TypeSystem, diagnostics: DiagnosticEngine) {
        self.symbols = symbols
        self.types = types
        self.diagnostics = diagnostics
    }

    func validate(
        symbol: SymbolID,
        arguments: [TypeArg],
        range: SourceRange?,
        allowsTypeParameterArguments: Bool = false
    ) {
        visitedAliases.removeAll(keepingCapacity: true)
        visitedTypes.removeAll(keepingCapacity: true)
        let ownParameters = types.nominalTypeParameterSymbols(for: symbol)
        var ownArguments = arguments
        var enclosingArguments: [TypeArg] = []
        if types.enclosingTypeParameterSymbols(for: symbol).count > 0, arguments.count > ownParameters.count {
            enclosingArguments = Array(arguments.prefix(arguments.count - ownParameters.count))
            ownArguments = Array(arguments.suffix(ownParameters.count))
        }
        visitNominal(
            symbol,
            arguments: ownArguments,
            enclosingArguments: enclosingArguments,
            substitutions: [:],
            depth: 0,
            range: range,
            allowsTypeParameterArguments: allowsTypeParameterArguments
        )
    }

    func validate(type: TypeID, range: SourceRange?, allowsTypeParameterArguments: Bool = false) {
        visitedAliases.removeAll(keepingCapacity: true)
        visitedTypes.removeAll(keepingCapacity: true)
        visit(type, substitutions: [:], depth: 0, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
    }

    private func visitNominal(
        _ symbol: SymbolID,
        arguments: [TypeArg],
        enclosingArguments: [TypeArg] = [],
        substitutions: [SymbolID: TypeArg],
        depth: Int,
        range: SourceRange?,
        allowsTypeParameterArguments: Bool
    ) {
        guard depth < DataFlowSemaPhase.maxStructuralRecursionDepth else { return }
        if symbols.symbol(symbol)?.kind == .typeAlias {
            guard let underlying = symbols.typeAliasUnderlyingType(for: symbol) else { return }
            let parameters = symbols.typeAliasTypeParameters(for: symbol)
            guard parameters.count == arguments.count else { return }
            let replacements = arguments.map { resolve($0, substitutions: substitutions) }
            let use = TypeArgumentValidationKey.AliasUse(symbol: symbol, arguments: replacements, substitutions: TypeArgumentValidationKey.substitutionKey(substitutions))
            guard visitedAliases.insert(use).inserted else { return }
            var nested = substitutions
            for (parameter, replacement) in zip(parameters, replacements) {
                nested[parameter] = replacement
            }
            visit(underlying, substitutions: nested, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
            return
        }

        let parameters = types.nominalTypeParameterSymbols(for: symbol)
        let enclosingParameters = types.enclosingTypeParameterSymbols(for: symbol)
        let resolvedArguments = arguments.map { resolve($0, substitutions: substitutions) }
        let resolvedEnclosingArguments = enclosingArguments.map { resolve($0, substitutions: substitutions) }
        var substitution: [TypeVarID: TypeID] = [:]
        var starParameters: Set<SymbolID> = []
        let allParameters = enclosingParameters + parameters
        let typeVarBySymbol = types.makeTypeVarBySymbol(allParameters)
        let parameterArguments = Array(zip(enclosingParameters, resolvedEnclosingArguments))
            + Array(zip(parameters, resolvedArguments))
        for (parameter, argument) in parameterArguments {
            guard let variable = typeVarBySymbol[parameter] else { continue }
            switch argument {
            case let .invariant(type), let .out(type), let .in(type):
                substitution[variable] = type
            case .star:
                substitution[variable] = types.anyType
                starParameters.insert(parameter)
            }
        }

        if symbols.symbol(symbol)?.flags.contains(.synthetic) != true {
            for (parameter, argument) in zip(enclosingParameters, resolvedEnclosingArguments) {
                guard let inner = argument.projectionComponents.type else { continue }
                checkBounds(
                    argumentType: inner,
                    bounds: types.declaredUpperBounds(for: parameter),
                    substitution: substitution,
                    starParameters: starParameters,
                    typeVarBySymbol: typeVarBySymbol,
                    range: range,
                    allowsTypeParameterArguments: allowsTypeParameterArguments
                )
            }
        }

        for (index, argument) in resolvedArguments.enumerated() {
            guard let inner = argument.projectionComponents.type else { continue }
            if index < parameters.count {
                checkBounds(
                    argumentType: inner,
                    bounds: nominalBounds(owner: symbol, parameter: parameters[index], index: index),
                    substitution: substitution,
                    starParameters: starParameters,
                    typeVarBySymbol: typeVarBySymbol,
                    range: range,
                    allowsTypeParameterArguments: allowsTypeParameterArguments
                )
            }
            visit(inner, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
        }
    }

    private func visit(
        _ type: TypeID,
        substitutions: [SymbolID: TypeArg],
        depth: Int,
        range: SourceRange?,
        allowsTypeParameterArguments: Bool
    ) {
        guard depth < DataFlowSemaPhase.maxStructuralRecursionDepth else { return }
        let use = TypeArgumentValidationKey.TypeUse(type: type, substitutions: TypeArgumentValidationKey.substitutionKey(substitutions))
        guard visitedTypes.insert(use).inserted else { return }
        switch types.kind(of: type) {
        case let .classType(classType):
            visitNominal(
                classType.classSymbol,
                arguments: classType.args,
                enclosingArguments: classType.enclosingTypeArgs,
                substitutions: substitutions,
                depth: depth,
                range: range,
                allowsTypeParameterArguments: allowsTypeParameterArguments
            )
            for argument in classType.enclosingTypeArgs {
                if let inner = resolve(argument, substitutions: substitutions).projectionComponents.type {
                    visit(inner, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
                }
            }
        case let .functionType(function):
            for input in function.contextReceivers + (function.receiver.map { [$0] } ?? []) + function.params {
                visit(input, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
            }
            visit(function.returnType, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
        case let .kClassType(kClassType):
            visit(kClassType.argument, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
        case let .intersection(parts):
            for part in parts {
                visit(part, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
        }
        case let .typeParam(typeParam):
            if let capture = typeParam.capture {
                visit(capture.lower, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
                visit(capture.upper, substitutions: substitutions, depth: depth + 1, range: range, allowsTypeParameterArguments: allowsTypeParameterArguments)
            }
        default:
            break
        }
    }

    private func nominalBounds(owner: SymbolID, parameter: SymbolID, index: Int) -> [TypeID] {
        guard let flags = symbols.symbol(owner)?.flags else { return [] }
        if !flags.contains(.synthetic) {
            return types.declaredUpperBounds(for: parameter)
        }
        // Imported declarations share the synthetic flag with bootstrap stubs.
        // A decoded non-null Any bound is complete without resolving external
        // classes or producer-local type parameter IDs. Consult the owner
        // record, not the shared synthetic parameter's bounds.
        guard flags.contains(.importedLibrary),
              let bounds = types.nominalTypeParameterUpperBounds(for: owner),
              bounds.indices.contains(index)
        else { return [] }
        return bounds[index].filter { $0 == types.anyType }
    }

    private func checkBounds(
        argumentType: TypeID,
        bounds: [TypeID],
        substitution: [TypeVarID: TypeID],
        starParameters: Set<SymbolID>,
        typeVarBySymbol: [SymbolID: TypeVarID],
        range: SourceRange?,
        allowsTypeParameterArguments: Bool
    ) {
        guard !bounds.isEmpty else { return }
        if case .error = types.kind(of: argumentType) { return }
        if allowsTypeParameterArguments, types.typeContainsAnyTypeParam(argumentType) { return }
        for bound in bounds {
            let substitutedBound = types.substituteTypeParameters(
                in: projectingStarArguments(of: bound, starParameters: starParameters),
                substitution: substitution,
                typeVarBySymbol: typeVarBySymbol
            )
            let satisfiesBound: Bool
            if substitutedBound == types.anyType,
               case let .typeParam(argument) = types.kind(of: argumentType),
               argument.capture == nil
            {
                // Written T (without ?) still permits null unless its own bounds
                // rule it out. Ordinary subtyping also uses the written modifier.
                satisfiesBound = !types.canHoldNull(argumentType)
            } else {
                satisfiesBound = types.isSubtype(argumentType, substitutedBound)
            }
            if !satisfiesBound {
                diagnostics.error(
                    "KSWIFTK-SEMA-BOUND",
                    "Type argument does not satisfy upper bound constraint.",
                    range: range
                )
            }
        }
    }

    // A sibling argument written as `*` leaves its parameter unknown, so a
    // bound such as `E : Ext<C>` only demands `Ext<*>` from `E`; pinning `C`
    // to `Any` would make the invariant bound `Ext<Any>` reject `Ext<*>`.
    private func projectingStarArguments(of bound: TypeID, starParameters: Set<SymbolID>) -> TypeID {
        guard !starParameters.isEmpty, case let .classType(classType) = types.kind(of: bound) else { return bound }
        let args = classType.args.map { argument -> TypeArg in
            guard let inner = argument.projectionComponents.type,
                  case let .typeParam(parameter) = types.kind(of: inner),
                  starParameters.contains(parameter.symbol)
            else { return argument }
            return .star
        }
        guard args != classType.args else { return bound }
        return types.make(.classType(ClassType(
            classSymbol: classType.classSymbol,
            args: args,
            enclosingTypeArgs: classType.enclosingTypeArgs,
            nullability: classType.nullability
        )))
    }

    func resolve(_ argument: TypeArg, substitutions: [SymbolID: TypeArg]) -> TypeArg {
        guard !substitutions.isEmpty else { return argument }
        var (variance, terminal) = split(argument)
        var seen: Set<SymbolID> = []
        var chain: [UInt8] = []
        while let projection = variance, let inner = terminal,
              case let .typeParam(parameter) = types.kind(of: inner),
              let replacement = substitutions[parameter.symbol],
              seen.insert(parameter.symbol).inserted
        {
            chain.append(LeanParser.TypeArgumentProjection(projection).rawValue)
            (variance, terminal) = split(replacement)
        }

        guard !chain.isEmpty else { return argument }
        chain.append(LeanParser.TypeArgumentProjection(variance).rawValue)
        switch (LeanParser.typeArgumentSubstitutionProjection(chain), terminal) {
        case (.star, nil): return .star
        case let (.invariant, type?): return .invariant(type)
        case let (.in, type?): return .in(type)
        case let (.out, type?): return .out(type)
        default: preconditionFailure("Lean returned a type argument projection incompatible with its terminal type")
        }
    }

    private func split(_ argument: TypeArg) -> (TypeVariance?, TypeID?) {
        switch argument {
        case let .invariant(type): (.invariant, type)
        case let .in(type): (.in, type)
        case let .out(type): (.out, type)
        case .star: (nil, nil)
        }
    }

}
