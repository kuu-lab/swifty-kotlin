@testable import CompilerCore
import Testing

@Suite
struct TypeArgumentSubstitutionLeanTests {
    @Test
    func threeParameterChainsMatchRecursiveProjectionSelection() throws {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let first = SymbolID(rawValue: 1)
        let second = SymbolID(rawValue: 2)
        let third = SymbolID(rawValue: 3)
        let parameterTypes = [first, second, third].map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let arguments: [TypeArg] = (parameterTypes + [types.stringType]).flatMap {
            [.invariant($0), .in($0), .out($0)]
        } + [.star]
        let replacements: [TypeArg?] = [nil] + arguments.map(Optional.some)

        for firstReplacement in replacements {
            for secondReplacement in replacements {
                for thirdReplacement in replacements {
                    var substitutions: [SymbolID: TypeArg] = [:]
                    substitutions[first] = firstReplacement
                    substitutions[second] = secondReplacement
                    substitutions[third] = thirdReplacement
                    for argument in arguments {
                        let expected = recursiveResolve(argument, substitutions: substitutions, types: types)
                        let actual = validator.resolve(argument, substitutions: substitutions)
                        try #require(actual == expected, "\(argument), \(substitutions)")
                    }
                }
            }
        }
    }

    @Test
    func revisitPreservesTheExactTypeAtTheStoppingPoint() {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let symbol = SymbolID(rawValue: 1)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let nullable = types.make(.typeParam(TypeParamType(symbol: symbol, nullability: .nullable)))

        #expect(validator.resolve(.invariant(parameter), substitutions: [symbol: .out(nullable)]) == .out(nullable))
        #expect(validator.resolve(.in(parameter), substitutions: [symbol: .out(nullable)]) == .in(nullable))
    }

    @Test
    func substitutionStopsAtANominalTypeWithoutVisitingItsArguments() {
        let types = TypeSystem()
        let validator = TypeArgumentBoundsValidator(symbols: SymbolTable(), types: types, diagnostics: DiagnosticEngine())
        let outer = SymbolID(rawValue: 1)
        let nested = SymbolID(rawValue: 2)
        let parameter = types.make(.typeParam(TypeParamType(symbol: outer)))
        let nestedParameter = types.make(.typeParam(TypeParamType(symbol: nested)))
        let nominal = types.make(.classType(ClassType(
            classSymbol: SymbolID(rawValue: 3),
            args: [.invariant(nestedParameter)]
        )))

        let substitutions: [SymbolID: TypeArg] = [outer: .invariant(nominal), nested: .star]
        #expect(validator.resolve(.out(parameter), substitutions: substitutions) == .out(nominal))
    }

    private func recursiveResolve(
        _ argument: TypeArg,
        substitutions: [SymbolID: TypeArg],
        types: TypeSystem,
        seen: Set<SymbolID> = []
    ) -> TypeArg {
        let inner: TypeID
        switch argument {
        case let .invariant(type), let .in(type), let .out(type): inner = type
        case .star: return .star
        }
        guard case let .typeParam(parameter) = types.kind(of: inner),
              !seen.contains(parameter.symbol),
              let replacement = substitutions[parameter.symbol]
        else { return argument }

        let resolved = recursiveResolve(replacement, substitutions: substitutions, types: types, seen: seen.union([parameter.symbol]))
        switch (argument, resolved) {
        case (_, .star): return .star
        case (.invariant, _): return resolved
        case (.in, let .invariant(type)), (.in, let .in(type)), (.in, let .out(type)): return .in(type)
        case (.out, let .invariant(type)), (.out, let .in(type)), (.out, let .out(type)): return .out(type)
        case (.star, _): return .star
        }
    }
}
