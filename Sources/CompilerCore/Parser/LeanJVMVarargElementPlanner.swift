package enum LeanJVMVarargElementPlanner {
    package struct Facts {
        let hasBinding: Bool
        let hasSignature: Bool
        let varargIndexInBounds: Bool
        let isVararg: Bool
        let parameterTypeInBounds: Bool

        package init(hasBinding: Bool, hasSignature: Bool, varargIndexInBounds: Bool, isVararg: Bool, parameterTypeInBounds: Bool) {
            self.hasBinding = hasBinding
            self.hasSignature = hasSignature
            self.varargIndexInBounds = varargIndexInBounds
            self.isVararg = isVararg
            self.parameterTypeInBounds = parameterTypeInBounds
        }
    }

    package enum SubstitutionState {
        case unknown, unchanged, changed

        fileprivate var wireState: LeanBindings.JVMVarargElement.SubstitutionState {
            switch self {
            case .unknown: .unknown
            case .unchanged: .unchanged
            case .changed: .changed
            }
        }
    }

    package enum Action: Equatable {
        case erased, specialized, needsSubstitution
    }

    private static let binding: JVMVarargElementSelectionScalar? = JVMVarargElementSelectionScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func action(_ facts: Facts, substitutionState: SubstitutionState) -> Action? {
        let input = JVMVarargElementSelectionInput(
            hasBinding: facts.hasBinding,
            hasSignature: facts.hasSignature,
            varargIndexInBounds: facts.varargIndexInBounds,
            isVararg: facts.isVararg,
            parameterTypeInBounds: facts.parameterTypeInBounds,
            substitutionState: substitutionState.wireState
        )
        guard let action = binding?.call(input)?.action else { return nil }
        switch action {
        case .erased: return .erased
        case .specialized: return .specialized
        case .needsSubstitution: return .needsSubstitution
        }
    }
}
